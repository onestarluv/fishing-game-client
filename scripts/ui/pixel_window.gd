class_name PixelWindow
extends Control
## 화면 가운데 뜨는 도트 창 하나 (시세표·랭킹·캐릭터 등 공용).
## 제목줄(아이콘 + 제목 + 닫기), 본문(body), 열기·닫기 애니메이션, Esc 로 닫기.
##   var w := PixelWindow.new().setup("시세표", "chart", Vector2(480, 260))
##   w.body.add_child(...)
##   w.open_window()      /  w.close_window()  →  closed

signal closed

var title: String = ""
var icon_id: String = ""
var panel_size: Vector2 = Vector2(456, 250)
var closable: bool = true
var panel: PanelContainer
var header: HBoxContainer
var body: VBoxContainer
var close_button: Button
var title_label: Label
var _open: bool = false
var _tween: Tween


## 창 만들기. 하위 클래스는 _init() 에서 부른다.
func setup(p_title: String, p_icon: String, p_size: Vector2) -> PixelWindow:
	title = p_title
	icon_id = p_icon
	panel_size = p_size
	_build()
	return self


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	UiTheme.dim(self)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	panel.custom_minimum_size = panel_size
	panel.add_theme_stylebox_override("panel", UiTheme.frame(UiTheme.SEA, 9, 7))
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)
	header = HBoxContainer.new()
	header.add_theme_constant_override("separation", 5)
	col.add_child(header)
	if icon_id != "":
		var icon := TextureRect.new()
		icon.texture = UiTheme.Icons.get_icon(icon_id)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		header.add_child(icon)
	title_label = UiTheme.label(title, UiTheme.GOLD, 16)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_label)
	close_button = UiTheme.icon_button("닫기", "close", "닫기 [Esc]")
	close_button.pressed.connect(close_window)
	header.add_child(close_button)
	body = VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 5)
	col.add_child(body)


func is_open() -> bool:
	return _open


func open_window() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	panel.scale = Vector2.ONE
	panel.modulate.a = 1.0
	close_button.visible = closable
	_open = true
	visible = true
	UiTheme.pop_in(panel)
	Sfx.play("open")


func close_window() -> void:
	if not _open:
		return
	_open = false
	Sfx.play("close")
	closed.emit()
	if not is_inside_tree():
		visible = false
		return
	panel.pivot_offset = panel.size * 0.5
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(panel, "scale", Vector2(0.95, 0.95), 0.08)
	_tween.tween_property(panel, "modulate:a", 0.0, 0.08)
	_tween.chain().tween_callback(func():
		if not _open:
			visible = false
		panel.scale = Vector2.ONE
		panel.modulate.a = 1.0)


func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE and closable:
			close_window()
			get_viewport().set_input_as_handled()
		elif _handle_key(event):
			get_viewport().set_input_as_handled()


## 하위 창이 단축키를 처리하면 true
func _handle_key(_event: InputEventKey) -> bool:
	return false
