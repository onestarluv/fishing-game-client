extends Node
## 창을 띄워 주요 화면을 PNG로 저장한다.
##   Godot --path . res://tests/screenshot.tscn -- --no-save --out=<폴더>

var _scene: Node


func _ready() -> void:
	var out := "user://screenshots"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out)
	Backend.mock = MockBackend.new(500)
	Backend.mock_latency_sec = 0.0
	GameState.persist = false
	GameState.apply_profile(Backend.mock.snapshot())
	Lobby.bot_count = 16
	Lobby.has_nickname = false
	Lobby.player_name = ""
	_scene = load("res://scenes/main.tscn").instantiate()
	add_child(_scene)
	await _wait(0.3)
	await _shot(out, "00_welcome")
	_scene._settings._nickname.text = "바다솔"
	_scene._settings._apply_name()
	while _scene._local == null:
		await get_tree().process_frame
	await _wait(1.0)
	await _shot(out, "01_town")
	_scene._open_settings()
	await _wait(0.2)
	await _shot(out, "01_settings")
	_scene._settings.close()
	_scene._open_collection(0)
	await _wait(0.2)
	await _shot(out, "01_bag")
	_scene._collection.close()
	# 해변 · 선착장
	_scene.teleport_local(WorldMap.cell_center(Vector2i(39, 44)), 3)
	await _wait(5.0)
	await _shot(out, "02_beach_pier")
	# 등대 언덕
	_scene.teleport_local(WorldMap.cell_center(Vector2i(88, 21)), 3)
	await _wait(1.0)
	await _shot(out, "03_lighthouse")
	# 선착장 끝에서 낚시: 릴 감기
	_scene.teleport_local(WorldMap.cell_center(Vector2i(39, 59)), 3)
	_scene.force_minigame = "reel"
	_scene.autoplay = true
	while _scene.state != _scene.State.REELING:
		await get_tree().process_frame
	await _wait(1.2)
	await _shot(out, "04_reeling")
	# 프레임 검사용으로만 위치를 바꿔 위아래 끝과 잡기 구간을 확인한다.
	var reel: ReelMinigame = _scene._reel
	reel.set_process(false)
	var previous := [reel.fish_pos, reel.zone_pos, reel.progress]
	for sample in [[0.03, 0.0, 0.16, "bottom"], [0.97, 0.48, 0.45, "top"], [0.58, 0.46, 0.72, "inside"]]:
		reel.fish_pos = sample[0]
		reel.zone_pos = sample[1]
		reel.progress = sample[2]
		reel.queue_redraw()
		await _shot(out, "04_reeling_" + sample[3])
	reel.fish_pos = previous[0]
	reel.zone_pos = previous[1]
	reel.progress = previous[2]
	reel.set_process(true)
	while _scene.state != _scene.State.RESULT:
		await get_tree().process_frame
	_scene.autoplay = false
	await _wait(0.6)
	await _shot(out, "06_result")
	_scene._close_result()
	# 방향키
	_scene.force_minigame = "arrows"
	_scene.autoplay = true
	while _scene.state != _scene.State.REELING:
		await get_tree().process_frame
	_scene._arrows.auto_play = false
	_scene._arrows.press(_scene._arrows.sequence[0])
	_scene._arrows.press(_scene._arrows.sequence[1])
	await _wait(0.3)
	await _shot(out, "05_arrows")
	_scene._arrows.press((_scene._arrows.sequence[2] + 1) % 4)
	await _wait(0.08)
	await _shot(out, "05_arrows_wrong")
	_scene._arrows.auto_play = true
	while _scene.state != _scene.State.RESULT:
		await get_tree().process_frame
	_scene.autoplay = false
	_scene._close_result()
	# 마을: 도감 관리인과 대화
	var curator: Npc = _scene.npc_by_role("curator")
	_scene.teleport_local(curator.position + Vector2(0, 18), 1)
	await _wait(0.8)
	await _shot(out, "07_npc_near")
	_scene._talk(curator)
	await _wait(1.5)
	await _shot(out, "08_dialogue")
	_scene._dialogue._advance_signal(0)
	await _wait(0.4)
	_scene._dialogue._text.visible_characters = -1
	await _wait(0.2)
	_scene._dialogue._advance_signal(0)
	await _wait(0.5)
	await _shot(out, "09_dex")
	_scene._collection.close()
	await _wait(0.3)
	var merchant: Npc = _scene.npc_by_role("merchant")
	_scene.teleport_local(merchant.position + Vector2(0, 18), 1)
	await _wait(0.5)
	_scene._collection.open(0, {"sell": true})
	await _wait(0.3)
	await _shot(out, "10_sell")
	get_tree().quit()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _shot(dir: String, shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(shot_name + ".png"))
	print("saved ", shot_name)
