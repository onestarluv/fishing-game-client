class_name DialogueBox
extends Control
## 화면 아래 대화창. 글자가 한 자씩 나오고, Space/Enter/클릭으로 넘긴다.
## 마지막 줄에 선택지가 있으면 ↑↓ 로 고르고 Space 로 정한다 (Esc = 취소).
##
##   var choice: int = await dialogue.run("이름", ["첫 줄", "둘째 줄"], ["팔기", "그만두기"])
##   선택지가 없으면 0, Esc 로 닫으면 -1.

signal advanced
signal closed(choice: int)

const CHARS_PER_SEC := 45.0

var auto: bool = false                 # 테스트: 저절로 넘기고 auto_choice 번째 선택지를 고른다
var auto_choice: int = 0

var _panel: PanelContainer
var _name: Label
var _text: Label
var _choice_box: VBoxContainer
var _choices: Array = []
var _selected: int = 0
var _typing: float = 0.0
var _auto_t: float = 0.0
var _waiting_choice: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	visible = false
	_panel = PanelContainer.new()
	_panel.position = Vector2(16, 268)
	_panel.size = Vector2(608, 86)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.gui_input.connect(_on_panel_input)
	add_child(_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	_panel.add_child(col)
	_name = Label.new()
	_name.add_theme_color_override("font_color", UiTheme.GOLD)
	col.add_child(_name)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(580, 48)
	col.add_child(_text)
	_choice_box = VBoxContainer.new()
	_choice_box.position = Vector2(470, 200)
	_choice_box.add_theme_constant_override("separation", 2)
	add_child(_choice_box)


func is_open() -> bool:
	return visible


func run(speaker: String, lines: Array, choices: Array = []) -> int:
	visible = true
	_name.text = speaker
	_clear_choices()
	for i in lines.size():
		_show_line(str(lines[i]))
		var last := i == lines.size() - 1
		if last and not choices.is_empty():
			_show_choices(choices)
		var result: int = await _wait_advance()
		if result < 0:
			_finish(-1)
			return -1
		if last and not choices.is_empty():
			var picked := _selected
			_finish(picked)
			return picked
	_finish(0)
	return 0


func _finish(choice: int) -> void:
	_clear_choices()
	visible = false
	closed.emit(choice)


func _show_line(t: String) -> void:
	_text.text = t
	_text.visible_characters = 0
	_typing = 0.0
	_auto_t = 0.0


func _show_choices(choices: Array) -> void:
	_choices = choices
	_selected = 0
	_waiting_choice = true
	for i in choices.size():
		var b := Button.new()
		b.text = str(choices[i])
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(150, 0)
		b.pressed.connect(func():
			_selected = i
			_advance_signal(0))
		_choice_box.add_child(b)
	_choice_box.position = Vector2(470, 264 - choices.size() * 24)
	_refresh_choices()


func _clear_choices() -> void:
	_waiting_choice = false
	_choices = []
	for c in _choice_box.get_children():
		_choice_box.remove_child(c)
		c.queue_free()


func _refresh_choices() -> void:
	for i in _choice_box.get_child_count():
		var b: Button = _choice_box.get_child(i)
		b.text = ("▶ " if i == _selected else "   ") + str(_choices[i])
		b.modulate = UiTheme.GOLD if i == _selected else Color.WHITE


var _last_result: int = 0


func _wait_advance() -> int:
	await advanced
	return _last_result


func _advance_signal(result: int) -> void:
	_last_result = result
	advanced.emit()


func _typing_done() -> bool:
	return _text.visible_characters < 0 or _text.visible_characters >= _text.text.length()


func _press() -> void:
	if not _typing_done():
		_text.visible_characters = -1
		return
	Sfx.play("click")
	_advance_signal(0)


func _process(delta: float) -> void:
	if not visible:
		return
	if not _typing_done():
		_typing += delta * CHARS_PER_SEC
		_text.visible_characters = int(_typing)
	if auto:
		_auto_t += delta
		if _auto_t > 0.1:
			_text.visible_characters = -1
			_auto_t = 0.0
			if _waiting_choice:
				_selected = clampi(auto_choice, 0, _choices.size() - 1)
			_advance_signal(0)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_E:
				_press()
			KEY_ESCAPE:
				_advance_signal(-1)
			KEY_UP, KEY_W:
				if _waiting_choice and _typing_done():
					_selected = posmod(_selected - 1, _choices.size())
					_refresh_choices()
					Sfx.play("click")
			KEY_DOWN, KEY_S:
				if _waiting_choice and _typing_done():
					_selected = posmod(_selected + 1, _choices.size())
					_refresh_choices()
					Sfx.play("click")
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _waiting_choice:
			_press()
		get_viewport().set_input_as_handled()


func _on_panel_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not _waiting_choice:
		_press()
		accept_event()
