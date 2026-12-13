extends Node
## 기능 테스트: 인증·계정·온라인 HTTP·실시간·시세·랭킹·알림.
##
##   Godot --headless --path . res://tests/feature_test.tscn -- --no-save
##
## 실제 AWS 에 접속하지 않는다.
##   - Cognito: MockCognito (같은 요청·응답 모양)
##   - HTTP API: Backend.http_sender 를 가짜 함수로 바꿔 서버 응답(봉투·401·503·시간 초과)을 흉내 낸다
##   - WebSocket: 이 테스트 안에 127.0.0.1 WebSocket 서버를 띄워 실제 WebSocketPresence 로 접속한다
## 사용자 저장 파일(user://session.cfg 등)은 테스트 전후로 그대로 둔다.

const WS_PORT := 18931

var _fails := 0
var _net := {"calls": [], "script": []}
var _server: TCPServer
var _peers: Array[WebSocketPeer] = []
var _inbox: Array = []          # 서버가 받은 메시지


func _ready() -> void:
	Backend.mode = Backend.Mode.OFFLINE
	for node in [Auth, Account, Backend, GameState]:
		node.persist = false
	Auth.mock_latency_sec = 0.0
	Backend.mock_latency_sec = 0.0
	Backend.retry_base_sec = 0.01

	_test_nickname()
	await _test_auth()
	_test_account_separation()
	await _test_backend_online()
	_test_market()
	await _test_ranking()
	await _test_banner()
	_test_ws_url()
	await _test_realtime()

	if _fails == 0:
		print("FEATURE TEST: 모두 통과")
	else:
		printerr("FEATURE TEST: 실패 %d건" % _fails)
	get_tree().quit(_fails)


func _check(cond: bool, what: String) -> void:
	if cond:
		print("  ok  ", what)
	else:
		_fails += 1
		printerr("  FAIL ", what)


## 코루틴을 기다리지 않고 시작한다 (동시 요청 시험). 끝나면 state.done/value 가 채워진다.
func _start(fn: Callable) -> Dictionary:
	var state := {"done": false, "value": null}
	var runner := func():
		state["value"] = await fn.call()
		state["done"] = true
	runner.call()
	return state


func _wait_until(cond: Callable, limit: float) -> bool:
	var waited := 0.0
	while not cond.call() and waited < limit:
		await get_tree().process_frame
		waited += get_process_delta_time()
	return cond.call()


# --- 닉네임 ------------------------------------------------------------------

func _test_nickname() -> void:
	print("[닉네임 규칙]")
	_check(Nickname.is_valid("바다솔") and Nickname.is_valid("Sea_Fisher 7") and Nickname.is_valid("가나"), "정상 닉네임")
	_check(Nickname.is_valid("가".repeat(1) + "나다라마바사아자차카타파하가나") , "16자 허용")
	_check(not Nickname.is_valid("가나다라마바사아자차카타파하가나다"), "17자 거부")
	_check(not Nickname.is_valid("가") and not Nickname.is_valid("  "), "너무 짧음·빈 이름 거부")
	_check(not Nickname.is_valid("바다  솔"), "연속 공백 거부")
	_check(not Nickname.is_valid("12345") and not Nickname.is_valid("ㅋㅋㅋ") and not Nickname.is_valid("aaaa"), "숫자만·자모·반복 거부")
	_check(not Nickname.is_valid("<script>") and not Nickname.is_valid("물고기🐟"), "특수문자·이모지 거부")
	_check(Nickname.clean("  바다솔 ") == "바다솔", "앞뒤 공백 제거")


# --- 인증 (MockCognito) ------------------------------------------------------

func _test_auth() -> void:
	print("[인증 · Cognito 흐름]")
	# 실제 세션 파일을 건드리지 않도록 백업해 두고, 이 구간만 저장을 켠다
	var backup: Variant = FileAccess.get_file_as_bytes(Auth.SESSION_PATH) if FileAccess.file_exists(Auth.SESSION_PATH) else null
	Auth.persist = true
	var m := MockCognito.new()
	Auth.offline = true
	Auth.mock = m
	Auth._client = m
	var signals := {"in": 0, "out": []}
	var on_in := func(): signals["in"] += 1
	var on_out := func(reason: String): signals["out"].append(reason)
	Auth.signed_in.connect(on_in)
	Auth.signed_out.connect(on_out)

	var email := "tester@example.test"
	var pw := "fishing123"
	_check((await Auth.sign_up("not-an-email", pw, "바다솔"))["code"] == "invalid_email", "이메일 형식 검사")
	_check((await Auth.sign_up(email, "short1", "바다솔"))["code"] == "invalid_password", "비밀번호 정책 검사 (8자·소문자·숫자)")
	_check((await Auth.sign_up(email, pw, "가"))["code"] == "invalid_nickname", "가입 닉네임 검사")
	var r: Dictionary = await Auth.sign_up(email, pw, "바다솔")
	_check(r["ok"] and m.last_code.length() == 6, "회원가입 → 인증번호 발송")
	_check((await Auth.sign_up(email, pw, "바다솔"))["code"] == "UsernameExistsException", "이미 있는 이메일")
	_check((await Auth.sign_in(email, pw))["code"] == "UserNotConfirmedException", "인증 전 로그인 거부")
	var first_code := m.last_code
	var wrong := "000000" if first_code != "000000" else "111111"
	r = await Auth.confirm_sign_up(email, wrong)
	_check(not r["ok"] and r["code"] == "CodeMismatchException" and r["text"] != "", "틀린 인증번호 (한국어 안내: %s)" % r["text"])
	_check((await Auth.confirm_sign_up(email, "12ab"))["code"] == "invalid_code", "인증번호 형식 검사")
	_check((await Auth.resend_code(email))["ok"], "인증번호 다시 받기")
	_check((await Auth.confirm_sign_up(email, m.last_code))["ok"], "인증 완료")

	# 중복 클릭: 요청 중에는 두 번째 요청을 막는다
	Auth.mock_latency_sec = 0.05
	var first := _start(func(): return await Auth.sign_in(email, "wrongpass1"))
	var second: Dictionary = await Auth.sign_in(email, "wrongpass1")
	await _wait_until(func(): return first["done"], 2.0)
	Auth.mock_latency_sec = 0.0
	_check(second["code"] == "busy", "요청 중 두 번째 로그인 차단")
	_check((await Auth.sign_in(email, "wrongpass1"))["code"] == "NotAuthorizedException", "틀린 비밀번호")

	Auth.remember = true
	r = await Auth.sign_in(email, pw)
	_check(r["ok"] and Auth.is_signed_in() and signals["in"] == 1, "로그인 → signed_in")
	_check(Auth.nickname_hint == "바다솔" and Auth.sub != "" and Auth.email == email, "가입 닉네임·sub 읽기 (GetUser)")
	var saved := FileAccess.get_file_as_string(Auth.SESSION_PATH)
	_check(saved.contains("refresh_token") and not saved.contains(pw) and not saved.contains(Auth.access_token()), "세션 파일: 갱신 토큰만, 비밀번호·액세스 토큰 없음")

	# 만료 직전이면 갱신
	var old_token := Auth.access_token()
	m.clock_offset_sec = 3600 - 30
	_check(await Auth.ensure_token(), "액세스 토큰 만료 직전 갱신")
	_check(Auth.access_token() != old_token and Auth.token_expires_in() > 600, "새 액세스 토큰")
	m.clock_offset_sec = 0

	# 동시에 여러 곳에서 갱신해도 요청은 한 번
	var calls := {"n": 0}
	var counting := CountingClient.new(m, calls)
	Auth._client = counting
	Auth.mock_latency_sec = 0.05
	var a := _start(func(): return await Auth.refresh())
	var b: bool = await Auth.refresh()
	await _wait_until(func(): return a["done"], 2.0)
	var a_ok: bool = a["value"]
	Auth.mock_latency_sec = 0.0
	Auth._client = m
	_check(a_ok and b and calls["n"] == 1, "동시 갱신은 요청 1번 (%d번)" % calls["n"])

	# 자동 로그인 (세션 파일의 갱신 토큰)
	Auth._signed_in = false
	Auth._access = ""
	r = await Auth.try_auto_login()
	_check(r["ok"] and Auth.is_signed_in() and signals["in"] == 2, "저장된 세션으로 자동 로그인")

	# 닉네임 변경 → Cognito preferred_username
	_check((await Auth.update_nickname("구름낚시"))["ok"] and m.users[email]["nickname"] == "구름낚시", "닉네임을 Cognito 에 저장")

	# 로그아웃: 갱신 토큰 폐기 + 세션 파일 삭제
	var refresh_token: String = Auth._refresh
	await Auth.sign_out()
	_check(signals["out"] == ["logout"] and not Auth.is_signed_in(), "로그아웃 → signed_out(logout)")
	_check(not FileAccess.file_exists(Auth.SESSION_PATH) and not m.refresh_tokens.has(refresh_token), "세션 파일 삭제·갱신 토큰 폐기")
	_check((await Auth.try_auto_login())["code"] == "no_session", "로그아웃 후 자동 로그인 없음")

	# 갱신 토큰이 무효(만료·폐기)면 로그인 만료 처리
	await Auth.sign_in(email, pw)
	m.refresh_tokens.clear()
	Auth._access_exp = 0
	_check(not await Auth.ensure_token(), "갱신 토큰 무효 → 토큰 없음")
	_check(signals["out"].back() == "expired" and not Auth.is_signed_in(), "로그인 만료 → signed_out(expired)")

	# 네트워크 오류: 세션은 남겨 둔다
	await Auth.sign_in(email, pw)
	Auth._client = DownClient.new()
	Auth._signed_in = false
	Auth._access = ""
	r = await Auth.try_auto_login()
	_check(not r["ok"] and r["code"] == "ServiceUnavailable" and FileAccess.file_exists(Auth.SESSION_PATH), "인증 서버 장애: 세션 유지·재시도 가능")
	Auth._client = m

	Auth.signed_in.disconnect(on_in)
	Auth.signed_out.disconnect(on_out)
	Auth._clear_session()
	Auth._signed_in = false
	Auth.persist = false
	if backup != null:
		var f := FileAccess.open(Auth.SESSION_PATH, FileAccess.WRITE)
		f.store_buffer(backup)
		f.close()
	# 이후 구간: 이 계정으로 로그인한 상태
	await Auth.sign_in(email, pw)


## 호출 횟수를 세는 Cognito 클라이언트
class CountingClient:
	extends RefCounted
	var inner: MockCognito
	var calls: Dictionary

	func _init(p_inner: MockCognito, p_calls: Dictionary) -> void:
		inner = p_inner
		calls = p_calls

	func call_action(action: String, p: Dictionary) -> Dictionary:
		calls["n"] += 1
		return inner.call_action(action, p)


## 인증 서버가 응답하지 않는 경우
class DownClient:
	extends RefCounted

	func call_action(_action: String, _p: Dictionary) -> Dictionary:
		return {"ok": false, "data": {}, "error": "ServiceUnavailable", "message": "network_error"}


# --- 계정 분리 ---------------------------------------------------------------

func _test_account_separation() -> void:
	print("[계정별 데이터 분리]")
	# 온라인 키(on-)로 저장을 켜서 실제 파일 복원까지 확인한다. 테스트 폴더는 끝나고 지운다.
	Account.persist = true
	GameState.persist = true
	Backend.mode = Backend.Mode.ONLINE     # 오프라인은 목업 서버가 원본이라 기기 캐시 복원을 보려면 온라인으로
	Account.begin("feature-test-A", "a@example.test", false)
	_check(Account.dir().begins_with("user://accounts/on-") and not Account.dir().contains("a@example"), "계정 폴더 이름에 이메일이 드러나지 않음")
	_check(GameState.balance == 50 and GameState.balance_estimated, "새 온라인 계정: 서버 초기 잔액 50 (추정 표시)")
	Account.set_profile("갈매기", 3)
	GameState.inventory["crucian_carp"] = 4
	GameState.records["total_catches"] = 4
	GameState._save()
	var dir_a := Account.dir()
	Account.end()
	_check(GameState.inventory.is_empty() and GameState.balance == 0 and not Account.is_active(), "로그아웃하면 메모리 데이터 비움")
	Account.begin("feature-test-B", "b@example.test", false)
	_check(GameState.inventory.is_empty() and not Account.has_profile() and Account.dir() != dir_a, "다른 계정은 다른 데이터")
	Account.end()
	Account.begin("feature-test-A", "a@example.test", false)
	_check(GameState.count_of("crucian_carp") == 4 and GameState.record_value("catches") == 4, "다시 로그인하면 가방·기록 복원")
	_check(Account.nickname() == "갈매기" and Account.look() == 3, "다시 로그인하면 닉네임·외형 복원")
	Account.end()
	_check(Account.key_for("x", true) != Account.key_for("x", false), "오프라인·온라인 계정 분리")
	for sub in ["feature-test-A", "feature-test-B"]:
		var d := "user://accounts/" + Account.key_for(sub, false)
		for f in DirAccess.get_files_at(d):
			DirAccess.remove_absolute(d + "/" + f)
		DirAccess.remove_absolute(d)
	Account.persist = false
	GameState.persist = false
	Backend.mode = Backend.Mode.OFFLINE


# --- 온라인 HTTP -------------------------------------------------------------

func _env(data: Variant, ok := true, error_code: Variant = null, code := 200, extra := {}) -> Dictionary:
	var body := {"request_id": "req-%d" % _net["calls"].size(), "ok": ok, "data": data, "error_code": error_code}
	body.merge(extra)
	return {"result": "ok", "code": code, "body": JSON.stringify(body)}


func _header(call: Dictionary, name: String) -> String:
	for h in call["headers"]:
		if h.begins_with(name + ": "):
			return h.substr(name.length() + 2)
	return ""


func _test_backend_online() -> void:
	print("[온라인 HTTP · 멱등성 · 재시도]")
	Account.begin(Auth.sub, Auth.email, false)
	Backend.mode = Backend.Mode.ONLINE
	Backend._on_account_changed()
	Backend.base_url = "https://api.example.test/"
	Backend.http_sender = func(url: String, headers: PackedStringArray, body: String, _t: float) -> Dictionary:
		_net["calls"].append({"url": url, "headers": headers, "body": body})
		await get_tree().process_frame
		if _net["script"].is_empty():
			return {"result": "network_error", "code": 0, "body": ""}
		return _net["script"].pop_front()
	GameState.clear()

	# 성공: 헤더·주소·응답 반영
	_net["script"] = [_env({"fishId": "crucian_carp", "quantity": "1"})]
	var r: BackendResult = await Backend.fish()
	var c: Dictionary = _net["calls"][0]
	_check(r.ok and c["url"] == "https://api.example.test/fish", "POST {RestApiUrl}/fish")
	_check(_header(c, "Authorization") == "Bearer " + Auth.access_token(), "Authorization: Bearer <AccessToken>")
	_check(_header(c, "Idempotency-Key").begins_with("fish-") and _header(c, "Idempotency-Key").length() > 20, "Idempotency-Key 헤더")
	_check(c["body"] == "{}" and not c["body"].contains("userId"), "본문에 userId 없음")
	GameState.apply_fish(r)
	_check(GameState.count_of("crucian_carp") == 1, "응답으로 가방 반영")

	# 503 → 같은 키로 재시도
	_net["calls"].clear()
	_net["script"] = [
		_env(null, false, "temporarily_unavailable", 503, {"retry": "same_idempotency_key"}),
		_env(null, false, "temporarily_unavailable", 503, {"retry": "same_idempotency_key"}),
		_env({"fishId": "crucian_carp", "quantity": "1"}),
	]
	r = await Backend.fish()
	var keys := {}
	for call in _net["calls"]:
		keys[_header(call, "Idempotency-Key")] = true
	_check(r.ok and _net["calls"].size() == 3 and keys.size() == 1, "503 두 번 → 같은 키로 세 번째 성공")

	# 401(API Gateway) → 토큰 갱신 → 같은 키로 다시
	_net["calls"].clear()
	_net["script"] = [{"result": "ok", "code": 401, "body": "{\"message\":\"Unauthorized\"}"}, _env({"fishId": "pale_chub", "quantity": "1"})]
	r = await Backend.fish()
	_check(r.ok and _net["calls"].size() == 2 and _header(_net["calls"][0], "Idempotency-Key") == _header(_net["calls"][1], "Idempotency-Key"), "401 → 토큰 갱신 → 같은 키로 재전송")

	# 판매: 큰 정수 문자열을 정확히
	GameState.inventory["crucian_carp"] = 2
	GameState.balance = 7
	_net["calls"].clear()
	_net["script"] = [_env({"fishId": "crucian_carp", "quantity": "2", "unitPrice": "4503599627370497", "totalAmount": "9007199254740994"})]
	r = await Backend.sell("crucian_carp", 2)
	_check(JSON.parse_string(_net["calls"][0]["body"]) == {"fishId": "crucian_carp", "quantity": 2.0}, "판매 본문 {fishId, quantity}")
	GameState.apply_sale(r)
	_check(GameState.balance == 9007199254741001 and not GameState.inventory.has("crucian_carp"), "10진 문자열 금액을 정밀도 손실 없이 반영")
	_check((await Backend.sell("crucian_carp", 0)).error_code == "invalid_input", "판매 수량 검사")

	# 강화
	_net["calls"].clear()
	_net["script"] = [_env({"targetId": "rod", "previousState": "0", "nextState": "1", "cost": "50"})]
	r = await Backend.upgrade("rod")
	GameState.apply_upgrade(r)
	_check(JSON.parse_string(_net["calls"][0]["body"]) == {"targetId": "rod"} and GameState.rod_level == 1, "강화 요청·반영")

	# 오류 응답: 보상 없음, 다시 보내지 않음
	_net["calls"].clear()
	_net["script"] = [_env(null, false, "insufficient_balance", 409)]
	r = await Backend.upgrade("rod")
	_check(not r.ok and r.error_code == "insufficient_balance" and _net["calls"].size() == 1 and Backend.pending_count() == 0, "잔액 부족: 재시도·보류 없음")

	# 중복 실행 방지
	_net["calls"].clear()
	_net["script"] = [_env({"fishId": "crucian_carp", "quantity": "1"})]
	var running := _start(func(): return await Backend.fish())
	var dup: BackendResult = await Backend.fish()
	await _wait_until(func(): return running["done"], 2.0)
	_check(dup.error_code == "busy" and _net["calls"].size() == 1, "진행 중 두 번째 요청 차단")

	# 시간 초과: 결과 불명 → 보류 목록 → 다음 요청 전에 같은 키로 회수 (보상 한 번)
	_net["calls"].clear()
	_net["script"] = [{"result": "timeout"}, {"result": "timeout"}, {"result": "timeout"}]
	var before := GameState.count_of("golden_carp")
	r = await Backend.fish()
	_check(not r.ok and r.is_uncertain() and Backend.pending_count() == 1, "시간 초과 → 결과 불명으로 보류 (%s)" % r.error_code)
	_check(GameState.count_of("golden_carp") == before, "결과 불명일 때 보상을 임의로 주지 않음")
	var lost_key := _header(_net["calls"][0], "Idempotency-Key")
	_net["calls"].clear()
	_net["script"] = [_env({"fishId": "golden_carp", "quantity": "1"}), _env({"fishId": "pale_chub", "quantity": "1"})]
	var recovered := {"n": 0}
	var on_rec := func(res: BackendResult):
		recovered["n"] += 1
	Backend.pending_resolved.connect(on_rec)
	r = await Backend.fish()
	Backend.pending_resolved.disconnect(on_rec)
	_check(_header(_net["calls"][0], "Idempotency-Key") == lost_key and _header(_net["calls"][1], "Idempotency-Key") != lost_key, "보류 요청을 같은 키로 먼저 회수, 새 요청은 새 키")
	_check(recovered["n"] == 1 and GameState.count_of("golden_carp") == before + 1 and Backend.pending_count() == 0, "회수한 결과를 한 번만 반영")
	_check(GameState.record_value("rare") >= 1 and GameState.records["rare_log"].size() >= 1, "희귀어 기록")

	# 서버가 계속 불안정하면 새 요청을 보내지 않는다 (이중 보상 방지)
	_net["calls"].clear()
	_net["script"] = [{"result": "network_error"}, {"result": "network_error"}, {"result": "network_error"}]
	await Backend.fish()
	_net["calls"].clear()
	_net["script"] = []
	r = await Backend.fish()
	_check(r.error_code == "pending_unresolved" and Backend.pending_count() == 1, "보류 요청이 남아 있으면 새 낚시 요청 안 함")
	_check(not Backend.is_offline() and Backend.mock.inventory.is_empty(), "온라인 실패 때 오프라인 목업으로 대신 지급하지 않음")
	Backend._pending.clear()

	# 설정 누락
	Backend.base_url = ""
	r = await Backend.fish()
	_check(r.error_code == "not_configured", "서버 주소 없음 → not_configured")

	Backend.mode = Backend.Mode.OFFLINE
	Account.end()


# --- 시세 --------------------------------------------------------------------

func _test_market() -> void:
	print("[시세]")
	Market.reset()
	var f: FishData = FishDB.get_fish("crucian_carp")
	_check(not Market.live and Market.price_of(f.id) == f.base_price and Market.age_text().contains("기준가"), "첫 시세 전에는 기준가 표시")
	var n := Market.apply_prices({"crucian_carp": str(f.base_price * 2), "pale_chub": "x", "nope": "3"})
	_check(n == 1 and Market.live and Market.price_of(f.id) == f.base_price * 2, "시세 반영 (잘못된 값·모르는 물고기 무시)")
	_check(is_equal_approx(Market.change_vs_base(f.id), 100.0), "기준가 대비 +100%")
	Market.apply_prices({"crucian_carp": str(f.base_price)})
	_check(Market.delta_prev(f.id) < 0, "직전 대비 하락")
	_check(Market.expected_total(f.id, 3) == f.base_price * 3, "예상 판매 금액")
	_check(Market.apply_prices("garbage") == 0 and Market.apply_prices({"crucian_carp": "-5"}) == 0, "형식 오류 무시")


# --- 랭킹 --------------------------------------------------------------------

func _test_ranking() -> void:
	print("[랭킹]")
	var rows := RankingProvider.rank_sorted([
		{"name": "b", "value": 5}, {"name": "a", "value": 9}, {"name": "c", "value": 5}, {"name": "d", "value": 1}])
	_check(rows.map(func(x): return x["rank"]) == [1, 2, 2, 4], "같은 값은 같은 순위 (1,2,2,4)")
	var mock := MockRankingProvider.new()
	mock.latency_sec = 0.0
	var r: Dictionary = await mock.fetch("catches", 0, 7)
	_check(r["status"] == "ok" and r["entries"].size() == 7 and r["test_data"] and r["total"] == 41, "오프라인 테스트 데이터 (실제 순위 아님 표시)")
	var names := {}
	for e in (await mock.fetch("catches", 0, 100))["entries"]:
		names[e["name"]] = true
	_check(names.size() == 41, "테스트 이름 중복 없음")
	mock.fail_next = 1
	_check((await mock.fetch("rare", 0, 7))["status"] == "error", "오류 상태")
	var server := ServerRankingProvider.new()
	r = await server.fetch("catches", 0, 7)
	_check(r["status"] == "not_available" and not r["test_data"], "온라인 전체 랭킹: 서버 API 준비 중 (요청 안 함)")
	var parsed := ServerRankingProvider.parse_response({"ok": true, "data": {"entries": [{"rank": "1", "name": "x", "look": "2", "value": "12", "isMe": true}], "total": "1", "me": {"rank": "1", "value": "12"}}})
	_check(parsed["status"] == "ok" and parsed["entries"][0]["value"] == 12 and parsed["me"]["rank"] == 1, "서버 랭킹 응답 형식(제안) 해석")
	for k in Ranking.KINDS:
		_check(Ranking.format_value(k, 1234) != "", "%s 값 표시 (%s)" % [k, Ranking.format_value(k, 1234)])
	_check(Ranking.format_value("earnings", 1234567) == "1,234,567G", "금액 천 단위 구분")
	_check((await Ranking.fetch("earnings", "room", 0, 7))["status"] == "not_available", "방 랭킹은 낚시 기록만")


# --- 희귀어 배너 ---------------------------------------------------------------

func _test_banner() -> void:
	print("[희귀어 알림]")
	var b := RareBanner.new()
	add_child(b)
	_check(b.push("A", "golden_carp") and b.showing, "첫 알림 바로 표시")
	_check(not b.push("A", "golden_carp"), "같은 알림 중복 무시")
	_check(b.push("B", "starlight_koi") and b.queue.size() == 1, "다음 알림은 차례 대기")
	_check(not b.push("C", "no_such_fish"), "모르는 물고기 무시")
	for i in 10:
		b.push("P%d" % i, "golden_carp")
	_check(b.queue.size() <= RareBanner.MAX_QUEUE, "대기열 상한 (%d)" % b.queue.size())
	b.queue_free()


func _test_ws_url() -> void:
	print("[WebSocket 주소]")
	var url := WebSocketPresence.url_with_token("wss://ws.example.test/dev", "a.b+c/d=")
	_check(url == "wss://ws.example.test/dev?token=a.b%2Bc%2Fd%3D", "?token= 에 토큰 붙이기 (URL 인코딩)")
	var p := WebSocketPresence.new()
	p.url = url
	_check(p.redacted_url() == "wss://ws.example.test/dev" and not p.redacted_url().contains("token"), "표시용 주소에서 토큰 제거")
	p.free()


# --- 실시간 (로컬 WebSocket 서버) ---------------------------------------------

func _process(_delta: float) -> void:
	if _server == null:
		return
	while _server.is_connection_available():
		var ws := WebSocketPeer.new()
		ws.accept_stream(_server.take_connection())
		_peers.append(ws)
	for ws in _peers:
		ws.poll()
		while ws.get_ready_state() == WebSocketPeer.STATE_OPEN and ws.get_available_packet_count() > 0:
			var msg: Variant = JSON.parse_string(ws.get_packet().get_string_from_utf8())
			_inbox.append(msg)


func _server_send(msg: Dictionary) -> void:
	for ws in _peers:
		if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			ws.send_text(JSON.stringify(msg))


func _count(type: String) -> int:
	var n := 0
	for m in _inbox:
		if typeof(m) == TYPE_DICTIONARY and m.get("type") == type:
			n += 1
	return n


func _last(type: String) -> Dictionary:
	for i in range(_inbox.size() - 1, -1, -1):
		if typeof(_inbox[i]) == TYPE_DICTIONARY and _inbox[i].get("type") == type:
			return _inbox[i]
	return {}


func _test_realtime() -> void:
	print("[실시간 WebSocket · 재접속 · 재동기화]")
	_server = TCPServer.new()
	if _server.listen(WS_PORT, "127.0.0.1") != OK:
		_check(false, "로컬 WebSocket 서버 열기")
		return
	Account.begin(Auth.sub, Auth.email, false)
	Account.set_profile("바다솔", 4)
	Backend.mode = Backend.Mode.ONLINE
	Lobby.ws_url = "ws://127.0.0.1:%d/" % WS_PORT
	Lobby.ping_interval_sec = 0.4
	var events := {"joined": [], "left": [], "updated": 0, "catch": 0, "status": []}
	Lobby.player_joined.connect(func(info: Dictionary): events["joined"].append(info["id"]))
	Lobby.player_left.connect(func(id: String): events["left"].append(id))
	Lobby.player_updated.connect(func(_i: Dictionary): events["updated"] += 1)
	Lobby.catch_announced.connect(func(_id: String, _f: String): events["catch"] += 1)
	Lobby.status_changed.connect(func(s: String, _t: String): events["status"].append(s))

	Lobby.join(null)
	_check(not Lobby.is_mock(), "온라인에서는 테스트 봇 없이 WebSocket")
	await _wait_until(func(): return _count("join") >= 1, 5.0)
	var join := _last("join")
	_check(join.get("room") == "harbor-1" and join.get("name") == "바다솔" and int(join.get("look", -1)) == 4, "접속하면 join {room, name, look}")

	var me := {"id": "aaaaaaaaaaa1", "name": "바다솔", "look": 4, "x": 600, "y": 408, "dir": 3, "state": "idle"}
	var other := {"id": "bbbbbbbbbbb2", "name": "갈매기", "look": 1, "x": 640, "y": 420, "dir": 0, "state": "waiting"}
	_server_send({"type": "welcome", "room": "harbor-1", "you": me, "players": [other]})
	await _wait_until(func(): return Lobby.connected, 3.0)
	_check(Lobby.connected and Lobby.status == "connected" and Lobby.local_id == me["id"], "welcome → 접속됨")
	_check(Lobby.players.size() == 2 and Lobby.players[other["id"]]["state"] == "waiting", "방에 있던 플레이어·상태 받기")

	Lobby.send_move(Vector2(610, 410), 0, true)
	Lobby.set_local_state("charging")
	await _wait_until(func(): return _count("state") >= 1, 3.0)
	var mv := _last("move")
	_check(mv.get("x") == 610.0 and mv.get("dir") == 0.0 and mv.get("moving") == true, "move 전송")
	_check(_last("state").get("state") == "charging", "state 전송")

	_server_send({"type": "moved", "id": other["id"], "x": 700, "y": 430, "dir": 2, "moving": true})
	_server_send({"type": "catch", "id": other["id"], "fishId": "pale_chub"})
	_server_send({"type": "catch", "id": other["id"], "fishId": "pale_chub"})   # 재시도로 두 번 온 알림
	_server_send({"type": "market", "prices": {"pale_chub": "99"}})
	_server_send({"type": "joined", "player": {"id": "ccccccccccc3", "name": "새친구", "look": 7, "x": 600, "y": 408, "dir": 3, "state": "idle"}})
	await _wait_until(func(): return Lobby.players.size() == 3, 3.0)
	_check(Lobby.players[other["id"]]["pos"] == Vector2(700, 430), "다른 플레이어 이동 반영")
	_check(events["catch"] == 1, "같은 catch 두 번 → 알림 한 번")
	_check(Market.price_of("pale_chub") == 99 and Market.live, "market 메시지 → 시세")
	_check(Lobby.players.size() == 3 and Lobby.players["ccccccccccc3"]["look"] == 7, "joined → 새 플레이어")
	_server_send({"type": "left", "id": "ccccccccccc3"})
	await _wait_until(func(): return Lobby.players.size() == 2, 3.0)
	_check(events["left"].has("ccccccccccc3"), "left → 퇴장")

	await _wait_until(func(): return _count("ping") >= 1, 3.0)
	_check(_count("ping") >= 1, "주기적으로 ping")

	# 서버가 연결을 끊음 → 재접속 → join 다시 → welcome 으로 전체 재동기화
	var joins_before := _count("join")
	for ws in _peers:
		ws.close(1001, "going away")
	await _wait_until(func(): return Lobby.status == "reconnecting", 3.0)
	_check(Lobby.status == "reconnecting" and Lobby.players.is_empty(), "끊기면 재접속 중 표시·목록 비움")
	await _wait_until(func(): return _count("join") > joins_before, 6.0)
	_check(_count("join") > joins_before, "자동 재접속 후 join 다시 보냄")
	var me2 := me.duplicate()
	me2["id"] = "aaaaaaaaaaa9"
	# 서버에 아직 남아 있는 예전 내 연결(잔상)과, 끊긴 동안 들어온 사람
	var ghost := me.duplicate()
	var late := {"id": "ddddddddddd4", "name": "늦은손님", "look": 2, "x": 500, "y": 400, "dir": 1, "state": "idle"}
	_server_send({"type": "welcome", "room": "harbor-1", "you": me2, "players": [ghost, other, late]})
	await _wait_until(func(): return Lobby.connected, 3.0)
	_check(Lobby.connected and Lobby.local_id == me2["id"], "재접속: 새 ID 로 접속됨")
	_check(Lobby.players.size() == 3 and not Lobby.players.has(me["id"]) and Lobby.players.has(late["id"]), "예전 내 ID(잔상)는 숨기고 목록 재동기화")

	# 프로필 변경 → join 다시 (서버는 같은 방 재입장을 허용)
	var joins := _count("join")
	Account.set_profile("구름낚시", 6)
	await _wait_until(func(): return _count("join") > joins, 3.0)
	_check(_last("join").get("name") == "구름낚시" and int(_last("join").get("look", -1)) == 6, "프로필 바꾸면 join 다시 (이름·외형 갱신)")

	# 오류 메시지
	var errors := []
	var on_err := func(code: String): errors.append(code)
	Lobby.server_error.connect(on_err)
	joins = _count("join")
	_server_send({"type": "error", "code": "not_joined"})
	await _wait_until(func(): return _count("join") > joins, 3.0)
	_check(errors == ["not_joined"] and _count("join") > joins, "not_joined 오류 → join 다시")
	Lobby.server_error.disconnect(on_err)

	# 인증 만료: 다시 접속하지 않고 상태 표시
	Lobby.leave()
	_check(Lobby.status == "closed" and Lobby.players.is_empty(), "방 나가기")
	Auth._clear_session()
	Auth._signed_in = false
	Lobby.join(null)
	await _wait_until(func(): return Lobby.status == "auth_failed", 3.0)
	await get_tree().create_timer(1.5).timeout
	_check(Lobby.status == "auth_failed", "로그인이 없으면 재접속하지 않고 만료 표시")
	Lobby.leave()

	# 주소 미설정
	Lobby.ws_url = ""
	Lobby.join(null)
	await get_tree().create_timer(1.5).timeout
	_check(Lobby.status == "auth_failed" and Lobby.status_text.contains("설정"), "실시간 서버 주소 미설정 안내 (%s: %s)" % [Lobby.status, Lobby.status_text])
	Lobby.leave()

	Backend.mode = Backend.Mode.OFFLINE
	Account.end()
	for ws in _peers:
		ws.close()
	_server.stop()
	_server = null
