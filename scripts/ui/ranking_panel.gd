class_name RankingPanel
extends PixelWindow
## 랭킹 화면 (HUD 랭킹 버튼 · R).
## 위: 종류 탭 5개(물고기·희귀어·판매 수익·낚싯대·도감) + 범위([이 방] 접속 이후 실시간 / [전체])
## 가운데: 순위 목록 (1~3위 금·은·동 메달, 캐릭터 얼굴, 닉네임, 기록, 내 줄 강조) · 로딩·빈 목록·오류·준비 중 상태
## 아래: 내 기록(이 기기에 저장한 누적 값)과 순위, 페이지 ◀ ▶, 데이터 출처(테스트 데이터면 표시)

const PAGE_SIZE := 7

var kind: String = "catches"
var scope: String = "room"
var page: int = 0
var last_result: Dictionary = {}

var _kind_buttons: Dictionary = {}
var _scope_buttons: Dictionary = {}
var _list: VBoxContainer
var _state_label: Label
var _retry: Button
var _my_label: Label
var _page_label: Label
var _prev: Button
var _next: Button
var _source: Label
var _request_id: int = 0


func _init() -> void:
	setup("랭킹", "trophy", Vector2(500, 282))


func _ready() -> void:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 3)
	body.add_child(tabs)
	var kind_group := ButtonGroup.new()
	for k in Ranking.KINDS:
		var b := Button.new()
		b.text = Ranking.KIND_INFO[k]["title"]
		b.tooltip_text = Ranking.KIND_INFO[k]["long"]
		b.toggle_mode = true
		b.button_group = kind_group
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_stylebox_override("normal", UiTheme.frame(UiTheme.DEEP))
		b.add_theme_color_override("font_color", UiTheme.MUTED)
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.pressed.connect(_set_kind.bind(k))
		tabs.add_child(b)
		_kind_buttons[k] = b
	tabs.add_spacer(false)
	var scope_group := ButtonGroup.new()
	for spec in [["room", "이 방", "이 방에 접속한 뒤 실시간으로 센 순위"], ["global", "전체", "전체 누적 순위"]]:
		var b := Button.new()
		b.text = spec[1]
		b.tooltip_text = spec[2]
		b.toggle_mode = true
		b.button_group = scope_group
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_stylebox_override("normal", UiTheme.frame(UiTheme.DEEP))
		b.add_theme_color_override("font_color", UiTheme.MUTED)
		b.pressed.connect(_set_scope.bind(spec[0]))
		tabs.add_child(b)
		_scope_buttons[spec[0]] = b

	var list_frame := PanelContainer.new()
	list_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_frame.add_theme_stylebox_override("panel", UiTheme.frame(UiTheme.DEEP, 5, 4))
	body.add_child(list_frame)
	var stack := Control.new()
	list_frame.add_child(stack)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	stack.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 2)
	scroll.add_child(_list)
	var state_box := VBoxContainer.new()
	state_box.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_child(state_box)
	state_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_state_label = UiTheme.label("", UiTheme.PAPER)
	_state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_state_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	state_box.add_child(_state_label)
	_retry = Button.new()
	_retry.text = "다시 불러오기"
	_retry.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_retry.pressed.connect(reload)
	state_box.add_child(_retry)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 5)
	body.add_child(foot)
	var me_icon := TextureRect.new()
	me_icon.texture = UiTheme.Icons.get_icon("star")
	me_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	foot.add_child(me_icon)
	_my_label = UiTheme.label("", UiTheme.GOLD)
	_my_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_my_label.clip_text = true
	foot.add_child(_my_label)
	_prev = UiTheme.icon_button("", "left", "이전 페이지")
	_prev.pressed.connect(func(): _go_page(page - 1))
	foot.add_child(_prev)
	_page_label = UiTheme.label("1/1", UiTheme.PAPER)
	_page_label.custom_minimum_size.x = 40
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	foot.add_child(_page_label)
	_next = UiTheme.icon_button("", "right", "다음 페이지")
	_next.pressed.connect(func(): _go_page(page + 1))
	foot.add_child(_next)
	_source = UiTheme.label("", UiTheme.MUTED)
	body.add_child(_source)
	Ranking.room_updated.connect(func():
		if _open and scope == "room":
			reload())


func open_window() -> void:
	super.open_window()
	_sync_buttons()
	reload()


func _set_kind(k: String) -> void:
	kind = k
	page = 0
	if scope == "room" and not Ranking.supports_room(k):
		scope = "global"
	Sfx.play("click")
	_sync_buttons()
	reload()


func _set_scope(s: String) -> void:
	scope = s
	page = 0
	Sfx.play("click")
	_sync_buttons()
	reload()


func _go_page(p: int) -> void:
	var pages := _page_count()
	if p < 0 or p >= pages:
		return
	page = p
	Sfx.play("click")
	reload()


func _sync_buttons() -> void:
	for k in _kind_buttons:
		var b: Button = _kind_buttons[k]
		b.set_pressed_no_signal(k == kind)
		b.add_theme_stylebox_override("normal", UiTheme.frame(UiTheme.GOLD if k == kind else UiTheme.DEEP))
		b.add_theme_color_override("font_color", UiTheme.INK if k == kind else UiTheme.MUTED)
	for s in _scope_buttons:
		var b: Button = _scope_buttons[s]
		b.set_pressed_no_signal(s == scope)
		b.disabled = s == "room" and not Ranking.supports_room(kind)
		b.tooltip_text = "이 방 순위는 낚시 기록만 셀 수 있어요" if b.disabled else b.tooltip_text
		b.add_theme_stylebox_override("normal", UiTheme.frame(UiTheme.FOAM if s == scope else UiTheme.DEEP))
		b.add_theme_color_override("font_color", UiTheme.INK if s == scope else UiTheme.MUTED)


func _page_count() -> int:
	return maxi(1, ceili(float(int(last_result.get("total", 0))) / PAGE_SIZE))


## 지금 종류·범위·페이지로 다시 불러온다
func reload() -> void:
	_request_id += 1
	var my_request := _request_id
	_show_state("불러오는 중…", false)
	_my_label.text = "내 기록  %s" % Ranking.format_value(kind, GameState.record_value(kind))
	var r: Dictionary = await Ranking.fetch(kind, scope, page, PAGE_SIZE)
	if my_request != _request_id or not is_inside_tree():
		return   # 그 사이 탭을 바꿨다
	last_result = r
	_render(r)


func _show_state(text: String, retry: bool) -> void:
	for c in _list.get_children():
		c.queue_free()
	_state_label.text = text
	_state_label.get_parent().visible = text != ""
	_retry.visible = retry


func _render(r: Dictionary) -> void:
	var status := str(r.get("status", "error"))
	var me: Dictionary = r.get("me", {})
	var my_rank := int(me.get("rank", -1))
	_my_label.text = "내 기록  %s   %s" % [Ranking.format_value(kind, GameState.record_value(kind)),
		("순위 %d위" % my_rank) if my_rank > 0 else "순위 -"]
	var src := str(r.get("source", ""))
	_source.text = ("※ " + src) if src != "" else ""
	_source.add_theme_color_override("font_color", UiTheme.CORAL if r.get("test_data", false) else UiTheme.MUTED)
	_page_label.text = "%d/%d" % [page + 1, _page_count()]
	_prev.disabled = page <= 0
	_next.disabled = page >= _page_count() - 1
	match status:
		"not_available":
			_show_state("준비 중\n%s\n서버 랭킹 API 가 연결되면 여기에 전체 순위가 표시됩니다." % Ranking.KIND_INFO[kind]["long"], false)
			_page_label.text = "-"
			return
		"error":
			_show_state("랭킹을 불러오지 못했습니다.\n%s" % str(r.get("error_text", "")), true)
			return
	var entries: Array = r.get("entries", [])
	if entries.is_empty():
		_show_state("아직 기록이 없어요.\n%s" % ("이 방에서 누군가 물고기를 낚으면 순위가 생겨요." if scope == "room" else "첫 기록의 주인공이 되어 보세요!"), false)
		return
	_show_state("", false)
	for e in entries:
		_list.add_child(_entry_row(e))


func _entry_row(e: Dictionary) -> Control:
	var is_me: bool = e.get("is_me", false)
	var rank := int(e.get("rank", 0))
	var line := PanelContainer.new()
	var bg := UiTheme.GOLD.darkened(0.55) if is_me else (Color("23454f") if rank % 2 == 0 else Color("1f3d47"))
	line.add_theme_stylebox_override("panel", UiTheme.frame(bg, 5, 1))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	line.add_child(h)
	var rank_box := CenterContainer.new()
	rank_box.custom_minimum_size = Vector2(26, 20)
	h.add_child(rank_box)
	if rank >= 1 and rank <= 3:
		var medal := TextureRect.new()
		medal.texture = UiTheme.Icons.medal(rank)
		medal.tooltip_text = ["금메달", "은메달", "동메달"][rank - 1]
		rank_box.add_child(medal)
	else:
		rank_box.add_child(UiTheme.label(str(rank), UiTheme.PAPER))
	var face := AvatarPreview.new()
	face.portrait = true
	face.animate = false
	face.look = int(e.get("look", 0))
	face.custom_minimum_size = Vector2(18, 18)
	h.add_child(face)
	var n := UiTheme.label(str(e.get("name", "?")) + ("  (나)" if is_me else ""), UiTheme.GOLD if is_me else UiTheme.PAPER)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	n.clip_text = true
	h.add_child(n)
	var v := UiTheme.label(Ranking.format_value(kind, int(e.get("value", 0))), UiTheme.GOLD if rank <= 3 else UiTheme.FOAM)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.custom_minimum_size.x = 110
	h.add_child(v)
	return line


func _handle_key(event: InputEventKey) -> bool:
	match event.keycode:
		KEY_R:
			close_window()
			return true
		KEY_LEFT:
			_go_page(page - 1)
			return true
		KEY_RIGHT:
			_go_page(page + 1)
			return true
		KEY_TAB:
			var i := Ranking.KINDS.find(kind)
			_set_kind(Ranking.KINDS[(i + 1) % Ranking.KINDS.size()])
			return true
	return false
