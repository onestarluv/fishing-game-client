extends Node2D
## 메인 장면: 걸어 다니는 항구 맵 (온라인).
## 마을(도감관·어시장·낚시점) — 모래 해변·선착장 — 등대 언덕이 한 맵에 있고, 같은 방 플레이어가 함께 돌아다닌다.
##
## 흐름: 바닷가에서 낚시 → 가방에 담김 → 마을로 돌아와
##        어시장 상인에게 팔기 · 도감 관리인에게 새 물고기 등록 · 낚시점에서 낚싯대 강화
## 낚시 한 번: 물가에서 Space 꾹 → 떼서 던지기 → 입질(!)에 Space → 미니게임(릴 감기 또는 방향키) → 서버 확정 → 획득
## 각 단계는 Lobby.set_local_state() 로, 위치는 Lobby.send_move() 로 같은 방 사람들에게 보인다.
##
## 조작: 방향키/WASD 이동 · Shift 달리기 · Space/E/Enter 말 걸기·던지기 · Tab/I 가방 · B 도감 · P 시세 · R 랭킹
##       M 지도 · Esc 설정 · F11 전체화면(App)
## 로그인·계정은 App(scenes/app.tscn)이 맡는다. 이 장면만 따로 실행하면(F6·테스트) 오프라인 개발 계정으로 들어온다.

signal cycle_finished(success: bool, fish_id: String)
signal logout_requested

enum State { CONNECTING, FREE, CHARGING, CASTING, WAITING, BITE, REELING, RESOLVING, RESULT, MESSAGE, BUSY }

const SettingsPanel := preload("res://scripts/ui/settings_panel.gd")
const ROD_ICON := "res://assets/thirdparty/limezu/fishing/rod_icon.png"
const WALK_SPEED := 78.0
const RUN_SPEED := 125.0
const TALK_DISTANCE := 26.0
const MOVE_SEND_SEC := 0.1
const FEED_MAX := 2
const MINIMAP_SCALE := 1.2
const PENDING_RETRY_SEC := 8.0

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
var _walk_hint_left := 5.0
var _pending_t: float = 0.0
var _declutter_t: float = 0.0
var _local_resume_pos: Vector2 = Vector2.INF
var _local_resume_dir: int = 3

var _gold: Label
var _rod: Label
var _dex: Label
var _settings: SettingsPanel
var _room_label: Label
var _hint_label: Label
var _hint_panel: PanelContainer
var _feed: VBoxContainer
var _feed_background := UiTheme.frame(Color("193742eb"), 6, 3)
var _fishing_shade: ColorRect
var _minimap: TextureRect
var _reel: ReelMinigame
var _arrows: ArrowMinigame
var _result_panel: PanelContainer
var _result_title: Label
var _result_icon: FishIconView
var _result_text: Label
var _collection: CollectionPanel
var _dialogue: DialogueBox
var _character: CharacterPanel
var _market: MarketPanel
var _ranking: RankingPanel
var _banner: RareBanner
var _net_dot: Label
var _hud_root: Control


func _ready() -> void:
	# 물마루의 12px 격자에 12·16·20px 글자가 모두 정렬되도록 3배로 그린다.
	get_window().oversampling_override = 3.0
	randomize()
	if not Account.is_active():
		# 장면만 따로 실행: 오프라인 개발 계정
		if not Auth.is_signed_in():
			Auth.dev_sign_in()
		Account.begin(Auth.sub, Auth.email, Backend.is_offline(), Auth.nickname_hint)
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
	Backend.request_finished.connect(func(r: BackendResult):
		# 보내는 동안에도 요청은 기록해 두지만(앱이 꺼져도 회수), 안내는 결과가 정말 불확실할 때만
		if r.is_uncertain() and Backend.pending_count() > 0:
			_flash_hint("결과를 확인하지 못한 요청 %d건 — 같은 요청으로 서버에 다시 확인합니다." % Backend.pending_count(), 3.0)
		_update_top())
	Backend.pending_resolved.connect(_on_pending_resolved)
	Backend.pending_changed.connect(func(_n: int): _update_top())
	Lobby.player_joined.connect(_on_player_joined)
	Lobby.player_updated.connect(_on_player_updated)
	Lobby.rare_catch_announced.connect(_on_rare_catch)
	Lobby.status_changed.connect(func(_s: String, _t: String): _update_net())
	Lobby.local_name_changed.connect(func(nickname: String):
		if _local != null:
			_local.display_name = nickname)
	Lobby.player_left.connect(_on_player_left)
	Lobby.player_moved.connect(_on_player_moved)
	Lobby.player_state_changed.connect(_on_player_state)
	Lobby.catch_announced.connect(_on_catch_announced)
	Lobby.connection_changed.connect(_on_connection_changed)
	Lobby.server_error.connect(_on_server_error)

	_update_top()
	_update_net()
	_enter(State.CONNECTING)
	if not Account.has_profile():
		# 첫 접속: 닉네임과 캐릭터를 고른 뒤 입장
		_hud_root.hide()
		_character.open_create()
		await _character.finished
		_hud_root.show()
	Lobby.join(_world)
	Sfx.play_bgm()
	if Backend.pending_count() > 0:
		Backend.resolve_pending()


func _exit_tree() -> void:
	Lobby.leave()


# --- HUD ------------------------------------------------------------------

func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.theme = UiTheme.make()
	hud.add_child(layer)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_root = root
	# 화면 가운데 기준점: 창 크기가 바뀌어도(브라우저) 미니게임·결과 창이 가운데에 남는다
	var middle := Control.new()
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.set_anchors_preset(Control.PRESET_CENTER)

	_fishing_shade = ColorRect.new()
	_fishing_shade.color = Color("10283a33")
	_fishing_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_fishing_shade)
	_fishing_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var stats := PanelContainer.new()
	stats.position = Vector2(8, 7)
	stats.add_theme_stylebox_override("panel", UiTheme.frame(UiTheme.DEEP, 8, 4))
	root.add_child(stats)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	stats.add_child(row)
	_net_dot = Label.new()
	_net_dot.text = "●"
	_net_dot.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(_net_dot)
	_room_label = Label.new()
	_room_label.mouse_filter = Control.MOUSE_FILTER_STOP
	_room_label.tooltip_text = "%s · %s" % [_world.map_name, "오프라인" if Backend.is_offline() else "온라인"]
	_room_label.add_theme_color_override("font_color", UiTheme.FOAM)
	row.add_child(_room_label)
	row.add_child(VSeparator.new())
	_gold = _stat(row, UiTheme.Icons.get_icon("coin"), UiTheme.GOLD)
	_rod = _stat(row, load(ROD_ICON) if ResourceLoader.exists(ROD_ICON) else null)
	_dex = _stat(row, UiTheme.Icons.get_icon("book"))
	_dex.mouse_filter = Control.MOUSE_FILTER_STOP
	_dex.tooltip_text = "도감 등록 수 / 전체 종류   +등록 대기"

	var buttons := HBoxContainer.new()
	root.add_child(buttons)
	buttons.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	buttons.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	buttons.offset_left = -8
	buttons.offset_right = -8
	buttons.offset_top = 7
	buttons.add_theme_constant_override("separation", 3)
	for spec in [
		["가방", "bag", "Tab / I", _open_collection.bind(0)],
		["도감", "book", "B", _open_collection.bind(1)],
		["시세", "chart", "P", _open_market],
		["랭킹", "trophy", "R", _open_ranking],
		["지도", "map", "M", _toggle_minimap],
		["설정", "gear", "Esc", _open_settings],
	]:
		# 화면을 덜 가리도록 아이콘만 두고 이름·단축키는 툴팁으로 보여 준다
		var b := Button.new()
		b.name = "Hud_" + spec[1]
		b.icon = UiTheme.Icons.get_icon(spec[1])
		b.tooltip_text = "%s  [%s]" % [spec[0], spec[2]]
		b.accessibility_name = spec[0]
		b.custom_minimum_size = Vector2(26, 22)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(spec[3])
		buttons.add_child(b)

	_minimap = TextureRect.new()
	_minimap.texture = ImageTexture.create_from_image(_world.make_minimap_image())
	_minimap.stretch_mode = TextureRect.STRETCH_SCALE
	_minimap.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var mini_size := Vector2(_world.width, _world.height) * MINIMAP_SCALE
	_minimap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_minimap.offset_left = -11 - mini_size.x
	_minimap.offset_right = -11
	_minimap.offset_top = 40
	_minimap.offset_bottom = 40 + mini_size.y
	_minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_minimap.draw.connect(_draw_minimap_dots)
	root.add_child(_minimap)

	# 같은 방 소식 (획득·입장·퇴장)
	_feed = VBoxContainer.new()
	_feed.position = Vector2(8, 38)
	_feed.size = Vector2(320, 48)
	_feed.add_theme_constant_override("separation", 3)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_feed)

	var bottom := CenterContainer.new()
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -44
	bottom.offset_bottom = -8
	_hint_panel = PanelContainer.new()
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.add_theme_stylebox_override("panel", UiTheme.frame(UiTheme.DEEP, 12, 5))
	bottom.add_child(_hint_panel)
	_hint_label = Label.new()
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_panel.add_child(_hint_label)

	root.add_child(middle)
	_reel = ReelMinigame.new()
	_reel.position = Vector2(80, -106)
	_reel.finished.connect(_on_minigame_finished)
	middle.add_child(_reel)

	_arrows = ArrowMinigame.new()
	_arrows.position = Vector2(-160, -130)
	_arrows.finished.connect(_on_minigame_finished)
	middle.add_child(_arrows)

	_build_result_panel(middle)

	_banner = RareBanner.new()
	root.add_child(_banner)

	_collection = CollectionPanel.new()
	root.add_child(_collection)

	_dialogue = DialogueBox.new()
	root.add_child(_dialogue)

	_market = MarketPanel.new()
	root.add_child(_market)
	_ranking = RankingPanel.new()
	root.add_child(_ranking)

	_settings = SettingsPanel.new()
	_settings.character_requested.connect(func(): _character.open_edit())
	_settings.logout_requested.connect(func(): logout_requested.emit())
	layer.add_child(_settings)
	_character = CharacterPanel.new()
	layer.add_child(_character)
	for window in [_collection, _dialogue, _settings, _market, _ranking, _character]:
		window.visibility_changed.connect(_update_hint)


func _stat(row: HBoxContainer, icon: Texture2D, color := UiTheme.PAPER) -> Label:
	var symbol := TextureRect.new()
	symbol.texture = icon
	symbol.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	row.add_child(symbol)
	var label := Label.new()
	label.add_theme_color_override("font_color", color)
	row.add_child(label)
	return label


func _build_result_panel(root: Control) -> void:   # root = 화면 가운데 기준점
	_result_panel = PanelContainer.new()
	_result_panel.position = Vector2(-142, -54)
	_result_panel.size = Vector2(284, 108)
	_result_panel.visible = false
	root.add_child(_result_panel)
	_result_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	_result_panel.add_child(row)
	_result_icon = FishIconView.new()
	_result_icon.custom_minimum_size = Vector2(64, 64)
	row.add_child(_result_icon)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.alignment = BoxContainer.ALIGNMENT_CENTER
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
	var edge := Rect2(Vector2.ZERO, _minimap.size)
	_minimap.draw_rect(edge.grow(2), UiTheme.INK, false, 2.0)
	_minimap.draw_rect(edge.grow(0.5), UiTheme.PAPER, false, 1.0)


func _toggle_minimap() -> void:
	_minimap.visible = not _minimap.visible
	Sfx.play("click")


# --- Lobby 이벤트 ----------------------------------------------------------

func _on_player_joined(info: Dictionary) -> void:
	if _avatars.has(info["id"]):
		_on_player_updated(info)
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
		var resume := _local_resume_pos
		_local = a
		_local.cast_finished.connect(_on_local_cast_finished)
		if resume != Vector2.INF and _world.is_walkable_px(resume):
			# 재접속: 서버는 시작 위치로 돌려놓지만 원래 자리로 돌아가 위치를 다시 알린다
			_local.position = resume
			_local.dir = _local_resume_dir
		_sent_pos = Vector2.INF
		_send_t = 0.0
		_camera.position = a.position
		_camera.reset_smoothing()
		_enter(State.FREE)
	elif state != State.CONNECTING:
		_add_feed("%s 입장" % info["name"], Color(0.75, 0.85, 1.0))
	_update_top()


## 이름·외형이 바뀜 (재입장 join · 다른 사람이 캐릭터를 바꿈)
func _on_player_updated(info: Dictionary) -> void:
	var a: PlayerAvatar = _avatars.get(info["id"])
	if a == null:
		return
	a.display_name = info["name"]
	if a.look != int(info["look"]):
		a.set_look(int(info["look"]))
	if a == _local:
		# 서버가 재입장 때 위치를 시작점으로 돌려놓으므로 지금 위치를 다시 보낸다
		_sent_pos = Vector2.INF
		_send_t = 0.0
	else:
		a.push_net_position(info["pos"], false)


func _on_player_left(id: String) -> void:
	var a: PlayerAvatar = _avatars.get(id)
	if a == null:
		return
	_avatars.erase(id)
	if a == _local:
		_local_resume_pos = a.position
		_local_resume_dir = a.dir
		_local = null
	else:
		_add_feed("%s 퇴장" % a.display_name, Color(0.7, 0.7, 0.7))
	a.queue_free()
	_update_top()


func _on_player_moved(id: String, pos: Vector2, dir: int, moving: bool) -> void:
	var a: PlayerAvatar = _avatars.get(id)
	if a == null or a == _local:
		return
	a.push_net_position(pos, moving)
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
	# 희귀어(rare_catch) 효과음은 배너가 낸다 — 같은 일로 두 번 울리지 않게
	if a != _local and not GameState.is_rare(fish_id) and float(FishDB.rarities.get(f.rarity, {}).get("order", 0)) >= 3.0:
		Sfx.play("catch")


## 희귀어 전체 알림 (서버 rare_catch: 모든 접속자에게)
func _on_rare_catch(player_name: String, fish_id: String) -> void:
	_banner.push("나" if player_name == Account.nickname() else player_name, fish_id)


## 이전에 결과를 몰랐던 요청을 같은 키로 회수함 (보상은 GameState 가 이미 반영)
func _on_pending_resolved(res: BackendResult) -> void:
	if not res.ok:
		return
	match res.operation:
		"fish":
			var f := FishDB.get_fish(res.get_str("fishId"))
			if f != null:
				_add_feed("이전 낚시 결과 확인: %s 획득" % f.display_name, Color(0.6, 1.0, 0.7))
		"sell":
			_add_feed("이전 판매 결과 확인: +%sG" % res.get_str("totalAmount"), UiTheme.GOLD)
		"upgrade":
			_add_feed("이전 강화 결과 확인: 낚싯대 Lv.%s" % res.get_str("nextState"), UiTheme.GOLD)


func _on_connection_changed(ok: bool, text: String) -> void:
	if not ok:
		# 낚시 결과를 기다리는 중이면 HTTP 응답은 그대로 받는다(보상은 서버가 확정). 그 밖에는 접속 대기로.
		if state != State.RESOLVING:
			_stop_minigames()
			_result_panel.visible = false
			_enter(State.CONNECTING)
		_flash_hint(text, 3.0)
	_update_top()
	_update_net()


func _update_net() -> void:
	if _net_dot == null:
		return
	var color := UiTheme.MUTED
	match Lobby.status:
		"connected":
			color = UiTheme.OK
		"connecting", "reconnecting":
			color = UiTheme.GOLD
		"auth_failed", "closed":
			color = UiTheme.CORAL
	if Lobby.is_mock() and Lobby.status == "connected":
		color = UiTheme.FOAM
	_net_dot.add_theme_color_override("font_color", color)
	var labels := {"connected": "접속됨", "connecting": "접속 중", "reconnecting": "재접속 중",
		"auth_failed": "로그인 만료", "offline": "연결 안 됨", "closed": "연결 끊김"}
	var t: String = labels.get(Lobby.status, Lobby.status)
	if Lobby.is_mock():
		t += " (오프라인 테스트 · 봇)"
	if Lobby.status_text != "":
		t += "\n" + Lobby.status_text
	_net_dot.tooltip_text = t


func _on_server_error(code: String) -> void:
	var text := {"invalid_move": "위치 전송이 거부되었습니다.", "invalid_state": "상태 전송이 거부되었습니다.",
		"invalid_room": "방에 들어갈 수 없습니다.", "not_joined": "방에 다시 들어가는 중…",
		"temporarily_unavailable": "실시간 서버가 잠시 바쁩니다."}
	_flash_hint(str(text.get(code, "실시간 서버 오류: %s" % code)))


func _add_feed(text: String, color: Color) -> void:
	var line := PanelContainer.new()
	line.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_stylebox_override("panel", _feed_background)
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color.lightened(0.25))
	line.add_child(label)
	_feed.add_child(line)
	while _feed.get_child_count() > FEED_MAX:
		var old := _feed.get_child(0)
		_feed.remove_child(old)
		old.queue_free()
	var tw := line.create_tween()
	tw.tween_interval(3.0)
	tw.tween_property(line, "modulate:a", 0.0, 0.7)
	tw.tween_callback(line.queue_free)


## 이름표 겹침 줄이기: NPC 이름표는 고정, 내 이름표를 먼저 두고, 나머지는 화면 앞(아래)쪽부터
## 겹치면 한 줄씩(최대 2줄) 올린다. 멀리 있는 사람끼리는 비교하지 않는다.
func _declutter_names() -> void:
	if _local == null:
		return
	var view := Rect2(_camera.get_screen_center_position() - get_viewport_rect().size * 0.5, get_viewport_rect().size).grow(32)
	var placed: Array[Rect2] = []
	for n in _npcs:
		if view.has_point(n.position):
			placed.append(n.name_rect())
	var others: Array = []
	for id in _avatars:
		var a: PlayerAvatar = _avatars[id]
		if a != _local and view.has_point(a.position):
			others.append(a)
	others.sort_custom(func(x: PlayerAvatar, y: PlayerAvatar) -> bool: return x.position.y > y.position.y)
	_local.set_label_lift(0)
	placed.append(_local.name_rect())
	for a in others:
		var lift := 0
		var r: Rect2 = a.name_rect(0)
		while lift < 2 and placed.any(func(p: Rect2) -> bool: return p.intersects(r)):
			lift += 1
			r = a.name_rect(lift)
		a.set_label_lift(lift)
		placed.append(r)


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
	_declutter_t -= delta
	if _declutter_t <= 0.0:
		_declutter_t = 0.2
		_declutter_names()
	# 결과를 모르는 요청이 남아 있으면 가끔 같은 키로 다시 확인한다
	if Backend.pending_count() > 0 and not Backend.busy:
		_pending_t += delta
		if _pending_t >= PENDING_RETRY_SEC:
			_pending_t = 0.0
			Backend.resolve_pending()


func _update_free(delta: float) -> void:
	if _local == null:
		return
	if not _ui_open() and _walk_hint_left > 0.0:
		_walk_hint_left -= delta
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
	var name_below := false
	for n in _npcs:
		var offset := _local.position - n.position
		var d := offset.length()
		# 상인 옆에서 이름표나 얼굴이 겹치면 내 이름을 발밑에 표시한다.
		if offset.y >= -16 and offset.y <= 34 and absf(offset.x) < (_local.display_name.length() + n.display_name.length()) * 6 + 4:
			name_below = true
		if d < best_d:
			best = n
			best_d = d
	_local.set_name_below(name_below)
	if best != _target_npc:
		if _target_npc != null:
			_target_npc.highlighted = false
		_target_npc = best
		if best != null:
			best.highlighted = true
	_fish_dir = -1 if best != null else _world.fishing_dir_at(_local.position, _local.dir)
	_update_hint()
	if autoplay and not _ui_open() and _fish_dir >= 0:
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
	return _collection.is_open() or _dialogue.visible or _settings.is_open() or _market.is_open() \
		or _ranking.is_open() or _character.is_open()


func _unhandled_input(event: InputEvent) -> void:
	if _ui_open():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				_open_settings()
				get_viewport().set_input_as_handled()
				return
			KEY_P:
				_open_market()
				get_viewport().set_input_as_handled()
				return
			KEY_R:
				_open_ranking()
				get_viewport().set_input_as_handled()
				return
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
	_fishing_shade.visible = s == State.REELING
	_feed.visible = s != State.REELING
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
		if res.ok:
			GameState.apply_fish(res)   # 화면은 바뀌었어도 서버가 확정한 보상은 반영한다
		return
	if not res.ok:
		if res.is_uncertain():
			_show_message("결과를 확인하지 못했어요. 같은 요청으로 다시 확인해 반영할게요. (%s)" % res.error_text())
		elif res.error_code == "pending_unresolved" or res.request_id == "":
			_show_message(res.error_text())
		else:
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
	_result_title.add_theme_color_override("font_color", FishDB.rarity_color(f.rarity).lightened(0.15))
	var lines := PackedStringArray()
	lines.append("%s   × %d   %s %dG" % [FishDB.rarity_name(f.rarity), caught["quantity"],
		"시세" if Market.has_live_price(f.id) else "기준가", Market.price_of(f.id)])
	if caught["first_time"]:
		lines.append("첫 발견! 도감관에서 등록하세요.")
	else:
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
			var c: int = await _dialogue.run(n.display_name, n.lines, ["생선 팔기", "오늘의 시세", "그만두기"])
			if c == 0:
				await _open_panel(0, {"sell": true})
			elif c == 1:
				_market.open_window()
				if not _dialogue.auto:
					await _market.closed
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
	if _ui_open():
		return
	if state in [State.FREE, State.MESSAGE, State.RESULT, State.CONNECTING]:
		_collection.open(tab)
	else:
		_flash_hint("지금은 가방을 열 수 없어요.")


func _open_settings() -> void:
	if _ui_open():
		return
	if state in [State.FREE, State.MESSAGE, State.RESULT, State.CONNECTING]:
		_settings.open()
	else:
		_flash_hint("낚시를 마친 뒤 설정을 열 수 있어요.", 1.2)


func _open_market() -> void:
	if _ui_open():
		return
	if state in [State.FREE, State.MESSAGE, State.RESULT, State.CONNECTING]:
		_market.open_window()
	else:
		_flash_hint("낚시를 마친 뒤 시세표를 열 수 있어요.", 1.2)


func _open_ranking() -> void:
	if _ui_open():
		return
	if state in [State.FREE, State.MESSAGE, State.RESULT, State.CONNECTING]:
		_ranking.open_window()
	else:
		_flash_hint("낚시를 마친 뒤 랭킹을 열 수 있어요.", 1.2)


# --- 표시 -----------------------------------------------------------------

func _update_top() -> void:
	if _gold == null:
		return
	_gold.text = "%dG%s" % [GameState.balance, "*" if GameState.balance_estimated else ""]
	_gold.mouse_filter = Control.MOUSE_FILTER_STOP
	_gold.tooltip_text = "보유 골드" + ("\n* 서버 잔액 조회 API 가 없어 이 기기에서 계산한 값" if GameState.balance_estimated else "")
	_rod.text = "Lv.%d" % GameState.rod_level
	var pending := GameState.pending_registration().size()
	_dex.text = "%d/%d" % [GameState.discovered_count(), FishDB.fish_list.size()]
	if pending > 0:
		_dex.text += " +%d" % pending
	_room_label.text = "%s  %d명" % [_zone if _zone != "" else _world.map_name, Lobby.players.size()]
	if Backend.busy:
		_room_label.text += " …"
	if Backend.pending_count() > 0 and not Backend.busy:
		_room_label.text += " !%d" % Backend.pending_count()


## 잠깐 보여 줄 안내 (몇 초 동안 평소 안내를 덮는다)
func _flash_hint(text: String, sec: float = 2.5) -> void:
	_hint_label.custom_minimum_size.x = 580
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.max_lines_visible = 2
	_hint_label.text = text
	_hint_panel.visible = not _ui_open()
	_flash_left = sec


func _update_hint() -> void:
	if _hint_label == null:
		return
	if _ui_open():
		_hint_panel.hide()
		return
	if _flash_left > 0.0:
		_hint_panel.show()
		return
	var t := ""
	match state:
		State.CONNECTING:
			t = "항구에 접속하는 중…" if Lobby.status in ["connecting", "closed", "offline"] or Lobby.status_text == "" else Lobby.status_text
		State.FREE:
			if _target_npc != null:
				t = "Space   %s 대화" % UiTheme.josa(_target_npc.display_name, "과", "와")
			elif _fish_dir >= 0:
				t = "Space를 꾹 눌렀다 떼서 던지기"
			elif _walk_hint_left > 0.0:
				t = "방향키 / WASD  이동    Shift  달리기    P  시세    R  랭킹    Esc  설정"
		State.CHARGING:
			t = "힘 모으는 중… 떼면 던진다"
		State.CASTING, State.WAITING:
			t = "입질이 오면 Space를 누르세요"
		State.BITE:
			t = "지금이야! Space!"
		State.REELING:
			if minigame == "arrows":
				t = "노란 칸부터 순서대로 입력하세요   방향키 / WASD"
			else:
				t = "Space를 눌렀다 떼며 물고기를 초록 칸에 유지하세요"
		State.RESOLVING:
			t = "끌어올리는 중…"
		State.RESULT:
			t = "Space로 계속"
		State.BUSY:
			t = ""
		_:
			return
	_hint_panel.visible = not t.is_empty()
	if _hint_label.text != t:
		_hint_label.custom_minimum_size.x = 0
		_hint_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		_hint_label.text = t
