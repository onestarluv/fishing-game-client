extends Node
## 헤드리스 흐름 테스트.
##
##   Godot --headless --path . res://tests/smoke_test.tscn -- --no-save
##
## 데이터 → 응답 파싱 → 목업 백엔드(멱등성·오류) → 낚시 장면 한 사이클 자동 플레이를 검사하고
## 실패 개수를 종료 코드로 돌려준다.

var _fails := 0


func _ready() -> void:
	# 사용자 저장 파일을 건드리지 않도록 목업을 새 메모리 상태로 바꾼다
	Backend.mode = Backend.Mode.OFFLINE
	Backend.mock = MockBackend.new(0)
	Backend.mock_latency_sec = 0.0
	GameState.persist = false
	GameState.dex.clear()
	GameState.apply_profile(Backend.mock.snapshot())
	Lobby.bot_count = 4

	_test_fish_db()
	_test_parse_int()
	_test_envelope()
	await _test_mock_backend()
	await _test_retry_same_key()
	await _test_fishing_cycle()

	if _fails == 0:
		print("SMOKE TEST: 모두 통과")
	else:
		printerr("SMOKE TEST: 실패 %d건" % _fails)
	get_tree().quit(_fails)


func _check(cond: bool, what: String) -> void:
	if cond:
		print("  ok  ", what)
	else:
		_fails += 1
		printerr("  FAIL ", what)


func _test_fish_db() -> void:
	print("[FishDB]")
	_check(FishDB.fish_list.size() == 10, "물고기 10종 로드 (%d)" % FishDB.fish_list.size())
	var sum := 0.0
	for f in FishDB.fish_list:
		sum += FishDB.probability(f.id)
		_check(FishData.is_valid_id(f.id) and FishDB.rarities.has(f.rarity), "%s: id·등급 유효" % f.id)
	_check(absf(sum - 1.0) < 0.0001, "확률 합 = 1")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var seen := {}
	for i in 2000:
		seen[FishDB.draw_weighted(rng).id] = true
	_check(seen.size() >= 8, "가중치 추첨이 여러 종을 뽑는다 (%d종)" % seen.size())


func _test_parse_int() -> void:
	print("[정수 문자열]")
	_check(BackendResult.parse_decimal_int("0") == 0, "\"0\"")
	_check(BackendResult.parse_decimal_int("42") == 42, "\"42\"")
	_check(BackendResult.parse_decimal_int("9223372036854775807") == 9223372036854775807, "int64 최대")
	_check(BackendResult.parse_decimal_int("9223372036854775808") == null, "int64 초과 거부")
	_check(BackendResult.parse_decimal_int("01") == null, "앞자리 0 거부")
	_check(BackendResult.parse_decimal_int("-1") == null, "부호 거부")
	_check(BackendResult.parse_decimal_int("1.5") == null, "소수 거부")
	_check(BackendResult.parse_decimal_int(2.0) == null, "JSON 숫자 거부")


func _test_envelope() -> void:
	print("[응답 봉투]")
	var ok := BackendResult.from_envelope({"request_id": "r", "ok": true, "data": {"fishId": "x", "quantity": "2"}, "error_code": null})
	_check(ok.ok and ok.get_int("quantity") == 2, "성공 봉투")
	var bad := BackendResult.from_envelope({"request_id": "r", "ok": false, "data": null, "error_code": "commit_outcome_unknown", "retry": "same_idempotency_key"})
	_check(not bad.ok and bad.should_retry_same_key(), "커밋 불명 → 같은 키 재시도")
	_check(not BackendResult.from_envelope({"request_id": "r", "ok": false, "data": null, "error_code": "insufficient_balance"}).should_retry_same_key(), "잔액 부족은 재시도 안 함")
	_check(BackendResult.from_envelope("nope").error_code == "invalid_response", "형식 오류 감지")
	_check(BackendResult.from_envelope({"ok": true, "data": null}).error_code == "invalid_response", "data 누락 감지")


func _test_mock_backend() -> void:
	print("[목업 백엔드]")
	var m := Backend.mock
	var e := m.handle("fish", {}, "cast-1")
	_check(e["ok"] and FishDB.has_fish(e["data"]["fishId"]) and e["data"]["quantity"] == "1", "낚시 응답 {fishId, quantity}")
	var again := m.handle("fish", {}, "cast-1")
	_check(again["data"] == e["data"] and again["request_id"] != e["request_id"], "같은 키 → 같은 결과, 다른 request_id")
	_check(m.handle("fish", {"userId": "u"}, "cast-2")["error_code"] == "invalid_input", "본문의 userId 거부")
	_check(m.handle("fish", {}, "bad key!")["error_code"] == "invalid_input", "잘못된 멱등성 키 거부")
	var fid: String = e["data"]["fishId"]
	_check(m.handle("sell", {"fishId": fid, "quantity": 5}, "s-1")["error_code"] == "insufficient_inventory", "재고 부족")
	_check(m.handle("sell", {"fishId": fid, "quantity": 1.0}, "s-2")["error_code"] == "invalid_input", "소수 수량 거부")
	_check(m.handle("sell", {"fishId": fid, "quantity": 1}, "cast-1")["ok"], "작업이 다르면 같은 키 문자열도 별개")
	_check(m.handle("sell", {"fishId": fid, "quantity": 2}, "cast-1")["error_code"] == "data_conflict", "같은 작업·키·다른 입력 → data_conflict")
	m.balance = 10
	_check(m.handle("upgrade", {"targetId": "rod"}, "u-1")["error_code"] == "insufficient_balance", "업그레이드 잔액 부족")
	m.balance = 60
	var up := m.handle("upgrade", {"targetId": "rod"}, "u-2")
	_check(up["ok"] and up["data"]["previousState"] == "0" and up["data"]["nextState"] == "1" and up["data"]["cost"] == "50", "업그레이드 0→1, 비용 50")
	_check(m.handle("upgrade", {"targetId": "boat"}, "u-3")["error_code"] == "resource_not_found", "없는 대상")

	# Backend 계층 + GameState 반영
	var r: BackendResult = await Backend.fish()
	_check(r.ok, "Backend.fish() 성공")
	var caught := GameState.apply_fish(r)
	_check(not caught.is_empty() and GameState.count_of(caught["fish"].id) >= 1, "인벤토리 반영")
	_check(GameState.is_discovered(caught["fish"].id), "도감 등록")
	var before := GameState.balance
	var s: BackendResult = await Backend.sell(caught["fish"].id, 1)
	GameState.apply_sale(s)
	_check(s.ok and GameState.balance == before + int(s.get_int("totalAmount")), "판매 후 잔액 = 이전 + totalAmount")


func _test_retry_same_key() -> void:
	print("[재시도]")
	Backend.mock.fail_next = 1         # 첫 응답은 "커밋 불명" (커밋은 됨)
	var count_before := 0
	for id in Backend.mock.inventory:
		count_before += Backend.mock.inventory[id]
	var r: BackendResult = await Backend.fish()
	var count_after := 0
	for id in Backend.mock.inventory:
		count_after += Backend.mock.inventory[id]
	_check(r.ok and r.attempts == 2, "커밋 불명 뒤 같은 키로 재시도해 결과 회수 (시도 %d회)" % r.attempts)
	_check(count_after == count_before + 1, "보상은 한 번만 지급")
	GameState.apply_profile(Backend.mock.snapshot())


func _test_fishing_cycle() -> void:
	print("[선착장 · 낚시 한 사이클]")
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	scene.autoplay = true
	var feed := {"local_catch": false, "other_states": 0}
	Lobby.catch_announced.connect(func(id: String, _fid: String):
		if id == Lobby.local_id:
			feed["local_catch"] = true
	)
	Lobby.player_state_changed.connect(func(id: String, _s: String):
		if id != Lobby.local_id:
			feed["other_states"] += 1
	)
	add_child(scene)
	var total_before := 0
	for id in GameState.inventory:
		total_before += GameState.inventory[id]
	var result := {"done": false, "fish": ""}
	scene.cycle_finished.connect(func(ok: bool, fid: String):
		if ok:
			result["done"] = true
			result["fish"] = fid
	)
	Engine.time_scale = 4.0
	var waited := 0.0
	while (not result["done"] or not feed["local_catch"]) and waited < 120.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	Engine.time_scale = 1.0
	_check(Lobby.players.size() == 5 and Lobby.local_id != "", "선착장 접속: 나 + 봇 4명 (%d명)" % Lobby.players.size())
	_check(scene._avatars.size() == Lobby.players.size(), "플레이어마다 아바타 하나")
	var spots := {}
	for id in Lobby.players:
		spots[Lobby.players[id]["spot"]] = true
	_check(spots.size() == Lobby.players.size(), "자리 겹침 없음")
	_check(result["done"], "자동 플레이로 물고기 획득 (%s)" % result["fish"])
	var total_after := 0
	for id in GameState.inventory:
		total_after += GameState.inventory[id]
	_check(total_after == total_before + 1, "가방 수량 +1")
	_check(feed["local_catch"], "내 획득이 방 전체 알림(catch)으로 돌아옴")
	_check(feed["other_states"] > 0, "다른 플레이어 상태 변화 수신 (%d건)" % feed["other_states"])
	# 자리 옮기기
	var me: Dictionary = Lobby.local_info()
	var target := Lobby.next_free_spot(int(me["spot"]), 1)
	if target < 0:
		target = Lobby.next_free_spot(int(me["spot"]), -1)
	Lobby.request_move(target)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(int(Lobby.local_info().get("spot", -1)) == target, "빈자리로 옮기기 (%d)" % target)
	var taken := ""
	for id in Lobby.players:
		if id != Lobby.local_id:
			taken = id
	var errors := []
	Lobby.server_error.connect(func(code: String): errors.append(code))
	Lobby.request_move(int(Lobby.players[taken]["spot"]))
	await get_tree().process_frame
	await get_tree().process_frame
	var other_row := Lobby.free_spot_other_row(target, 1 if target < Lobby.SPOTS_PER_ROW else -1)
	Lobby.request_move(other_row)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(errors.has("spot_taken"), "남의 자리로는 못 옮김")
	_check(int(Lobby.local_info().get("spot", -1)) == other_row, "다른 줄로 옮기기 (%d)" % other_row)
	scene.queue_free()
	await get_tree().process_frame
	_check(Lobby.players.is_empty(), "장면을 나가면 선착장에서 나감")
