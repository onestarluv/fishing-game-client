extends Node
## 백엔드 API 계층 (자동 로드 Backend).
##
## 게임 코드는 await Backend.fish() / sell() / upgrade() 만 부른다. 결과는 언제나 BackendResult.
## mode 가 offline 이면 MockBackend 가, online 이면 HTTP 가 같은 응답 봉투를 돌려준다.
## 온라인 연결이 실패해도 오프라인 목업으로 대신 보상하지 않는다(실패를 그대로 보여 준다).
##
## 온라인 요청 (fishing-game-server docs/client-guide.md 2절)
##   POST {base_url}/fish|/sell|/upgrade
##   Authorization: Bearer <AccessToken>      (Auth.ensure_token 으로 만료 전에 갱신)
##   Idempotency-Key: <행동마다 새 키>         (재시도에는 같은 키·같은 본문)
##   401 → 토큰 갱신 후 같은 키로 한 번 더. 갱신도 거부되면 로그인 화면으로 (Auth.signed_out)
##
## 결과를 확인하지 못한 요청(네트워크 오류·시간 초과·commit_outcome_unknown 이 재시도 뒤에도 남음)은
## 계정 폴더의 pending_ops.json 에 키와 본문을 그대로 남긴다. 다음 요청을 보내기 전에, 그리고 다시 로그인했을 때
## 같은 키로 다시 보내 결과를 회수한다(resolve_pending). 새 키를 만들지 않으므로 보상이 두 번 지급되지 않는다.
## 사용자 ID·확률·가격·비용은 본문에 넣지 않는다 (서버가 인증 주체와 서버 정책으로 결정).

signal request_started(op: String)
signal request_finished(result: BackendResult)
## 이전에 결과를 몰랐던 요청의 결과를 회수했다 (GameState 가 반영한다)
signal pending_resolved(result: BackendResult)
signal pending_changed(count: int)

enum Mode { OFFLINE, ONLINE }

const PENDING_FILE := "pending_ops.json"
const MOCK_FILE := "mock_server.json"
const PENDING_MAX_AGE_SEC := 24 * 3600
## 재시도 뒤에도 결과가 불확실한 오류: 같은 키로 나중에 다시 확인한다
const UNCERTAIN_CODES: Array[String] = ["commit_outcome_unknown", "committed_response_unavailable", "network_error", "timeout"]

var mode: Mode = Mode.OFFLINE
var base_url: String = "http://127.0.0.1:8080"
var paths: Dictionary = {"fish": "/fish", "sell": "/sell", "upgrade": "/upgrade"}
var timeout_sec: float = 8.0
var max_retries: int = 2
var idempotency_header: String = "Idempotency-Key"
var auth_header: String = "Authorization"
var auth_scheme: String = "Bearer"
var wrap_lambda_event: bool = false
var mock_latency_sec: float = 0.25
var starting_balance: int = 50
var retry_base_sec: float = 0.4

var mock: MockBackend
var persist: bool = true
var busy: bool = false
## (url, headers, body, timeout) -> {"result", "code", "body"}. 테스트는 가짜로 바꿔 끼운다.
var http_sender: Callable
var _pending: Array = []          # [{op, payload, key, at}]


func _ready() -> void:
	persist = not OS.get_cmdline_user_args().has("--no-save")
	http_sender = func(url: String, headers: PackedStringArray, body: String, t: float) -> Dictionary:
		return await HttpSender.post(self, url, headers, body, t)
	load_config()
	if OS.get_cmdline_user_args().has("--online"):
		mode = Mode.ONLINE
	elif OS.get_cmdline_user_args().has("--offline"):
		mode = Mode.OFFLINE
	mock = _new_mock()
	Account.changed.connect(_on_account_changed)


func load_config() -> void:
	mode = Mode.ONLINE if str(AppConfig.value("backend", "mode", "offline")) == "online" else Mode.OFFLINE
	base_url = str(AppConfig.value("backend", "base_url", base_url))
	timeout_sec = float(AppConfig.value("backend", "timeout_sec", timeout_sec))
	max_retries = int(AppConfig.value("backend", "max_retries", max_retries))
	idempotency_header = str(AppConfig.value("backend", "idempotency_header", idempotency_header))
	auth_header = str(AppConfig.value("backend", "auth_header", auth_header))
	auth_scheme = str(AppConfig.value("backend", "auth_scheme", auth_scheme))
	wrap_lambda_event = bool(AppConfig.value("backend", "wrap_lambda_event", wrap_lambda_event))
	for op in paths.keys():
		paths[op] = str(AppConfig.value("paths", op, paths[op]))
	mock_latency_sec = float(AppConfig.value("mock", "latency_sec", mock_latency_sec))
	starting_balance = int(AppConfig.value("mock", "starting_balance", starting_balance))


func is_offline() -> bool:
	return mode == Mode.OFFLINE


func mode_label() -> String:
	return "오프라인 목업" if is_offline() else "온라인"


func _new_mock() -> MockBackend:
	var m := MockBackend.new(starting_balance)
	m.fail_rate = float(AppConfig.value("mock", "fail_rate", 0.0))
	return m


func _on_account_changed() -> void:
	_pending.clear()
	mock = _new_mock()
	if not Account.is_active():
		pending_changed.emit(0)
		return
	if is_offline() and persist and Account.path(MOCK_FILE) != "":
		mock.save_path = Account.path(MOCK_FILE)
		mock.load_saved()
	_load_pending()


# --- 게임이 부르는 API -----------------------------------------------------

## 낚시 보상 확정. 서버가 어종과 수량을 정해 인벤토리에 넣고 {fishId, quantity} 를 돌려준다.
func fish() -> BackendResult:
	return await _send("fish", {})


## 판매. 서버가 단가를 정해 {fishId, quantity, unitPrice, totalAmount} 를 돌려준다.
## quantity 는 JSON 정수여야 한다(소수·문자열 거부). 범위는 1 ~ 10^15 로 제한한다.
func sell(fish_id: String, quantity: int) -> BackendResult:
	if quantity <= 0 or quantity > 1_000_000_000_000_000 or not FishData.is_valid_id(fish_id):
		return BackendResult.failure("invalid_input", "sell")
	return await _send("sell", {"fishId": fish_id, "quantity": quantity})


## 업그레이드. 서버 정책으로 {targetId, previousState, nextState, cost} 를 돌려준다.
func upgrade(target_id: String) -> BackendResult:
	return await _send("upgrade", {"targetId": target_id})


## 잔액·인벤토리·업그레이드 상태 조회. 백엔드에는 아직 없다(GET /me 후보 — README "B 에게 요청할 API").
## 오프라인에서는 목업 상태를, 온라인에서는 not_implemented 를 돌려준다(없는 API 를 부르지 않는다).
func fetch_profile() -> BackendResult:
	if is_offline():
		var r := BackendResult.new()
		r.ok = true
		r.operation = "profile"
		r.data = mock.snapshot()
		return r
	return BackendResult.failure("not_implemented", "profile")


## 다음 업그레이드 비용(표시용). 오프라인은 목업 정책, 온라인은 서버 정책 조회 API 가 없어 -1 (모름).
func next_upgrade_cost(target_id: String) -> int:
	return mock.next_upgrade_cost(target_id) if is_offline() else -1


## 온라인에서 보여 줄 예상 비용: 서버 config/game.json 과 같은 임시 정책. 실제 비용은 응답의 cost.
func estimated_upgrade_cost(target_id: String, state: int) -> int:
	var policy: Dictionary = MockBackend.UPGRADE_POLICY.get(target_id, {})
	return policy[state][1] if policy.has(state) else -1


func new_idempotency_key(op: String) -> String:
	return "%s-%s" % [op, Crypto.new().generate_random_bytes(12).hex_encode()]


func pending_count() -> int:
	return _pending.size()


## 결과를 모르는 요청을 같은 키·같은 본문으로 다시 보내 결과를 회수한다. 남은 개수를 돌려준다.
func resolve_pending() -> int:
	if busy or _pending.is_empty():
		return _pending.size()
	busy = true
	await _resolve_pending_locked()
	busy = false
	return _pending.size()


# --- 내부 ----------------------------------------------------------------

func _send(op: String, body: Dictionary) -> BackendResult:
	if busy:
		return BackendResult.failure("busy", op)
	busy = true
	request_started.emit(op)
	if not _pending.is_empty():
		await _resolve_pending_locked()
		if not _pending.is_empty():
			busy = false
			var blocked := BackendResult.failure("pending_unresolved", op)
			request_finished.emit(blocked)
			return blocked
	var key := new_idempotency_key(op)
	var payload := JSON.stringify(body)
	var entry := {"op": op, "payload": payload, "key": key, "at": int(Time.get_unix_time_from_system())}
	_pending.append(entry)
	_save_pending()
	var res := await _deliver(op, payload, key)
	if not (res.error_code in UNCERTAIN_CODES):
		_pending.erase(entry)
		_save_pending()
	busy = false
	if not res.ok:
		push_warning("Backend %s 실패: %s (request_id=%s, 시도 %d회)" % [op, res.error_code, res.request_id, res.attempts])
	request_finished.emit(res)
	return res


func _resolve_pending_locked() -> void:
	var now := int(Time.get_unix_time_from_system())
	for entry in _pending.duplicate():
		if now - int(entry.get("at", now)) > PENDING_MAX_AGE_SEC:
			push_warning("오래된 미확인 요청을 정리합니다 (%s)" % entry["op"])
			_pending.erase(entry)
			continue
		var res := await _deliver(str(entry["op"]), str(entry["payload"]), str(entry["key"]))
		if res.error_code in UNCERTAIN_CODES:
			break   # 서버가 아직 불안정하다. 순서를 지키려 뒤 요청도 보내지 않는다
		_pending.erase(entry)
		_save_pending()
		res.recovered = true
		pending_resolved.emit(res)
		request_finished.emit(res)
	_save_pending()


## 같은 키·같은 본문으로 재시도까지 마친 결과
func _deliver(op: String, payload: String, key: String) -> BackendResult:
	var attempt := 0
	var refreshed := false
	var res: BackendResult
	while true:
		if is_offline():
			res = await _send_mock(op, payload, key)
		else:
			res = await _send_http(op, payload, key)
			if res.error_code == "authentication_required" and not refreshed:
				refreshed = true
				if await Auth.refresh():
					continue   # 새 토큰으로 같은 키를 다시 보낸다 (재시도 횟수에 넣지 않음)
		if not res.should_retry_same_key() or attempt >= max_retries:
			break
		attempt += 1
		# 제한된 지수 백오프 + 지터. 같은 키·같은 본문을 유지한다.
		await get_tree().create_timer(retry_base_sec * pow(2.0, attempt - 1) + randf() * 0.2).timeout
	res.attempts = attempt + 1
	return res


func _send_mock(op: String, payload: String, key: String) -> BackendResult:
	if mock_latency_sec > 0.0:
		await get_tree().create_timer(mock_latency_sec).timeout
	# 실제 전송처럼 JSON 문자열에서 읽는다. JSON 숫자는 float 가 되므로 정수인 수량만 int 로 되돌린다.
	var wire: Variant = JSON.parse_string(payload)
	if typeof(wire) == TYPE_DICTIONARY and typeof(wire.get("quantity")) == TYPE_FLOAT:
		var q: float = wire["quantity"]
		if q == floorf(q) and absf(q) < 9.0e15 and not payload.contains("%s.0" % int(q)):
			wire["quantity"] = int(q)
	return BackendResult.from_envelope(mock.handle(op, wire, key), op, key)


func _send_http(op: String, payload: String, key: String) -> BackendResult:
	if base_url.strip_edges() == "" or base_url.contains("<"):
		return BackendResult.failure("not_configured", op, key)
	if not await Auth.ensure_token():
		return BackendResult.failure("authentication_required", op, key)
	var url := base_url.rstrip("/") + str(paths.get(op, "/" + op))
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	var wire := payload
	if wrap_lambda_event:
		# 백엔드 테스트 이벤트 모양: {"body": "<원본 JSON 문자열>", "idempotencyKey": "..."}
		wire = JSON.stringify({"body": payload, "idempotencyKey": key})
	else:
		headers.append("%s: %s" % [idempotency_header, key])
	headers.append("%s: %s" % [auth_header, ("%s %s" % [auth_scheme, Auth.access_token()]).strip_edges()])
	var r: Dictionary = await http_sender.call(url, headers, wire, timeout_sec)
	var result := str(r.get("result", "network_error"))
	if result == "timeout":
		return BackendResult.failure("timeout", op, key)
	if result != "ok":
		return BackendResult.failure("network_error", op, key)
	var code := int(r.get("code", 0))
	var parsed: Variant = JSON.parse_string(str(r.get("body", "")))
	var res := BackendResult.from_envelope(parsed, op, key)
	if res.error_code == "invalid_response":
		# API Gateway 가 Lambda 전에 막은 응답은 B 의 봉투가 아니다 ({"message": "..."})
		match code:
			401:
				res.error_code = "authentication_required"
			403:
				res.error_code = "forbidden"
			404:
				res.error_code = "resource_not_found"
			429:
				res.error_code = "temporarily_unavailable"
			502, 504:
				res.error_code = "timeout"          # 게이트웨이 시간 초과: 커밋 여부 불명
			_:
				if code >= 500:
					res.error_code = "temporarily_unavailable"
	res.http_status = code
	return res


func _load_pending() -> void:
	_pending.clear()
	var path := Account.path(PENDING_FILE)
	if path == "" or not FileAccess.file_exists(path):
		pending_changed.emit(0)
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) == TYPE_DICTIONARY and typeof(d.get("ops")) == TYPE_ARRAY:
		for e in d["ops"]:
			if typeof(e) == TYPE_DICTIONARY and paths.has(str(e.get("op", ""))) \
					and MockBackend.is_valid_idempotency_key(str(e.get("key", ""))):
				_pending.append({"op": str(e["op"]), "payload": str(e.get("payload", "{}")),
					"key": str(e["key"]), "at": int(e.get("at", 0))})
	pending_changed.emit(_pending.size())


func _save_pending() -> void:
	pending_changed.emit(_pending.size())
	var path := Account.path(PENDING_FILE)
	if path == "":
		return
	if _pending.is_empty():
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"version": 1, "ops": _pending}))
