extends Node2D
## 낚시 장면 (온라인). 긴 선착장 두 줄에 낚시 자리가 Lobby.SPOT_COUNT 개 있고, 같은 방의 플레이어가 함께 보인다.
## 한 화면(640x360)에 자리 16개가 들어온다.
## 카메라는 내 캐릭터를 따라간다.
##
## 내 낚시 한 사이클: 캐스팅 → 입질 대기 → 챔질 → 릴링 미니게임 → 판정 → Backend.fish() 로 서버 확정 → 획득
## 각 단계는 Lobby.set_local_state() 로 같은 방 사람들에게 보인다.
##
## 조작: Space / 마우스 왼쪽 (누르고 있다가 떼서 던지기, ! 에 챔질, 릴링 중 누르고 있기)
##       ← → / A D: 같은 줄 빈자리로, ↑ ↓ / W S: 다른 줄로 옮기기 (대기 중일 때)   Tab/I 가방 · B 도감 · U 상점

signal cycle_finished(success: bool, fish_id: String)

enum State { CONNECTING, READY, CHARGING, CASTING, WAITING, BITE, REELING, RESOLVING, RESULT, MESSAGE }

const ROD_ICON := "res://assets/thirdparty/limezu/fishing/rod_icon.png"

const VIEW_SIZE := Vector2(640, 360)
const WORLD_WIDTH := 1280.0
const HORIZON_Y := 80.0
const PIER_TOP := 132.0                         # 첫 줄 선착장 위쪽 (줄마다 ROW_GAP 아래로)
const FEET_OFFSET := 16.0                       # 선착장 위쪽에서 발까지
const PIER_DEPTH := 24.0
const ROW_GAP := 110.0
const SPOT_START_X := 70.0
const SPOT_GAP := 76.0
const FEED_MAX := 4

var state: State = State.CONNECTING
var autoplay: bool = false                      # 테스트용 자동 진행

var _power: float = 0.0
var _charge_t: float = 0.0
var _wait_left: float = 0.0
var _bite_left: float = 0.0
var _msg_left: float = 0.0
var _time: float = 0.0

var _avatars: Dictionary = {}                   # player id -> PlayerAvatar
var _local: PlayerAvatar
var _camera: Camera2D
var _avatar_layer: Node2D

var _top_label: Label
var _room_label: Label
var _hint_label: Label
var _feed: VBoxContainer
var _reel: ReelMinigame
var _result_panel: PanelContainer
var _result_title: Label
var _result_icon: FishIconView
var _result_text: Label
var _collection: CollectionPanel


func _ready() -> void:
	randomize()
	_avatar_layer = Node2D.new()
	_avatar_layer.y_sort_enabled = true
	add_child(_avatar_layer)
	_camera = Camera2D.new()
	_camera.position = VIEW_SIZE * 0.5
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = int(WORLD_WIDTH)
	_camera.limit_bottom = int(VIEW_SIZE.y)
	_camera.position_smoothing_enabled = true
	_camera.position_smoothing_speed = 6.0
	add_child(_camera)
	_build_hud()

	GameState.changed.connect(_update_top)
	Backend.request_started.connect(func(_op): _update_top())
	Backend.request_finished.connect(func(_r): _update_top())
	Lobby.player_joined.connect(_on_player_joined)
	Lobby.player_left.connect(_on_player_left)
	Lobby.player_moved.connect(_on_player_moved)
	Lobby.player_state_changed.connect(_on_player_state)
	Lobby.catch_announced.connect(_on_catch_announced)
	Lobby.connection_changed.connect(_on_connection_changed)
	Lobby.server_error.connect(_on_server_error)

	_update_top()
	_enter(State.CONNECTING)
	Lobby.join()
	Sfx.play_bgm()


func _exit_tree() -> void:
	Lobby.leave()


static func spot_pos(spot: int) -> Vector2:
	var row := spot / Lobby.SPOTS_PER_ROW
	var col := spot % Lobby.SPOTS_PER_ROW
	return Vector2(SPOT_START_X + col * SPOT_GAP, PIER_TOP + row * ROW_GAP + FEET_OFFSET)


# --- HUD ------------------------------------------------------------------

func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(root)

	if ResourceLoader.exists(ROD_ICON):
		var rod := TextureRect.new()
		rod.texture = load(ROD_ICON)
		rod.position = Vector2(6, 6)
		root.add_child(rod)
	_top_label = _outlined_label()
	_top_label.position = Vector2(26, 4)
	root.add_child(_top_label)
	_room_label = _outlined_label()
	_room_label.position = Vector2(26, 20)
	root.add_child(_room_label)

	var buttons := HBoxContainer.new()
	buttons.position = Vector2(470, 4)
	root.add_child(buttons)
	for spec in [["가방", 0], ["도감", 1], ["상점", 2]]:
		var b := Button.new()
		b.text = spec[0]
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_open_collection.bind(spec[1]))
		buttons.add_child(b)

	# 같은 방 소식 (획득·입장·퇴장)
	_feed = VBoxContainer.new()
	_feed.position = Vector2(8, 38)
	_feed.size = Vector2(320, 64)
	_feed.add_theme_constant_override("separation", 0)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_feed)

	_hint_label = _outlined_label()
	_hint_label.position = Vector2(8, 318)
	_hint_label.size = Vector2(624, 36)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	root.add_child(_hint_label)

	_reel = ReelMinigame.new()
	_reel.position = Vector2(590, 130)
	_reel.finished.connect(_on_reel_finished)
	root.add_child(_reel)

	_build_result_panel(root)

	_collection = CollectionPanel.new()
	_collection.closed.connect(_update_hint)
	root.add_child(_collection)


func _outlined_label() -> Label:
	var l := Label.new()
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _build_result_panel(root: Control) -> void:
	_result_panel = PanelContainer.new()
	_result_panel.position = Vector2(190, 110)
	_result_panel.size = Vector2(260, 110)
	_result_panel.visible = false
	root.add_child(_result_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_result_panel.add_child(row)
	_result_icon = FishIconView.new()
	_result_icon.custom_minimum_size = Vector2(64, 64)
	row.add_child(_result_icon)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	_result_title = Label.new()
	_result_title.add_theme_font_size_override("font_size", 16)
	col.add_child(_result_title)
	_result_text = Label.new()
	_result_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_text.custom_minimum_size = Vector2(170, 0)
	col.add_child(_result_text)


# --- Lobby 이벤트 ----------------------------------------------------------

func _on_player_joined(info: Dictionary) -> void:
	if _avatars.has(info["id"]):
		return
	var a := PlayerAvatar.new()
	var local: bool = info["id"] == Lobby.local_id
	a.setup(info["id"], info["name"], info["look"], local)
	a.spot = info["spot"]
	a.position = spot_pos(a.spot)
	a.state = info["state"]
	_avatar_layer.add_child(a)
	_avatars[info["id"]] = a
	if local:
		_local = a
		_local.cast_finished.connect(_on_local_cast_finished)
		_camera.position = Vector2(a.position.x, VIEW_SIZE.y * 0.5)
		_camera.reset_smoothing()
		_enter(State.READY)
	elif state != State.CONNECTING:
		_add_feed("%s 입장" % info["name"], Color(0.75, 0.85, 1.0))
	_update_top()


func _on_player_left(id: String) -> void:
	var a: PlayerAvatar = _avatars.get(id)
	if a == null:
		return
	_avatars.erase(id)
	if a == _local:
		_local = null
	else:
		_add_feed("%s 퇴장" % a.display_name, Color(0.7, 0.7, 0.7))
	a.queue_free()
	_update_top()


func _on_player_moved(id: String, spot: int) -> void:
	var a: PlayerAvatar = _avatars.get(id)
	if a == null:
		return
	a.spot = spot
	var tw := create_tween()
	tw.tween_property(a, "position", spot_pos(spot), 0.35).set_trans(Tween.TRANS_SINE)


func _on_player_state(id: String, s: String) -> void:
	var a: PlayerAvatar = _avatars.get(id)
	if a != null and a != _local:   # 내 상태는 이미 화면에 반영했다
		a.set_state(s)


func _on_catch_announced(id: String, fish_id: String) -> void:
	var f := FishDB.get_fish(fish_id)
	var a: PlayerAvatar = _avatars.get(id)
	if f == null or a == null:
		return
	a.show_catch(f)
	var who := "나" if a == _local else a.display_name
	_add_feed("%s: %s 낚음!" % [who, f.display_name], FishDB.rarity_color(f.rarity))
	if a != _local and float(FishDB.rarities.get(f.rarity, {}).get("order", 0)) >= 4.0:
		Sfx.play("rare")


func _on_connection_changed(ok: bool, text: String) -> void:
	if not ok:
		_reel.stop()
		_result_panel.visible = false
		_enter(State.CONNECTING)
		_hint_label.text = text
	_update_top()


func _on_server_error(code: String) -> void:
	if code == "spot_taken":
		_hint_label.text = "그 자리는 이미 누가 있어요."
	else:
		_hint_label.text = "서버 오류: %s" % code


func _add_feed(text: String, color: Color) -> void:
	var l := _outlined_label()
	l.text = text
	l.modulate = color
	l.custom_minimum_size = Vector2(320, 0)
	l.clip_text = true
	_feed.add_child(l)
	while _feed.get_child_count() > FEED_MAX:
		var old := _feed.get_child(0)
		_feed.remove_child(old)
		old.queue_free()
	var tw := l.create_tween()
	tw.tween_interval(8.0)
	tw.tween_property(l, "modulate:a", 0.0, 1.5)


# --- 내 낚시 상태 기계 -----------------------------------------------------

func _enter(s: State) -> void:
	state = s
	var shared := ""
	match s:
		State.READY:
			shared = "idle"
		State.CHARGING:
			_charge_t = 0.0
			_power = 0.0
			shared = "charging"
		State.CASTING:
			Sfx.play("cast")
			shared = "casting"
		State.WAITING:
			# 세게 던질수록 빨리 문다. 어떤 물고기인지는 서버가 정하므로 여기서는 시간만 바꾼다.
			_wait_left = randf_range(1.5, 4.0) * lerpf(1.2, 0.6, _power)
			shared = "waiting"
		State.BITE:
			Sfx.play("bite")
			_bite_left = GameState.bite_window_sec()
			shared = "bite"
		State.REELING:
			Sfx.play("hook")
			# 서버가 어종을 확정하기 전이라 난이도는 낚싯대 단계 + 무작위 "입질 세기"로 정한다.
			# (백엔드에 입질 단계 API가 생기면 그 어종의 difficulty 를 쓰면 된다 — README 참고)
			var difficulty := clampf(randf_range(0.15, 0.85) - 0.03 * GameState.rod_level, 0.05, 0.95)
			_reel.auto_play = autoplay
			_reel.start(difficulty, GameState.reel_zone_size())
			shared = "reeling"
		State.RESOLVING:
			shared = "caught"
			_resolve_catch()
		State.RESULT:
			_result_panel.visible = true
		State.MESSAGE:
			shared = "idle"
	if shared != "" and _local != null:
		_local.set_state(shared)
		Lobby.set_local_state(shared)
	_update_hint()


func _process(delta: float) -> void:
	_time += delta
	if _local != null:
		_camera.position = Vector2(_local.position.x, VIEW_SIZE.y * 0.5)
	match state:
		State.CHARGING:
			_charge_t += delta
			_power = pingpong(_charge_t * 1.3, 1.0)
			_local.power = _power
			if autoplay and _power > 0.7:
				_enter(State.CASTING)
		State.WAITING:
			_wait_left -= delta
			if _wait_left <= 0.0:
				_enter(State.BITE)
		State.BITE:
			_bite_left -= delta
			if autoplay:
				_enter(State.REELING)
			elif _bite_left <= 0.0:
				_show_message("놓쳤다… 물고기가 미끼만 먹고 도망갔다.")
		State.MESSAGE:
			_msg_left -= delta
			if _msg_left <= 0.0:
				_enter(State.READY)
		State.READY:
			if autoplay:
				_enter(State.CHARGING)
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if _collection.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB, KEY_I:
				_open_collection(0)
				return
			KEY_B:
				_open_collection(1)
				return
			KEY_U:
				_open_collection(2)
				return
			KEY_LEFT, KEY_A:
				_try_move(-1)
				return
			KEY_RIGHT, KEY_D:
				_try_move(1)
				return
			KEY_UP, KEY_W:
				_try_move_row(-1)
				return
			KEY_DOWN, KEY_S:
				_try_move_row(1)
				return
	var pressed := _is_action_press(event)
	var released := _is_action_release(event)
	if not pressed and not released:
		return
	get_viewport().set_input_as_handled()
	match state:
		State.READY:
			if pressed:
				_enter(State.CHARGING)
		State.CHARGING:
			if released:
				_enter(State.CASTING)
		State.WAITING:
			if pressed:
				_show_message("너무 일찍 감았다. 아무것도 없었다.")
		State.BITE:
			if pressed:
				_enter(State.REELING)
		State.RESULT:
			if pressed:
				_result_panel.visible = false
				_enter(State.READY)


func _is_action_press(e: InputEvent) -> bool:
	if e is InputEventKey:
		return e.pressed and not e.echo and e.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]
	if e is InputEventMouseButton:
		return e.pressed and e.button_index == MOUSE_BUTTON_LEFT
	return false


func _is_action_release(e: InputEvent) -> bool:
	if e is InputEventKey:
		return not e.pressed and e.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]
	if e is InputEventMouseButton:
		return not e.pressed and e.button_index == MOUSE_BUTTON_LEFT
	return false


func _try_move(dir: int) -> void:
	if state != State.READY or _local == null:
		return
	var target := Lobby.next_free_spot(_local.spot, dir)
	if target < 0:
		_hint_label.text = "그쪽에는 빈자리가 없어요."
		return
	Lobby.request_move(target)


func _try_move_row(dir_row: int) -> void:
	if state != State.READY or _local == null:
		return
	var target := Lobby.free_spot_other_row(_local.spot, dir_row)
	if target < 0:
		_hint_label.text = "그쪽 줄로는 갈 수 없어요."
		return
	Lobby.request_move(target)


func _on_local_cast_finished() -> void:
	if state == State.CASTING:
		_enter(State.WAITING)


func _on_reel_finished(success: bool) -> void:
	if success:
		_enter(State.RESOLVING)
	else:
		_show_message("줄이 끊어졌다! 다음엔 놓치지 말자.")


## 미니게임 성공 → 서버에 보상 확정을 요청한다. 어떤 물고기인지는 서버 응답으로 처음 알게 된다.
## 방 전체 알림(catch)은 서버가 보낸다 (오프라인에서는 MockPresence 가 대신).
func _resolve_catch() -> void:
	var res: BackendResult = await Backend.fish()
	if state != State.RESOLVING:
		return
	if not res.ok:
		_show_message("서버 확인 실패: %s (request_id %s)" % [res.error_text(), res.request_id])
		return
	var caught := GameState.apply_fish(res)
	if caught.is_empty():
		_show_message("알 수 없는 물고기를 받았습니다 (fishId=%s)" % res.get_str("fishId"))
		return
	var f: FishData = caught["fish"]
	var rare: bool = float(FishDB.rarities.get(f.rarity, {}).get("order", 0)) >= 3.0
	Sfx.play("rare" if rare else "catch")
	_result_icon.fish = f
	_result_title.text = f.display_name
	_result_title.modulate = FishDB.rarity_color(f.rarity)
	var lines := PackedStringArray()
	lines.append("[%s]  x%d   기준가 %dG" % [FishDB.rarity_name(f.rarity), caught["quantity"], f.base_price])
	if caught["first_time"]:
		lines.append("새로운 물고기! 도감에 등록했다.")
	lines.append(_flavor_line(f))
	_result_text.text = "\n".join(lines)
	_enter(State.RESULT)
	cycle_finished.emit(true, f.id)


func _flavor_line(f: FishData) -> String:
	match f.rarity:
		"junk":
			return "…이것도 낚시의 일부다."
		"common":
			return "손맛 좋다!"
		"uncommon":
			return "제법 묵직했다."
		"rare":
			return "주변 사람들이 쳐다본다!"
		_:
			return "선착장이 술렁인다!"


func _show_message(text: String) -> void:
	_reel.stop()
	Sfx.play("fail")
	_msg_left = 1.6
	_enter(State.MESSAGE)
	_hint_label.text = text
	cycle_finished.emit(false, "")


func _open_collection(tab: int) -> void:
	if state in [State.READY, State.MESSAGE, State.RESULT, State.CONNECTING]:
		_collection.open(tab)
	else:
		_hint_label.text = "낚시 중에는 가방을 열 수 없어요."


func _update_top() -> void:
	var busy := "  (통신 중…)" if Backend.busy else ""
	_top_label.text = "골드 %d   낚싯대 Lv.%d%s" % [GameState.balance, GameState.rod_level, busy]
	var net := "오프라인 목업" if Backend.is_offline() else Backend.base_url
	_room_label.text = "%s · %d명 · %s" % [Lobby.room, Lobby.players.size(), net]


func _update_hint() -> void:
	if _collection != null and _collection.visible:
		return
	match state:
		State.CONNECTING:
			_hint_label.text = "선착장에 접속하는 중…"
		State.READY:
			_hint_label.text = "Space(또는 클릭)를 꾹 눌렀다 떼서 던지기\n←→↑↓ 자리 옮기기 · Tab 가방 · B 도감 · U 상점"
		State.CHARGING:
			_hint_label.text = "힘 모으는 중… 떼면 던진다"
		State.CASTING, State.WAITING:
			_hint_label.text = "입질을 기다리는 중… (!가 뜨면 바로 Space)"
		State.BITE:
			_hint_label.text = "지금이야! Space!"
		State.REELING:
			_hint_label.text = "Space를 누르고 있으면 초록 구간이 올라간다\n물고기를 구간 안에 두자!"
		State.RESOLVING:
			_hint_label.text = "끌어올리는 중… (서버 확인)"
		State.RESULT:
			_hint_label.text = "Space로 계속"


# --- 배경 그리기 (월드 좌표) ----------------------------------------------

func _draw() -> void:
	var w := WORLD_WIDTH
	# 하늘
	var sky_top := Color(0.98, 0.72, 0.55)
	var sky_bottom := Color(0.99, 0.88, 0.7)
	for i in 10:
		draw_rect(Rect2(0, HORIZON_Y * i / 10.0, w, HORIZON_Y / 10.0 + 1), sky_top.lerp(sky_bottom, i / 9.0))
	# 먼 산
	var hills := PackedVector2Array([Vector2(0, HORIZON_Y)])
	for x in range(0, int(w) + 1, 40):
		hills.append(Vector2(x, HORIZON_Y - 18 - 9 * sin(x * 0.013) - 5 * sin(x * 0.05)))  # 항상 수평선 위
	hills.append(Vector2(w, HORIZON_Y))
	draw_colored_polygon(hills, Color(0.55, 0.5, 0.65))
	# 물
	draw_rect(Rect2(0, HORIZON_Y, w, VIEW_SIZE.y - HORIZON_Y), Color(0.2, 0.45, 0.66))
	for row in 15:
		var y := HORIZON_Y + 8 + row * 19
		var off := fmod(_time * (6.0 + row * 1.5), 64.0)
		for x in range(-64, int(w) + 64, 64):
			var px := x + off + (row % 2) * 32
			draw_line(Vector2(px, y), Vector2(px + 10 + row % 5, y), Color(0.55, 0.75, 0.9, 0.4), 1.0)
	# 선착장 줄마다: 위에서 본 판자 + 앞면 + 기둥 + 자리 표시
	for row in Lobby.ROWS:
		var top := PIER_TOP + row * ROW_GAP
		var bottom := top + PIER_DEPTH
		var pier := Rect2(20, top, w - 40, PIER_DEPTH)
		for x in range(int(pier.position.x) + 30, int(pier.end.x), 64):
			draw_rect(Rect2(x, bottom, 5, 16), Color(0.28, 0.18, 0.11))
		draw_rect(pier, Color(0.62, 0.43, 0.26))
		for x in range(int(pier.position.x), int(pier.end.x), 10):
			draw_line(Vector2(x, top), Vector2(x, bottom), Color(0.5, 0.34, 0.2), 1.0)
		draw_rect(Rect2(pier.position.x, bottom, pier.size.x, 4), Color(0.36, 0.24, 0.14))
	for s in Lobby.SPOT_COUNT:
		var p := spot_pos(s)
		draw_rect(Rect2(p.x - 8, p.y - 1, 16, 2), Color(0.45, 0.3, 0.18))
