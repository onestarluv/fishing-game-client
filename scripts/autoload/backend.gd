extends Node
## 백엔드 API 계층 (자동 로드 Backend).
##
## 게임 코드는 await Backend.fish() / sell() / upgrade() 만 부른다. 결과는 언제나 BackendResult.
## mode 가 offline 이면 MockBackend 가, online 이면 HTTPRequest 가 같은 응답 봉투를 돌려준다.
##
## 멱등성: 게임 행동 하나마다 새 키를 만들고, 재시도(커밋 불명·일시 오류·네트워크 오류)에는 같은 키와 같은 본문을 쓴다.
## 사용자 ID·확률·가격·비용은 본문에 넣지 않는다 (서버가 인증 주체와 서버 정책으로 결정).

signal request_started(op: String)
signal request_finished(result: BackendResult)

enum Mode { OFFLINE, ONLINE }

const CONFIG_PATH := "res://config/backend.cfg"
const LOCAL_CONFIG_PATH := "res://config/backend.local.cfg"
const MOCK_SAVE_PATH := "user://mock_server.json"

var mode: Mode = Mode.OFFLINE
var base_url: String = "http://127.0.0.1:8080"
var paths: Dictionary = {"fish": "/fish", "sell": "/sell", "upgrade": "/upgrade"}
var timeout_sec: float = 8.0
var max_retries: int = 2
var idempotency_header: String = "Idempotency-Key"
var auth_header: String = "Authorization"
var auth_token: String = ""
var wrap_lambda_event: bool = false
var mock_latency_sec: float = 0.25

var mock: MockBackend
var persist: bool = true
var busy: bool = false


func _ready() -> void:
	persist = not OS.get_cmdline_user_args().has("--no-save")
	var cfg := ConfigFile.new()
	_apply_config(CONFIG_PATH, cfg)
	if FileAccess.file_exists(LOCAL_CONFIG_PATH):
		_apply_config(LOCAL_CONFIG_PATH, ConfigFile.new())
	if OS.get_cmdline_user_args().has("--online"):
		mode = Mode.ONLINE


func _apply_config(path: String, cfg: ConfigFile) -> void:
	if cfg.load(path) != OK:
		if mock == null:
			mock = MockBackend.new()
		return
	mode = Mode.ONLINE if str(cfg.get_value("backend", "mode", "offline")) == "online" else Mode.OFFLINE
	base_url = str(cfg.get_value("backend", "base_url", base_url))
	timeout_sec = float(cfg.get_value("backend", "timeout_sec", timeout_sec))
	max_retries = int(cfg.get_value("backend", "max_retries", max_retries))
	idempotency_header = str(cfg.get_value("backend", "idempotency_header", idempotency_header))
	auth_header = str(cfg.get_value("backend", "auth_header", auth_header))
	auth_token = str(cfg.get_value("backend", "auth_token", auth_token))
	wrap_lambda_event = bool(cfg.get_value("backend", "wrap_lambda_event", wrap_lambda_event))
	for op in paths.keys():
		paths[op] = str(cfg.get_value("paths", op, paths[op]))
	mock_latency_sec = float(cfg.get_value("mock", "latency_sec", mock_latency_sec))
	if mock == null:
		mock = MockBackend.new(int(cfg.get_value("mock", "starting_balance", 50)))
		if persist:
			mock.save_path = MOCK_SAVE_PATH
			mock.load_saved()
	mock.fail_rate = float(cfg.get_value("mock", "fail_rate", mock.fail_rate))


func is_offline() -> bool:
	return mode == Mode.OFFLINE


func mode_label() -> String:
	return "오프라인 목업" if is_offline() else "서버 " + base_url


# --- 게임이 부르는 API -----------------------------------------------------

## 낚시 보상 확정. 서버가 어종과 수량을 정해 인벤토리에 넣고 {fishId, quantity} 를 돌려준다.
func fish() -> BackendResult:
	return await _send("fish", {})


## 판매. 서버가 단가를 정해 {fishId, quantity, unitPrice, totalAmount} 를 돌려준다.
func sell(fish_id: String, quantity: int) -> BackendResult:
	return await _send("sell", {"fishId": fish_id, "quantity": quantity})


## 업그레이드. 서버 정책으로 {targetId, previousState, nextState, cost} 를 돌려준다.
func upgrade(target_id: String) -> BackendResult:
	return await _send("upgrade", {"targetId": target_id})


## 잔액·인벤토리·업그레이드 상태 조회. 백엔드에는 아직 없다(Step 9.2 "추가 기능" 후보).
## 오프라인에서는 목업 상태를, 온라인에서는 not_implemented 를 돌려준다.
func fetch_profile() -> BackendResult:
	if is_offline():
		var r := BackendResult.new()
		r.ok = true
		r.operation = "profile"
		r.data = mock.snapshot()
		return r
	return BackendResult.failure("not_implemented", "profile")


## 다음 업그레이드 비용(표시용). 서버 정책 조회 API 가 없어 온라인에서는 -1 (모름).
func next_upgrade_cost(target_id: String) -> int:
	return mock.next_upgrade_cost(target_id) if is_offline() else -1


func new_idempotency_key(op: String) -> String:
	return "%s-%s" % [op, Crypto.new().generate_random_bytes(12).hex_encode()]


# --- 내부 ----------------------------------------------------------------

func _send(op: String, body: Dictionary) -> BackendResult:
	var key := new_idempotency_key(op)
	busy = true
	request_started.emit(op)
	var attempt := 0
	var res: BackendResult
	while true:
		if is_offline():
			res = await _send_mock(op, body, key)
		else:
			res = await _send_http(op, body, key)
		if not res.should_retry_same_key() or attempt >= max_retries:
			break
		attempt += 1
		# 제한된 지수 백오프 + 지터. 같은 키·같은 본문을 유지한다.
		await get_tree().create_timer(0.4 * pow(2.0, attempt - 1) + randf() * 0.2).timeout
	res.attempts = attempt + 1
	busy = false
	if not res.ok:
		push_warning("Backend %s 실패: %s (request_id=%s, key=%s, 시도 %d회)" % [op, res.error_code, res.request_id, key, res.attempts])
	request_finished.emit(res)
	return res


func _send_mock(op: String, body: Dictionary, key: String) -> BackendResult:
	if mock_latency_sec > 0.0:
		await get_tree().create_timer(mock_latency_sec).timeout
	# 실제 전송처럼 JSON 으로 한 번 왕복시켜 타입을 맞춘다 (int 는 JSON 에서 float 가 되므로 정수 복원)
	var wire: Variant = JSON.parse_string(JSON.stringify(body))
	if typeof(wire) == TYPE_DICTIONARY and body.has("quantity") and typeof(body["quantity"]) == TYPE_INT:
		wire["quantity"] = body["quantity"]
	return BackendResult.from_envelope(mock.handle(op, wire, key), op, key)


func _send_http(op: String, body: Dictionary, key: String) -> BackendResult:
	var url := base_url.rstrip("/") + str(paths.get(op, "/" + op))
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	var payload := JSON.stringify(body)
	if wrap_lambda_event:
		# 백엔드 테스트 이벤트 모양: {"body": "<원본 JSON 문자열>", "idempotencyKey": "..."}
		payload = JSON.stringify({"body": payload, "idempotencyKey": key})
	else:
		headers.append("%s: %s" % [idempotency_header, key])
	if auth_token != "":
		headers.append("%s: %s" % [auth_header, auth_token])

	var http := HTTPRequest.new()
	http.timeout = timeout_sec
	add_child(http)
	var err := http.request(url, headers, HTTPClient.METHOD_POST, payload)
	if err != OK:
		http.queue_free()
		return BackendResult.failure("network_error", op, key)
	var r: Array = await http.request_completed
	http.queue_free()
	var result: int = r[0]
	var code: int = r[1]
	var bytes: PackedByteArray = r[3]
	if result == HTTPRequest.RESULT_TIMEOUT:
		return BackendResult.failure("timeout", op, key)
	if result != HTTPRequest.RESULT_SUCCESS:
		return BackendResult.failure("network_error", op, key)
	var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	var res := BackendResult.from_envelope(parsed, op, key)
	if res.error_code == "invalid_response" and code >= 500:
		res.error_code = "temporarily_unavailable"
	res.http_status = code
	return res
