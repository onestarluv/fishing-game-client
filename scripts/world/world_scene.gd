extends Node2D
## 메인 장면: 걸어 다니는 항구 맵 (온라인).
## 마을(도감관·어시장·낚시점) — 모래 해변·선착장 — 등대 언덕이 한 맵에 있고, 같은 방 플레이어가 함께 돌아다닌다.
##
## 흐름: 바닷가에서 낚시 → 가방에 담김 → 마을로 돌아와
##        어시장 상인에게 팔기 · 도감 관리인에게 새 물고기 등록 · 낚시점에서 낚싯대 강화
## 낚시 한 번: 물가에서 Space 꾹 → 떼서 던지기 → 입질(!)에 Space → 미니게임(릴 감기 또는 방향키) → 서버 확정 → 획득
## 각 단계는 Lobby.set_local_state() 로, 위치는 Lobby.send_move() 로 같은 방 사람들에게 보인다.
##
## 조작: 방향키/WASD 이동 · Shift 달리기 · Space/E/Enter 말 걸기·던지기 · Tab/I 가방 · B 도감 · M 지도

signal cycle_finished(success: bool, fish_id: String)

enum State { CONNECTING, FREE, CHARGING, CASTING, WAITING, BITE, REELING, RESOLVING, RESULT, MESSAGE, BUSY }

const ROD_ICON := "res://assets/thirdparty/limezu/fishing/rod_icon.png"
const WALK_SPEED := 78.0
const RUN_SPEED := 125.0
const TALK_DISTANCE := 26.0
const MOVE_SEND_SEC := 0.1
const FEED_MAX := 4
const MINIMAP_SCALE := 1.2

var state: State = State.CONNECTING
var autoplay: bool = false                      # 테스트용 자동 진행 (낚시 자리에 세워 두면 알아서 낚는다)
var force_minigame: String = ""                 # 테스트용: "reel" / "arrows"
var minigame: String = ""                       # 이번 입질의 미니게임
var move_override: Vector2 = Vector2.ZERO       # 테스트용: 키 대신 이 방향으로 걷는다

var _world: WorldMap
var _actors: Node2D                             # 캐릭터·NPC·소품 (y 정렬)
var _camera: Camera2D
var _avatars: Dictionary = {}                   # player id -> PlayerAvatar
var _npcs: Array[Npc] = []
var _local: PlayerAvatar
var _target_npc: Npc = null
var _fish_dir: int = -1
var _zone: String = ""

var _power: float = 0.0
var _charge_t: float = 0.0
var _wait_left: float = 0.0
var _bite_left: float = 0.0
var _msg_left: float = 0.0
var _result_t: float = 0.0
var _send_t: float = 0.0
var _sent_pos: Vector2 = Vector2.INF
var _sent_dir: int = -1
var _sent_moving: bool = false
var _flash_left: float = 0.0

var _top_label: Label
var _room_label: Label
var _hint_label: Label
var _zone_banner: Label
var _feed: VBoxContainer
var _minimap: TextureRect
var _reel: ReelMinigame
var _arrows: ArrowMinigame
var _result_panel: PanelContainer
var _result_title: Label
var _result_icon: FishIconView
var _result_text: Label
var _collection: CollectionPanel
var _dialogue: DialogueBox


func _ready() -> void:
	randomize()
	_world = WorldMap.new()
	add_child(_world)
	if not _world.load_map("harbor"):
		return
	_actors = Node2D.new()
	_actors.y_sort_enabled = true
	add_child(_actors)
	_world.build(_actors)
	for def in _world.npc_defs:
		var n := Npc.new()
		n.setup(def)
		_actors.add_child(n)
		_npcs.append(n)

	_camera = Camera2D.new()
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = int(_world.size_px().x)
	_camera.limit_bottom = int(_world.size_px().y)
	_camera.position_smoothing_enabled = true
	_camera.position_smoothing_speed = 7.0
	_camera.position = _world.spawn_px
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
	Lobby.join(_world)
	Sfx.play_bgm()


func _exit_tree() -> void:
	Lobby.leave()


# --- HUD ------------------------------------------------------------------

func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiTheme.make()
	hud.add_child(root)

	var top_bar := ColorRect.new()          # 윗줄 글자가 맵 위에서도 읽히도록
	top_bar.color = Color(0, 0, 0, 0.35)
	top_bar.size = Vector2(640, 36)
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top_bar)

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
	buttons.position = Vector2(514, 4)
	root.add_child(buttons)
	for spec in [["가방", _open_collection.bind(0)], ["도감", _open_collection.bind(1)], ["지도", _toggle_minimap]]:
		var b := Button.new()
		b.text = spec[0]
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(spec[1])
		buttons.add_child(b)

	_minimap = TextureRect.new()
	_minimap.texture = ImageTexture.create_from_image(_world.make_minimap_image())
	_minimap.stretch_mode = TextureRect.STRETCH_SCALE
	_minimap.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_minimap.size = Vector2(_world.width, _world.height) * MINIMAP_SCALE
	_minimap.position = Vector2(636 - _minimap.size.x, 30)
	_minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_minimap.draw.connect(_draw_minimap_dots)
	root.add_child(_minimap)

	# 같은 방 소식 (획득·입장·퇴장)
	_feed = VBoxContainer.new()
	_feed.position = Vector2(8, 38)
	_feed.size = Vector2(320, 64)
	_feed.add_theme_constant_override("separation", 0)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_feed)

	_zone_banner = _outlined_label()
	_zone_banner.add_theme_font_size_override("font_size", 24)
	_zone_banner.add_theme_constant_override("outline_size", 6)
	_zone_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zone_banner.position = Vector2(120, 60)
	_zone_banner.size = Vector2(400, 32)
	_zone_banner.modulate.a = 0.0
	root.add_child(_zone_banner)

	_hint_label = _outlined_label()
	_hint_label.position = Vector2(8, 318)
	_hint_label.size = Vector2(624, 36)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	root.add_child(_hint_label)

	_reel = ReelMinigame.new()
	_reel.position = Vector2(590, 130)
	_reel.finished.connect(_on_minigame_finished)
	root.add_child(_reel)

	_arrows = ArrowMinigame.new()
	_arrows.position = Vector2(190, 70)
	_arrows.finished.connect(_on_minigame_finished)
	root.add_child(_arrows)

	_build_result_panel(root)

	_collection = CollectionPanel.new()
	_collection.closed.connect(_on_collection_closed)
	root.add_child(_collection)

	_dialogue = DialogueBox.new()
	root.add_child(_dialogue)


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


func _draw_minimap_dots() -> void:
	var s := MINIMAP_SCALE / WorldMap.TILE
	for n in _npcs:
		_minimap.draw_rect(Rect2(n.position * s - Vector2(1, 1), Vector2(2, 2)), Color(0.5, 1.0, 0.6))
	for id in _avatars:
		var a: PlayerAvatar = _avatars[id]
		if a != _local:
			_minimap.draw_rect(Rect2(a.position * s - Vector2(1, 1), Vector2(2, 2)), Color(1, 1, 1, 0.9))
	if _local != null:
		_minimap.draw_rect(Rect2(_local.position * s - Vector2(2, 2), Vector2(4, 4)), Color(1, 0.9, 0.3))
	_minimap.draw_rect(Rect2(Vector2.ZERO, _minimap.size), Color(0, 0, 0, 0.6), false, 1.0)


func _toggle_minimap() -> void:
	_minimap.visible = not _minimap.visible
	Sfx.play("click")


# --- Lobby 이벤트 ----------------------------------------------------------

func _on_player_joined(info: Dictionary) -> void:
	if _avatars.has(info["id"]):
		return
	var a := PlayerAvatar.new()
	var local: bool = info["id"] == Lobby.local_id
	a.setup(info["id"], info["name"], info["look"], local)
	a.position = info["pos"]
	a.dir = info["dir"]
	a.state = info["state"]
	if not local:
		a.target_pos = info["pos"]
	_actors.add_child(a)
	_avatars[info["id"]] = a
	if local:
		_local = a
		_local.cast_finished.connect(_on_local_cast_finished)
		_camera.position = a.position
		_camera.reset_smoothing()
		_enter(State.FREE)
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


func _on_player_moved(id: String, pos: Vector2, dir: int, moving: bool) -> void:
	var a: PlayerAvatar = _avatars.get(id)
	if a == null or a == _local:
		return
	a.target_pos = pos
	a.net_moving = moving
	a.set_dir(dir)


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
		_stop_minigames()
		_result_panel.visible = false
		_enter(State.CONNECTING)
		_flash_hint(text, 3.0)
	_update_top()


func _on_server_error(code: String) -> void:
	_flash_hint("서버 오류: %s" % code)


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


# --- 이동 · 상호작용 --------------------------------------------------------

func _process(delta: float) -> void:
	if _local != null:
		_camera.position = _local.position
		_update_zone()
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_update_hint()
	match state:
		State.FREE:
			_update_free(delta)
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
				_enter(State.FREE)
		State.RESULT:
			_result_t += delta
			if autoplay and _result_t > 0.3:
				_close_result()
	_send_position(delta)
	if _minimap.visible:
		_minimap.queue_redraw()


func _update_free(delta: float) -> void:
	if _local == null:
		return
	var input := move_override
	if input == Vector2.ZERO and not _ui_open():
		input = Vector2(
			float(Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A)),
			float(Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W)))
	if input != Vector2.ZERO:
		input = input.normalized()
		var speed := RUN_SPEED if Input.is_key_pressed(KEY_SHIFT) else WALK_SPEED
		var step := input * speed * delta
		var p := _local.position
		if _world.is_walkable_px(p + Vector2(step.x, 0)):
			p.x += step.x
		if _world.is_walkable_px(p + Vector2(0, step.y)):
			p.y += step.y
		_local.position = p
		_local.set_dir(_dir_from_input(input, _local.dir))
		_local.set_moving(true)
	else:
		_local.set_moving(false)

	# 가까운 NPC / 낚시 가능 여부
	var best: Npc = null
	var best_d := TALK_DISTANCE
	for n in _npcs:
		var d := n.position.distance_to(_local.position)
		if d < best_d:
			best = n
			best_d = d
	if best != _target_npc:
		if _target_npc != null:
			_target_npc.highlighted = false
		_target_npc = best
		if best != null:
			best.highlighted = true
	_fish_dir = -1 if best != null else _world.fishing_dir_at(_local.position, _local.dir)
	_update_hint()
	if autoplay and _fish_dir >= 0:
		_start_charging()


static func _dir_from_input(v: Vector2, current: int) -> int:
	var horiz := 0 if v.x > 0 else 2
	var vert := 3 if v.y > 0 else 1
	if absf(v.x) > 0.01 and absf(v.y) > 0.01:
		# 대각선: 지금 보는 방향이 둘 중 하나면 유지
		return current if current in [horiz, vert] else vert
	return horiz if absf(v.x) > absf(v.y) else vert


func _send_position(delta: float) -> void:
	if _local == null or not Lobby.connected:
		return
	_send_t -= delta
	if _send_t > 0.0:
		return
	var changed := _sent_pos == Vector2.INF or _local.position.distance_to(_sent_pos) > 0.5 \
		or _local.dir != _sent_dir or _local.moving != _sent_moving
	if not changed:
		return
	_send_t = MOVE_SEND_SEC
	_sent_pos = _local.position
	_sent_dir = _local.dir
	_sent_moving = _local.moving
	Lobby.send_move(_local.position, _local.dir, _local.moving)


func _update_zone() -> void:
	var z := _world.zone_at(_local.position)
	if z == _zone:
		return
	_zone = z
	_update_top()
	_zone_banner.text = z
	var tw := _zone_banner.create_tween()
	tw.tween_property(_zone_banner, "modulate:a", 1.0, 0.3)
	tw.tween_interval(1.4)
	tw.tween_property(_zone_banner, "modulate:a", 0.0, 0.6)


## 테스트·디버그: 내 캐릭터를 옮긴다
func teleport_local(pos: Vector2, dir: int) -> void:
	if _local == null:
		return
	_local.position = pos
	_local.set_dir(dir)
	_camera.position = pos
	_camera.reset_smoothing()
	_send_t = 0.0


func _ui_open() -> bool:
	return _collection.visible or _dialogue.visible


func _unhandled_input(event: InputEvent) -> void:
	if _ui_open():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB, KEY_I:
				_open_collection(0)
				get_viewport().set_input_as_handled()
				return
			KEY_B:
				_open_collection(1)
				get_viewport().set_input_as_handled()
				return
			KEY_M:
				_toggle_minimap()
				get_viewport().set_input_as_handled()
				return
	var pressed := _is_action_press(event)
	var released := _is_action_release(event)
	if not pressed and not released:
		return
	get_viewport().set_input_as_handled()
	match state:
		State.FREE:
			if pressed:
				if _target_npc != null:
					_talk(_target_npc)
				elif _fish_dir >= 0:
					_start_charging()
				else:
					_flash_hint("여기서는 낚시할 수 없어요. 물가나 선착장에서 바다 쪽을 보고 던지세요.")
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
				_close_result()


func _is_action_press(e: InputEvent) -> bool:
	if e is InputEventKey:
		return e.pressed and not e.echo and e.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_E]
	if e is InputEventMouseButton:
		return e.pressed and e.button_index == MOUSE_BUTTON_LEFT
	return false


func _is_action_release(e: InputEvent) -> bool:
	if e is InputEventKey:
		return not e.pressed and e.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_E]
	if e is InputEventMouseButton:
		return not e.pressed and e.button_index == MOUSE_BUTTON_LEFT
	return false


# --- 내 낚시 상태 기계 -----------------------------------------------------

func _start_charging() -> void:
	_local.set_moving(false)
	_local.set_dir(_fish_dir)
	_send_t = 0.0
	_send_position(0.0)   # 던지는 방향을 먼저 알린다
	_enter(State.CHARGING)


func _enter(s: State) -> void:
	state = s
	var shared := ""
	match s:
		State.FREE:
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
			minigame = force_minigame if force_minigame != "" else ("reel" if randf() < 0.5 else "arrows")
			if minigame == "reel":
				_reel.auto_play = autoplay
				_reel.start(difficulty, GameState.reel_zone_size())
			else:
				_arrows.auto_play = autoplay
				_arrows.start(difficulty, GameState.rod_level)
			shared = "reeling"
		State.RESOLVING:
			shared = "caught"
			_resolve_catch()
		State.RESULT:
			_result_t = 0.0
			_result_panel.visible = true
		State.MESSAGE:
			shared = "idle"
		State.BUSY:
			shared = "idle"
	if shared != "" and _local != null:
		if shared == "idle":
			_local.set_moving(false)
		_local.set_state(shared)
		Lobby.set_local_state(shared)
	_update_hint()


func _on_local_cast_finished() -> void:
	if state == State.CASTING:
		_enter(State.WAITING)


func _on_minigame_finished(success: bool) -> void:
	if state != State.REELING:
		return
	if success:
		_enter(State.RESOLVING)
	elif minigame == "arrows":
		_show_message("물고기가 줄을 풀고 달아났다! 화살표를 더 빨리 눌러 보자.")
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
		lines.append("처음 보는 물고기! 마을 도감관에 가져가 등록하자.")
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
			return "바닷가가 술렁인다!"


func _close_result() -> void:
	_result_panel.visible = false
	_enter(State.FREE)


func _stop_minigames() -> void:
	_reel.stop()
	_arrows.stop()


func _show_message(text: String) -> void:
	_stop_minigames()
	Sfx.play("fail")
	_msg_left = 1.6
	_enter(State.MESSAGE)
	_flash_hint(text, 1.6)
	cycle_finished.emit(false, "")


# --- NPC ------------------------------------------------------------------

func _talk(n: Npc) -> void:
	_enter(State.BUSY)
	n.face_towards(_local.position)
	_local.set_dir(_dir_towards(_local.position, n.position))
	await npc_action(n)
	n.face(3)
	if state == State.BUSY:
		_enter(State.FREE)


## NPC 역할별 행동. 테스트에서도 부른다 (DialogueBox.auto = true 면 저절로 진행).
func npc_action(n: Npc) -> void:
	match n.role:
		"merchant":
			var c: int = await _dialogue.run(n.display_name, n.lines, ["생선 팔기", "그만두기"])
			if c == 0:
				await _open_panel(0, {"sell": true})
		"curator":
			var pending := GameState.pending_registration()
			if pending.is_empty():
				var lines: Array = n.lines.duplicate()
				lines.append("지금 도감은 %d / %d 종이에요. 새로운 물고기를 기다릴게요." % [
					GameState.discovered_count(), FishDB.fish_list.size()])
				var c: int = await _dialogue.run(n.display_name, lines, ["도감 보기", "그만두기"])
				if c == 0:
					await _open_panel(1)
			else:
				var names := PackedStringArray()
				for id in pending:
					names.append(FishDB.get_fish(id).display_name)
				await _dialogue.run(n.display_name, ["오! 처음 보는 물고기를 가져왔군요.", "%s — 도감에 등록할게요!" % ", ".join(names)])
				var added := GameState.register_pending()
				Sfx.play("rare")
				_add_feed("도감에 %d종 등록! (%d/%d)" % [added.size(), GameState.discovered_count(), FishDB.fish_list.size()],
					Color(0.6, 1.0, 0.7))
				await _open_panel(1)
		"rodshop":
			var c: int = await _dialogue.run(n.display_name, n.lines, ["낚싯대 강화", "그만두기"])
			if c == 0:
				await _open_panel(2, {"upgrade": true})
		_:
			# 등대지기 등: 첫 인사 + 나머지 중 한 줄 (요령 안내)
			var say: Array = [n.lines[0]] if not n.lines.is_empty() else ["…"]
			var extra: Array = n.lines.slice(1)
			if not extra.is_empty():
				say.append(extra[randi() % extra.size()])
			await _dialogue.run(n.display_name, say)


func npc_by_role(role: String) -> Npc:
	for n in _npcs:
		if n.role == role:
			return n
	return null


func _open_panel(tab: int, opts: Dictionary = {}) -> void:
	_collection.open(tab, opts)
	if _dialogue.auto:
		return   # 테스트: 열린 채로 두고 바로 돌아간다
	await _collection.closed


static func _dir_towards(from: Vector2, to: Vector2) -> int:
	var v := to - from
	if absf(v.x) > absf(v.y):
		return 0 if v.x > 0 else 2
	return 3 if v.y > 0 else 1


func _open_collection(tab: int) -> void:
	if state in [State.FREE, State.MESSAGE, State.RESULT, State.CONNECTING]:
		_collection.open(tab)
	else:
		_flash_hint("지금은 가방을 열 수 없어요.")


func _on_collection_closed() -> void:
	_update_hint()


# --- 표시 -----------------------------------------------------------------

func _update_top() -> void:
	if _top_label == null:
		return
	var busy := "  (통신 중…)" if Backend.busy else ""
	var pending := GameState.pending_registration().size()
	_top_label.text = "골드 %d   낚싯대 Lv.%d   도감 %d/%d%s%s" % [
		GameState.balance, GameState.rod_level, GameState.discovered_count(), FishDB.fish_list.size(),
		" (+%d 등록 대기)" % pending if pending > 0 else "", busy]
	var net := "오프라인 목업" if Backend.is_offline() else Backend.base_url
	_room_label.text = "%s · %s · %d명 · %s" % [_world.map_name, _zone, Lobby.players.size(), net]


## 잠깐 보여 줄 안내 (몇 초 동안 평소 안내를 덮는다)
func _flash_hint(text: String, sec: float = 2.5) -> void:
	_hint_label.text = text
	_flash_left = sec


func _update_hint() -> void:
	if _hint_label == null or _ui_open() or _flash_left > 0.0:
		return
	var t := ""
	match state:
		State.CONNECTING:
			t = "항구에 접속하는 중…"
		State.FREE:
			if _target_npc != null:
				t = "Space: %s와 이야기하기" % _target_npc.display_name
			elif _fish_dir >= 0:
				t = "Space를 꾹 눌렀다 떼서 던지기"
			else:
				t = "방향키/WASD 이동 · Shift 달리기 · Tab 가방 · B 도감 · M 지도\n바닷가에서 낚시하고, 마을에서 팔고 도감에 등록하자"
		State.CHARGING:
			t = "힘 모으는 중… 떼면 던진다"
		State.CASTING, State.WAITING:
			t = "입질을 기다리는 중… (!가 뜨면 바로 Space)"
		State.BITE:
			t = "지금이야! Space!"
		State.REELING:
			if minigame == "arrows":
				t = "화살표를 순서대로 누르자! (← ↑ → ↓ / WASD)"
			else:
				t = "Space를 누르고 있으면 초록 구간이 올라간다\n물고기를 구간 안에 두자!"
		State.RESOLVING:
			t = "끌어올리는 중… (서버 확인)"
		State.RESULT:
			t = "Space로 계속"
		State.BUSY:
			t = ""
		_:
			return
	if _hint_label.text != t:
		_hint_label.text = t
