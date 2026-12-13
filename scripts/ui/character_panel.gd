class_name CharacterPanel
extends PixelWindow
## 캐릭터 만들기(첫 접속) · 캐릭터 변경(설정).
## 외형 8종 중 하나를 ◀ ▶ (또는 ←/→, 아래 작은 그림)로 고르고, 닉네임(2~16자)을 정한다.
## 저장: Account.set_profile → 계정별 profile.cfg. 온라인이면 Cognito preferred_username 도 바꾼다.
## 실시간 방에는 Lobby 가 join 을 다시 보내 다른 플레이어에게도 바로 보이게 한다.

signal finished(saved: bool)

var create_mode: bool = false
var _look: int = 0
var _preview: AvatarPreview
var _look_name: Label
var _thumbs: Array[Button] = []
var _name_edit: LineEdit
var _counter: Label
var _note: Label
var _submit_button: Button
var _cancel_button: Button
var _saving: bool = false
var _spin_t: float = 0.0


func _init() -> void:
	setup("캐릭터 만들기", "user", Vector2(400, 0))


func _ready() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	body.add_child(row)

	# 왼쪽: 큰 미리보기와 좌우 선택
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 4)
	row.add_child(left)
	var stage := HBoxContainer.new()
	stage.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_child(stage)
	var prev := UiTheme.icon_button("", "left", "이전 캐릭터 [←]")
	prev.pressed.connect(func(): _select(_look - 1))
	prev.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stage.add_child(prev)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UiTheme.frame(UiTheme.DEEP, 4, 3))
	stage.add_child(frame)
	_preview = AvatarPreview.new()
	_preview.custom_minimum_size = Vector2(64, 104)
	frame.add_child(_preview)
	var next := UiTheme.icon_button("", "right", "다음 캐릭터 [→]")
	next.pressed.connect(func(): _select(_look + 1))
	next.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stage.add_child(next)
	_look_name = UiTheme.label("", UiTheme.PAPER)
	_look_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(_look_name)

	# 오른쪽: 외형 목록, 닉네임
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	row.add_child(right)
	right.add_child(UiTheme.label("외형", UiTheme.MUTED))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 3)
	grid.add_theme_constant_override("v_separation", 3)
	right.add_child(grid)
	var group := ButtonGroup.new()
	for i in PlayerAvatar.LOOK_COUNT:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(38, 36)
		b.tooltip_text = PlayerAvatar.look_name(i)
		b.add_theme_stylebox_override("normal", UiTheme.frame(UiTheme.DEEP, 2, 2))
		b.add_theme_stylebox_override("hover", UiTheme.frame(Color("2f5a66"), 2, 2))
		b.add_theme_stylebox_override("pressed", UiTheme.frame(UiTheme.GOLD, 2, 2))
		var face := AvatarPreview.new()
		face.portrait = true
		face.animate = false
		face.look = i
		b.add_child(face)
		face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		face.offset_left = 3
		face.offset_top = 3
		face.offset_right = -3
		face.offset_bottom = -4
		b.pressed.connect(_select.bind(i))
		grid.add_child(b)
		_thumbs.append(b)

	right.add_child(UiTheme.label("닉네임", UiTheme.MUTED))
	var name_row := HBoxContainer.new()
	right.add_child(name_row)
	_name_edit = LineEdit.new()
	_name_edit.accessibility_name = "닉네임"
	_name_edit.placeholder_text = "%d~%d자" % [Nickname.MIN_LEN, Nickname.MAX_LEN]
	_name_edit.max_length = Nickname.MAX_LEN + 4     # 넘친 글자 수를 보여 주고 막는다
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_changed.connect(func(_t: String): _validate())
	_name_edit.text_submitted.connect(func(_t: String): _submit())
	name_row.add_child(_name_edit)
	_counter = UiTheme.label("0/16", UiTheme.MUTED)
	_counter.custom_minimum_size.x = 38
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	name_row.add_child(_counter)
	_note = UiTheme.label("", UiTheme.MUTED)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size = Vector2(220, 28)
	right.add_child(_note)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 6)
	body.add_child(buttons)
	_cancel_button = Button.new()
	_cancel_button.text = "취소"
	_cancel_button.pressed.connect(close_window)
	buttons.add_child(_cancel_button)
	_submit_button = Button.new()
	_submit_button.pressed.connect(_submit)
	UiTheme.tint_button(_submit_button, UiTheme.GOLD)
	buttons.add_child(_submit_button)
	closed.connect(func():
		if not _saving:
			finished.emit(false))


## 첫 접속: 닫을 수 없고, 저장하면 finished(true)
func open_create() -> void:
	create_mode = true
	closable = false
	title_label.text = "캐릭터 만들기"
	_submit_button.text = "입장하기"
	_cancel_button.visible = false
	_name_edit.text = Account.nickname() if Account.nickname() != "" else Auth.nickname_hint
	_select(Account.look() if Account.has_profile() else randi() % PlayerAvatar.LOOK_COUNT, false)
	open_window()
	_after_open()


## 설정에서: 지금 프로필을 고친다
func open_edit() -> void:
	create_mode = false
	closable = true
	title_label.text = "캐릭터 변경"
	_submit_button.text = "저장"
	_cancel_button.visible = true
	_name_edit.text = Account.nickname()
	_select(Account.look(), false)
	open_window()
	_after_open()


func _after_open() -> void:
	_saving = false
	_validate()
	_name_edit.grab_focus()
	_name_edit.caret_column = _name_edit.text.length()


func _select(i: int, sound := true) -> void:
	_look = posmod(i, PlayerAvatar.LOOK_COUNT)
	_preview.look = _look
	_look_name.text = "%s  %d/%d" % [PlayerAvatar.look_name(_look), _look + 1, PlayerAvatar.LOOK_COUNT]
	_thumbs[_look].set_pressed_no_signal(true)
	if sound:
		Sfx.play("click")


func _validate() -> bool:
	var n := Nickname.clean(_name_edit.text).length()
	_counter.text = "%d/%d" % [n, Nickname.MAX_LEN]
	_counter.add_theme_color_override("font_color", UiTheme.CORAL if n > Nickname.MAX_LEN else UiTheme.MUTED)
	var err := Nickname.error(_name_edit.text)
	if _name_edit.text.strip_edges().is_empty():
		_note.text = "한글·영문·숫자로 %d~%d자. 다른 플레이어에게 보이는 이름이에요." % [Nickname.MIN_LEN, Nickname.MAX_LEN]
		_note.add_theme_color_override("font_color", UiTheme.MUTED)
	elif err != "":
		_note.text = err
		_note.add_theme_color_override("font_color", UiTheme.CORAL)
	else:
		_note.text = "좋은 이름이에요!" if create_mode else "저장하면 같은 방 사람들에게 바로 보여요."
		_note.add_theme_color_override("font_color", UiTheme.OK)
	_submit_button.disabled = err != "" or _saving
	return err == ""


func _submit() -> void:
	if _saving or not _validate():
		Sfx.play("wrong")
		return
	var nickname := Nickname.clean(_name_edit.text)
	var name_changed := nickname != Account.nickname()
	_saving = true
	_submit_button.disabled = true
	var err := Account.set_profile(nickname, _look)
	if err != "" and err != "save_failed":
		_saving = false
		_note.text = err
		_validate()
		return
	if name_changed and not Backend.is_offline() and Auth.is_signed_in():
		_note.text = "닉네임을 서버에 저장하는 중…"
		var r: Dictionary = await Auth.update_nickname(nickname)
		if not r["ok"]:
			push_warning("닉네임을 Cognito 에 저장하지 못했습니다: %s" % r["code"])
	Sfx.play("coin")
	closable = true
	close_window()          # _saving 이 true 인 동안 닫아 finished(false) 가 나가지 않게 한다
	_saving = false
	finished.emit(true)
	if err == "save_failed":
		push_warning("프로필을 저장하지 못해 이번 실행에만 적용됩니다.")


func _handle_key(event: InputEventKey) -> bool:
	if _name_edit.has_focus() and event.keycode in [KEY_LEFT, KEY_RIGHT]:
		return false
	match event.keycode:
		KEY_LEFT:
			_select(_look - 1)
			return true
		KEY_RIGHT:
			_select(_look + 1)
			return true
	return false


func _process(delta: float) -> void:
	# 미리보기가 가끔 방향을 바꿔 돌아보게 한다
	if not _open:
		return
	_spin_t += delta
	if _spin_t > 2.2:
		_spin_t = 0.0
		_preview.dir = [3, 0, 1, 2][(([3, 0, 1, 2].find(_preview.dir)) + 1) % 4]
