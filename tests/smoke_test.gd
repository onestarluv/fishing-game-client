extends Node
## 헤드리스 흐름 테스트.
##
##   Godot --headless --path . res://tests/smoke_test.tscn -- --no-save
##
## 데이터 → 응답 파싱 → 목업 백엔드(멱등성·오류) → 맵(충돌·낚시 자리·길찾기) → 방향키 미니게임
## → 맵 장면에서 자동 낚시(두 미니게임) · NPC(도감 등록·판매) · 온라인 위치 동기화를 검사하고
## 실패 개수를 종료 코드로 돌려준다.

var _fails := 0


func _ready() -> void:
	# 사용자 저장 파일을 건드리지 않도록 저장을 끄고, 오프라인 개발 계정으로 로그인한 뒤 목업을 새 메모리 상태로 바꾼다
	Backend.mode = Backend.Mode.OFFLINE
	for node in [Auth, Account, Backend, GameState]:
		node.persist = false
	Auth.setup()
	Auth.dev_sign_in("smoke@local.test")
	Account.begin(Auth.sub, Auth.email, true)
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
	_test_world_map()
	await _test_arrow_minigame()
	await _test_world_session()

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
	_check(GameState.is_caught(caught["fish"].id) and not GameState.is_discovered(caught["fish"].id), "잡기만 하면 등록 대기")
	_check(GameState.pending_registration().has(caught["fish"].id), "등록 대기 목록에 있음")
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


func _test_world_map() -> void:
	print("[맵]")
	var w := WorldMap.new()
	_check(w.load_map("harbor"), "harbor 맵 로드 (%dx%d)" % [w.width, w.height])
	_check(w.is_walkable_px(w.spawn_px), "시작 위치에 설 수 있음")
	for x in [31, 42]:
		_check(not w.is_walkable_cell(Vector2i(x, 16)) and w.is_walkable_cell(Vector2i(x, 17)), "상점 벽과 문 앞의 충돌 경계 (%d열)" % x)
	_check(w.fishing_dir_at(w.spawn_px) < 0, "마을 광장에서는 낚시 불가")
	_check(w.fishing_spots.size() > 50, "낚시 가능한 자리 여러 곳 (%d)" % w.fishing_spots.size())
	var zones := {}
	for s in w.fishing_spots:
		zones[w.zone_at(s["pos"])] = true
	_check(zones.has("선착장") and zones.has("모래 해변") and zones.has("등대 언덕"), "선착장·해변·등대 언덕에서 낚시 가능 (%s)" % ", ".join(zones.keys()))
	_check(not w.is_walkable_cell(Vector2i(50, 60)), "바다는 못 지나감")
	_check(w.is_pier(Vector2i(39, 52)) and w.is_walkable_cell(Vector2i(39, 52)), "선착장은 지나갈 수 있음")
	_check(w.can_fish(WorldMap.cell_center(Vector2i(39, 59)), 3), "선착장 끝에서 아래로 던질 수 있음")
	_check(not w.can_fish(WorldMap.cell_center(Vector2i(39, 52)), 3), "선착장 가운데서 판자 쪽으로는 못 던짐")
	var roles := []
	for n in w.npc_defs:
		roles.append(n["role"])
		_check(not w.is_walkable_cell(Vector2i(int(n["at"][0]), int(n["at"][1]))), "%s 자리는 막혀 있음" % n["name"])
	_check(roles.has("merchant") and roles.has("curator") and roles.has("rodshop") and roles.has("keeper"), "NPC 4명 (상인·도감·낚시점·등대지기)")
	var cape_spot: Dictionary = {}
	for s in w.fishing_spots:
		if w.zone_at(s["pos"]) == "등대 언덕":
			cape_spot = s
			break
	var path := w.find_path(w.spawn_px, cape_spot.get("pos", w.spawn_px))
	_check(path.size() > 20, "광장에서 등대 언덕까지 길찾기 (%d칸)" % path.size())
	var ok_path := true
	for p in path:
		ok_path = ok_path and w.is_walkable_cell(WorldMap.to_cell(p))
	_check(ok_path, "길이 전부 지나갈 수 있는 칸")
	_check(w.lamp_px == Vector2.INF, "build 전에는 등대 불빛 없음")
	w.free()


func _test_arrow_minigame() -> void:
	print("[방향키 미니게임]")
	var m := ArrowMinigame.new()
	add_child(m)
	var result := {"done": false, "ok": false}
	m.finished.connect(func(ok: bool):
		result["done"] = true
		result["ok"] = ok)
	m.start(0.5, 0)
	_check(m.sequence.size() >= 4 and m.sequence.size() <= 8, "화살표 %d개" % m.sequence.size())
	var before := m.time_left
	m.press((m.sequence[0] + 1) % 4)
	_check(m.index == 0 and m.mistakes == 1 and m.time_left < before - 0.5, "틀리면 시간 감소, 진행 안 됨")
	for d in m.sequence.duplicate():
		m.press(d)
	_check(result["done"] and result["ok"], "끝까지 맞게 누르면 성공")
	result["done"] = false
	m.start(1.0, 0)
	m.time_left = 0.05
	await get_tree().create_timer(0.2).timeout
	_check(result["done"] and not result["ok"], "시간이 다 되면 실패")
	m.queue_free()


func _wait_until(cond: Callable, limit: float) -> bool:
	var waited := 0.0
	while not cond.call() and waited < limit:
		await get_tree().process_frame
		waited += get_process_delta_time()
	return cond.call()


func _tap(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = pressed
		get_viewport().push_input(event)


func _test_settings(scene: Node) -> void:
	print("[소리 설정]")
	var settings: Control = scene._settings
	var master := AudioServer.get_bus_index("Master")
	var music := AudioServer.get_bus_index("Music")
	var effects := AudioServer.get_bus_index("Effects")
	_tap(KEY_ESCAPE)
	await get_tree().process_frame
	_check(settings.is_open() and scene._ui_open(), "Esc로 설정 열기")
	settings._sliders.master.grab_focus()
	_check(settings.size == get_viewport().get_visible_rect().size and settings.mouse_filter == Control.MOUSE_FILTER_STOP, "설정이 게임 화면 전체의 클릭 차단")
	_tap(KEY_B)
	_check(not scene._collection.is_open(), "설정 중 도감 단축키 차단")
	settings._sliders.master.value = 75
	settings._sliders.music.value = 0
	settings._sliders.effects.value = 40
	_check(Sfx._bgm.bus == "Music" and Sfx._players[0].bus == "Effects", "배경음과 효과음 출력 분리")
	_check(AudioServer.is_bus_mute(music) and not AudioServer.is_bus_mute(effects), "배경음만 끄기")
	_check(is_equal_approx(AudioServer.get_bus_volume_linear(effects), 0.4), "효과음 크기 즉시 반영")
	settings._mute.button_pressed = true
	_check(AudioServer.is_bus_mute(master), "전체 음소거")
	var saved := Sfx._settings_config().encode_to_text()
	settings._mute.button_pressed = false
	_check(not AudioServer.is_bus_mute(master) and is_equal_approx(AudioServer.get_bus_volume_linear(master), 0.75), "음소거 해제 후 볼륨 유지")
	_tap(KEY_ESCAPE)
	_check(not settings.is_open() and not scene._ui_open(), "Esc로 설정 닫기")
	_tap(KEY_ESCAPE)
	_check(settings.is_open() and settings._sliders.effects.value == 40, "설정 다시 열기")
	settings._reset()
	_check(Sfx.levels == Sfx.DEFAULTS and not Sfx.muted and not AudioServer.is_bus_mute(music), "소리 기본값 복원")
	var config := ConfigFile.new()
	_check(config.parse(saved) == OK, "저장한 설정 읽기")
	Sfx._read_settings(config)
	_check(Sfx.levels == {"master": 75, "music": 0, "effects": 40} and Sfx.muted, "음량과 음소거 저장 형식 왕복")
	config.set_value("audio", "master", -5)
	config.set_value("audio", "music", "bad")
	config.set_value("audio", "effects", 200)
	Sfx._read_settings(config)
	_check(Sfx.levels == {"master": 0, "music": Sfx.DEFAULTS.music, "effects": 100}, "잘못된 설정 범위와 타입 처리")
	Sfx._read_settings(ConfigFile.new())
	Sfx._apply_levels()
	settings.close()


func _test_world_session() -> void:
	print("[맵 장면 · 온라인 · 낚시 · NPC]")
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	var feed := {"local_catch": 0, "other_states": 0, "other_moves": 0}
	Lobby.catch_announced.connect(func(id: String, _fid: String):
		if id == Lobby.local_id:
			feed["local_catch"] += 1)
	Lobby.player_state_changed.connect(func(id: String, _s: String):
		if id != Lobby.local_id:
			feed["other_states"] += 1)
	Lobby.player_moved.connect(func(id: String, _p: Vector2, _d: int, _m: bool):
		if id != Lobby.local_id:
			feed["other_moves"] += 1)
	_check(not Account.has_profile(), "새 계정은 프로필이 없음")
	add_child(scene)
	var ch: CharacterPanel = scene._character
	_check(ch.is_open() and ch.create_mode and not ch.closable and Lobby.transport() == null, "첫 입장 전에 캐릭터 만들기")
	_check(not scene._hud_root.visible, "캐릭터를 만드는 동안 HUD 숨김")
	_tap(KEY_ESCAPE)
	_check(ch.is_open(), "첫 캐릭터 만들기는 Esc 로 닫히지 않음")
	ch._name_edit.text = "   "
	ch._submit()
	_check(not Account.has_profile() and Lobby.transport() == null, "빈 이름으로 입장하지 않음")
	ch._name_edit.text = "가나다라마바사아자차카타파하가나다"   # 17자
	_check(not ch._validate() and ch._submit_button.disabled, "17자 닉네임 거부")
	ch._name_edit.text = "바다솔"
	ch._select(5, false)
	ch._submit()
	await _wait_until(func(): return scene._local != null, 5.0)
	_check(Account.has_profile() and Account.nickname() == "바다솔" and Account.look() == 5, "프로필 저장 (닉네임·외형)")
	_check(scene._local.display_name == "바다솔" and scene._local.look == 5, "고른 이름·외형으로 입장")
	_check(Lobby.players[Lobby.local_id]["look"] == 5, "외형이 join 으로 서버(목업)에 전달됨")
	_check(Lobby.players.size() == 5 and Lobby.local_id != "", "접속: 나 + 봇 4명 (%d명)" % Lobby.players.size())
	_check(scene._avatars.size() == Lobby.players.size(), "플레이어마다 아바타 하나")
	_check(scene._npcs.size() == 4, "NPC 4명 배치")
	_check(scene._local.position.distance_to(scene._world.spawn_px) < 1.0, "시작 위치에서 시작")
	_check(scene._world.lamp_px != Vector2.INF, "등대 불빛 위치")
	await _test_settings(scene)

	# 내 위치 동기화: 낚시 자리로 옮기면 서버(목업)가 내 위치를 안다
	var spot: Dictionary = {}
	for s in scene._world.fishing_spots:
		if scene._world.zone_at(s["pos"]) == "선착장":
			spot = s
			break
	scene.teleport_local(spot["pos"], spot["dir"])
	await get_tree().create_timer(0.3).timeout
	var mock: MockPresence = Lobby.transport()
	_check(mock.local_position().distance_to(spot["pos"]) < 1.0, "내 위치가 서버로 전달됨")

	var total_before := 0
	for id in GameState.inventory:
		total_before += GameState.inventory[id]
	var caught: Array = []
	scene.cycle_finished.connect(func(ok: bool, fid: String):
		if ok:
			caught.append(fid))
	Engine.time_scale = 4.0
	for kind in ["reel", "arrows"]:
		scene.force_minigame = kind
		scene.autoplay = true
		var n := caught.size()
		await _wait_until(func(): return caught.size() > n, 120.0)
		scene.autoplay = false
		await _wait_until(func(): return scene.state == scene.State.RESULT, 10.0)
		scene._close_result()
		_check(caught.size() > n, "자동 플레이로 물고기 획득 — %s 미니게임 (%s)" % [kind, caught.back() if caught.size() > n else "-"])
	Engine.time_scale = 1.0
	await _wait_until(func(): return feed["local_catch"] >= 2, 5.0)
	var total_after := 0
	for id in GameState.inventory:
		total_after += GameState.inventory[id]
	_check(total_after == total_before + 2, "가방 수량 +2 (%d → %d)" % [total_before, total_after])
	_check(feed["local_catch"] >= 2, "내 획득이 방 전체 알림(catch)으로 돌아옴")
	_check(feed["other_states"] > 0, "다른 플레이어 낚시 상태 수신 (%d건)" % feed["other_states"])
	_check(feed["other_moves"] > 0, "다른 플레이어 이동 수신 (%d건)" % feed["other_moves"])

	# 걷기: 오른쪽 키를 누르고 있으면 움직이고, 바다로는 못 들어간다
	scene.teleport_local(scene._world.spawn_px, 3)
	var start: Vector2 = scene._local.position
	scene.move_override = Vector2(1, 0)
	await get_tree().create_timer(0.4).timeout
	scene.move_override = Vector2.ZERO
	await get_tree().process_frame
	_check(scene._local.position.x > start.x + 10.0 and scene._local.dir == 0, "오른쪽으로 걷기 (%.0f → %.0f)" % [start.x, scene._local.position.x])
	# 선착장 끝에서 아래로 계속 걸어도 바다에 빠지지 않는다
	scene.teleport_local(WorldMap.cell_center(Vector2i(39, 59)), 3)
	scene.move_override = Vector2(0, 1)
	await get_tree().create_timer(0.5).timeout
	scene.move_override = Vector2.ZERO
	await get_tree().process_frame
	_check(scene._world.is_walkable_px(scene._local.position) and scene._local.position.y < 60 * 16, "바다로는 못 걸어 들어감")

	# NPC: 도감 관리인 → 등록 대기 물고기 등록, 상인 → 판매 창 (대화는 자동 진행)
	scene._dialogue.auto = true
	var pending := GameState.pending_registration()
	_check(not pending.is_empty(), "잡은 물고기가 등록 대기 중 (%d종)" % pending.size())
	await scene.npc_action(scene.npc_by_role("curator"))
	_check(GameState.pending_registration().is_empty() and GameState.is_discovered(pending[0]), "도감 관리인에게 등록")
	_check(scene._collection.is_open() and scene._collection._tabs.current_tab == 1, "등록 후 도감 화면")
	scene._collection.close()
	await scene.npc_action(scene.npc_by_role("merchant"))
	_check(scene._collection.is_open() and scene._collection._can_sell, "상인과 대화하면 판매 가능한 가방")
	var fid := ""
	for id in GameState.inventory:
		fid = id
	var before := GameState.balance
	await scene._collection._sell(fid, 1)
	_check(GameState.balance > before or FishDB.get_fish(fid).base_price == 0, "상인에게 판매 (%d → %dG)" % [before, GameState.balance])
	scene._collection.close()
	scene._collection.open(0)
	_check(not scene._collection._can_sell, "그냥 연 가방에서는 못 팖")
	scene._collection.close()
	await scene.npc_action(scene.npc_by_role("keeper"))
	_check(not scene._dialogue.visible, "등대지기 대화가 끝남")

	# 상인 → 오늘의 시세
	scene._dialogue.auto_choice = 1
	await scene.npc_action(scene.npc_by_role("merchant"))
	scene._dialogue.auto_choice = 0
	_check(scene._market.is_open(), "상인 대화에서 시세표 열기")
	scene._market.close_window()

	# 시세(market): 목업이 보낸 시세가 판매 기대값에 쓰인다
	var mock_p: MockPresence = Lobby.transport()
	mock_p.push_market()
	await get_tree().process_frame
	_check(Market.live and Market.update_count >= 1, "시세 메시지 수신")
	var some: FishData = FishDB.fish_list[1]
	_check(Market.price_of(some.id) == Market.prices[some.id] and Market.expected_total(some.id, 3) == Market.price_of(some.id) * 3, "판매 기대값 = 시세 × 수량")

	# HUD 단축키: P 시세 · R 랭킹 (창이 열려 있으면 다른 단축키 차단)
	_tap(KEY_P)
	_check(scene._market.is_open() and scene._ui_open(), "P 로 시세표 열기")
	_tap(KEY_R)
	_check(not scene._ranking.is_open(), "시세표가 열린 동안 랭킹 단축키 차단")
	_tap(KEY_ESCAPE)
	_check(not scene._market.is_open(), "Esc 로 시세표 닫기")
	_tap(KEY_R)
	_check(scene._ranking.is_open(), "R 로 랭킹 열기")
	await _wait_until(func(): return not scene._ranking.last_result.is_empty(), 3.0)
	_check(str(scene._ranking.last_result.get("status", "")) == "ok", "랭킹 불러오기")
	_tap(KEY_R)
	_check(not scene._ranking.is_open(), "R 로 랭킹 닫기")

	# 희귀어 전체 알림 → 배너
	# 봇이 희귀어를 낚아 이미 배너가 떠 있을 수 있으므로 "보여 줌 + 대기" 합으로 센다
	var banner: RareBanner = scene._banner
	var banner_before: int = banner.shown_count + banner.queue.size()
	Lobby.receive({"type": "rare_catch", "name": "등대지기", "fishId": "golden_carp"})
	Lobby.receive({"type": "rare_catch", "name": "등대지기", "fishId": "golden_carp"})   # 중복
	await get_tree().process_frame
	_check(banner.showing and banner.shown_count + banner.queue.size() == banner_before + 1, "희귀어 알림 배너 (중복은 한 번)")

	# 캐릭터 변경 → 같은 방에 다시 join → 내 아바타 갱신
	scene._settings.open()
	scene._settings.character_requested.emit()
	await get_tree().process_frame
	_check(ch.is_open() and not ch.create_mode, "설정에서 캐릭터 변경 열기")
	scene._settings.close()
	ch._name_edit.text = "구름낚시"
	ch._select(2, false)
	ch._submit()
	await _wait_until(func(): return scene._local != null and scene._local.display_name == "구름낚시", 3.0)
	_check(scene._local != null and scene._local.display_name == "구름낚시" and scene._local.look == 2, "닉네임·외형 변경이 내 캐릭터에 반영")
	_check(Lobby.display_name_of(Lobby.local_id) == "구름낚시", "변경한 닉네임이 방 목록에도 반영")
	_check(scene._avatars.size() == Lobby.players.size(), "다시 join 해도 캐릭터가 겹치지 않음")

	# 로그아웃 요청 신호 (App 이 받는다): 두 번 눌러야 나감
	var logout := {"n": 0}
	scene.logout_requested.connect(func(): logout["n"] += 1)
	scene._settings.open()
	scene._settings._on_logout()
	_check(logout["n"] == 0, "로그아웃은 한 번 더 눌러야 확인")
	scene._settings._on_logout()
	_check(logout["n"] == 1, "로그아웃 확인 후 요청")
	scene._settings.close()

	scene.queue_free()
	await get_tree().process_frame
	_check(Lobby.players.is_empty(), "장면을 나가면 방에서 나감")
