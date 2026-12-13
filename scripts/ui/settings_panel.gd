extends Control
## 첫 입장과 설정에서 같은 닉네임 입력란을 사용한다.

signal first_name_chosen

const CHANNELS := [
	["master", "전체", "speaker"],
	["music", "배경음", "music"],
	["effects", "효과음", "bell"],
]

var _first_entry := false
var _welcome: VBoxContainer
var _header: HBoxContainer
var _nickname: LineEdit
var _name_button: Button
var _name_note: Label
var _audio: VBoxContainer
var _sliders := {}
var _mute: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()
	UiTheme.dim(self)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 306
	panel.add_theme_stylebox_override("panel", UiTheme.frame(UiTheme.SEA, 15, 12))
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 9)
	panel.add_child(column)

	_welcome = VBoxContainer.new()
	column.add_child(_welcome)
	var fish := TextureRect.new()
	fish.texture = UiTheme.Icons.get_icon("reel_fish")
	fish.custom_minimum_size = Vector2(32, 32)
	fish.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_welcome.add_child(fish)
	var port := Label.new()
	port.text = "물빛 항구"
	port.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	port.add_theme_font_size_override("font_size", 20)
	port.add_theme_color_override("font_color", UiTheme.GOLD)
	_welcome.add_child(port)
	var intro := Label.new()
	intro.text = "항구에서 사용할 닉네임을 정해 주세요."
	intro.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_welcome.add_child(intro)

	_header = HBoxContainer.new()
	column.add_child(_header)
	var title := Label.new()
	title.text = "설정"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", UiTheme.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header.add_child(title)
	var close_button := Button.new()
	close_button.text = "닫기  Esc"
	close_button.pressed.connect(close)
	_header.add_child(close_button)

	_build_name_form(column)
	_audio = VBoxContainer.new()
	_audio.add_theme_constant_override("separation", 8)
	column.add_child(_audio)
	_audio.add_child(HSeparator.new())
	for spec in CHANNELS:
		_add_row(_audio, spec[0], spec[1], spec[2])
	_audio.add_child(HSeparator.new())

	var footer := HBoxContainer.new()
	_audio.add_child(footer)
	_mute = Button.new()
	_mute.toggle_mode = true
	_mute.toggled.connect(_toggle_mute)
	footer.add_child(_mute)
	footer.add_spacer(false)
	var reset := Button.new()
	reset.text = "소리 기본값 복원"
	reset.pressed.connect(_reset)
	footer.add_child(reset)


func _build_name_form(column: VBoxContainer) -> void:
	var form := VBoxContainer.new()
	column.add_child(form)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	form.add_child(row)
	var label := Label.new()
	label.text = "닉네임"
	row.add_child(label)
	_nickname = LineEdit.new()
	_nickname.accessibility_name = "닉네임"
	_nickname.placeholder_text = "1~%d자" % Lobby.NAME_LIMIT
	_nickname.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nickname.add_theme_stylebox_override("normal", UiTheme.frame(UiTheme.DEEP, 7, 5))
	_nickname.add_theme_color_override("font_color", UiTheme.PAPER)
	_nickname.add_theme_color_override("caret_color", UiTheme.GOLD)
	_nickname.text_submitted.connect(func(_value: String): _apply_name())
	_nickname.text_changed.connect(func(_value: String): _name_note.text = _name_help())
	row.add_child(_nickname)
	_name_button = Button.new()
	_name_button.add_theme_stylebox_override("normal", UiTheme.frame(UiTheme.GOLD))
	_name_button.pressed.connect(_apply_name)
	row.add_child(_name_button)
	_name_note = Label.new()
	_name_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_note.add_theme_color_override("font_color", UiTheme.MUTED)
	form.add_child(_name_note)


func _name_help() -> String:
	if _first_entry:
		return "입장한 뒤에도 설정에서 변경할 수 있어요."
	return "닉네임은 이 기기에 저장됩니다." if Backend.is_offline() else "온라인에서는 다음 입장부터 적용됩니다."


func _apply_name() -> void:
	if not Lobby.valid_nickname(_nickname.text):
		_name_note.text = "닉네임을 1~%d자로 입력해 주세요." % Lobby.NAME_LIMIT
		_nickname.grab_focus()
		Sfx.play("wrong")
		return
	var saved := Lobby.set_nickname(_nickname.text)
	_nickname.text = Lobby.player_name
	_nickname.release_focus()
	Sfx.play("click")
	if _first_entry:
		hide()
		_first_entry = false
		first_name_chosen.emit()
	else:
		_name_note.text = "닉네임을 변경했어요." if Backend.is_offline() else "다음 입장에 사용할 이름을 저장했어요."
	if not saved:
		_name_note.text = "저장할 수 없어 이번 실행에만 적용됩니다."


func _add_row(column: VBoxContainer, channel: String, caption: String, icon: String) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 22
	row.add_theme_constant_override("separation", 6)
	column.add_child(row)
	var symbol := TextureRect.new()
	symbol.texture = UiTheme.Icons.get_icon(icon)
	symbol.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	row.add_child(symbol)
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size.x = 43
	row.add_child(label)
	var slider := HSlider.new()
	slider.accessibility_name = caption
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.max_value = 100
	slider.step = 1
	row.add_child(slider)
	_sliders[channel] = slider
	var readout := Label.new()
	readout.custom_minimum_size.x = 38
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout.add_theme_color_override("font_color", UiTheme.PAPER)
	row.add_child(readout)
	slider.value_changed.connect(func(value: float):
		readout.text = "%d%%" % int(value)
		Sfx.set_level(channel, int(value)))
	if channel == "effects":
		slider.drag_ended.connect(func(changed: bool):
			if changed:
				Sfx.play("click"))
	slider.set_value_no_signal(Sfx.levels[channel])
	readout.text = "%d%%" % Sfx.levels[channel]


func open(first_entry := false) -> void:
	_first_entry = first_entry
	_welcome.visible = first_entry
	_header.visible = not first_entry
	_audio.visible = not first_entry
	_nickname.text = Lobby.player_name
	_name_button.text = "입장하기" if first_entry else "변경"
	_name_note.text = _name_help()
	_mute.set_pressed_no_signal(Sfx.muted)
	_update_mute_label()
	show()
	if first_entry:
		_nickname.grab_focus()
		_nickname.select_all()
	else:
		_sliders.master.grab_focus()
		Sfx.play("open")


func close() -> void:
	if _first_entry:
		return
	hide()
	Sfx.flush_settings()
	Sfx.play("close")


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _toggle_mute(enabled: bool) -> void:
	Sfx.set_muted(enabled)
	_update_mute_label()
	Sfx.play("click")


func _update_mute_label() -> void:
	_mute.text = "음소거 해제" if Sfx.muted else "전체 음소거"


func _reset() -> void:
	for channel in _sliders:
		_sliders[channel].value = Sfx.DEFAULTS[channel]
	_mute.button_pressed = false
	Sfx.play("click")
