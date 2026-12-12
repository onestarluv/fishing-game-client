extends Node
## 창을 띄워 주요 화면을 PNG로 저장한다.
##   Godot --path . res://tests/screenshot.tscn -- --no-save --out=<폴더>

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
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	add_child(scene)
	await _wait(6.0)
	await _shot(out, "01_pier")
	scene.autoplay = true
	while scene.state != scene.State.REELING:
		await get_tree().process_frame
	await _wait(1.2)
	await _shot(out, "02_reeling")
	while scene.state != scene.State.RESULT:
		await get_tree().process_frame
	scene.autoplay = false
	await _wait(0.8)
	await _shot(out, "03_result")
	scene._result_panel.visible = false
	scene._enter(scene.State.READY)
	scene._collection.open(0)
	await _wait(0.3)
	await _shot(out, "04_bag")
	scene._collection.open(1)
	await _wait(0.3)
	await _shot(out, "05_dex")
	get_tree().quit()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _shot(dir: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("saved ", name)
