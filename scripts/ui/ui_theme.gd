class_name UiTheme
extends RefCounted
## 항구의 16px 타일에 맞춘 공용 도트 UI.
## - 모서리를 2px 깎은 9칸 도트 프레임(둥근 모서리·그라데이션·그림자 없음)
## - 버튼은 누르면 글자가 1px 내려가고, 올리면 밝아진다
## - 창은 짧게 커지며 열리고 줄어들며 닫힌다(pop_in / pop_out)

const Icons := preload("res://scripts/ui/pixel_icons.gd")
const INK := Color("1d303d")
const SEA := Color("244854")
const DEEP := Color("193742")
const FOAM := Color("83dbca")
const PAPER := Color("fff0cb")
const GOLD := Color("ffce69")
const CORAL := Color("ff846d")
const MUTED := Color("afcfd0")
const SHADE := Color("0f2234a6")
const UP := Color("ff7a64")       # 가격 상승 (빨강)
const DOWN := Color("6fb4ff")     # 가격 하락 (파랑)
const OK := Color("8fe08a")
const RARITY_FRAME := {"rare": Color("2c4f7a"), "epic": Color("4e2d6e"), "legendary": Color("6e4d12")}

static var _theme: Theme = null


static func make() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font_size = 12
	t.set_color("font_color", "Label", Color("fff9e4"))
	t.set_stylebox("panel", "PanelContainer", frame(SEA, 10, 8))
	t.set_stylebox("panel", "TabContainer", frame(DEEP, 8, 8))
	for type in ["TabContainer", "TabBar"]:
		t.set_stylebox("tab_selected", type, frame(GOLD, 10, 4))
		t.set_stylebox("tab_unselected", type, frame(SEA, 10, 4))
		t.set_stylebox("tab_hovered", type, frame(Color("387080"), 10, 4))
		t.set_stylebox("tab_focus", type, StyleBoxEmpty.new())
		t.set_color("font_selected_color", type, INK)
		t.set_color("font_unselected_color", type, MUTED)
		t.set_color("font_hovered_color", type, Color.WHITE)
	_button_styles(t, "Button", PAPER, Color("ffdb85"), GOLD)
	t.set_stylebox("disabled", "Button", frame(Color("90a8a8")))
	for state in ["", "hover_", "pressed_", "hover_pressed_", "focus_"]:
		t.set_color("font_" + state + "color", "Button", INK)
	t.set_color("font_disabled_color", "Button", Color("4c6066"))
	t.set_color("icon_disabled_color", "Button", Color(1, 1, 1, 0.45))
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = FOAM
	focus.set_border_width_all(1)
	focus.set_expand_margin_all(1)
	t.set_stylebox("focus", "Button", focus)
	t.set_stylebox("focus", "HSlider", focus)
	# 입력란
	t.set_stylebox("normal", "LineEdit", frame(DEEP, 7, 5))
	t.set_stylebox("read_only", "LineEdit", frame(Color("2d4a52"), 7, 5))
	var edit_focus := StyleBoxFlat.new()
	edit_focus.draw_center = false
	edit_focus.border_color = GOLD
	edit_focus.set_border_width_all(1)
	edit_focus.set_expand_margin_all(1)
	t.set_stylebox("focus", "LineEdit", edit_focus)
	t.set_color("font_color", "LineEdit", PAPER)
	t.set_color("font_placeholder_color", "LineEdit", Color(MUTED, 0.6))
	t.set_color("caret_color", "LineEdit", GOLD)
	t.set_color("selection_color", "LineEdit", Color(FOAM, 0.4))
	# 슬라이더
	t.set_stylebox("slider", "HSlider", frame(DEEP, 0, 4))
	t.set_stylebox("grabber_area", "HSlider", frame(FOAM, 0, 4))
	t.set_stylebox("grabber_area_highlight", "HSlider", frame(GOLD, 0, 4))
	for state in ["grabber", "grabber_highlight"]:
		t.set_icon(state, "HSlider", Icons.get_icon("float"))
	# 스크롤 막대: 얇은 도트 막대
	for bar in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", bar, _flat(Color(INK, 0.6), 3))
		t.set_stylebox("grabber", bar, _flat(MUTED, 3))
		t.set_stylebox("grabber_highlight", bar, _flat(PAPER, 3))
		t.set_stylebox("grabber_pressed", bar, _flat(GOLD, 3))
	# 구분선
	var sep := StyleBoxLine.new()
	sep.color = Color(MUTED, 0.35)
	sep.thickness = 1
	t.set_stylebox("separator", "HSeparator", sep)
	var vsep := StyleBoxLine.new()
	vsep.color = Color(MUTED, 0.35)
	vsep.vertical = true
	t.set_stylebox("separator", "VSeparator", vsep)
	t.set_stylebox("panel", "TooltipPanel", frame(INK.lightened(0.05), 6, 3))
	t.set_color("font_color", "TooltipLabel", PAPER)
	_theme = t
	return t


static func _button_styles(t: Theme, type: String, normal: Color, hover: Color, pressed: Color) -> void:
	t.set_stylebox("normal", type, frame(normal))
	t.set_stylebox("hover", type, frame(hover))
	t.set_stylebox("pressed", type, pressed_frame(pressed))
	t.set_stylebox("hover_pressed", type, pressed_frame(pressed))


static func _flat(c: Color, w: int) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = c
	b.content_margin_left = w
	b.content_margin_right = w
	b.content_margin_top = w
	b.content_margin_bottom = w
	return b


## 모서리와 위·아래 빛을 고정하고 가운데만 늘린다.
static func frame(color: Color, horizontal := 7, vertical := 4) -> StyleBoxTexture:
	var image := Image.create(9, 9, false, Image.FORMAT_RGBA8)
	for y in 9:
		for x in 9:
			var dx := mini(x, 8 - x)
			var dy := mini(y, 8 - y)
			if dx + dy < 2:
				continue
			var pixel := color
			if dx == 0 or dy == 0 or dx + dy == 2:
				pixel = INK.darkened(0.3)
			elif y >= 6:
				pixel = color.darkened(0.22)
			elif y == 1 or x == 1:
				pixel = color.lightened(0.25)
			image.set_pixel(x, y, pixel)
	var box := StyleBoxTexture.new()
	box.texture = ImageTexture.create_from_image(image)
	box.set_texture_margin_all(4)
	box.content_margin_left = horizontal
	box.content_margin_right = horizontal
	box.content_margin_top = vertical
	box.content_margin_bottom = vertical + 1
	return box


## 눌린 버튼: 빛이 아래로 가고 글자가 1px 내려간다
static func pressed_frame(color: Color, horizontal := 7, vertical := 4) -> StyleBoxTexture:
	var box := frame(color.darkened(0.06), horizontal, vertical)
	box.content_margin_top = vertical + 1
	box.content_margin_bottom = vertical
	return box


## 같은 색으로 버튼 상태 세 개를 한 번에 덮어쓴다
static func tint_button(b: Button, color: Color) -> void:
	b.add_theme_stylebox_override("normal", frame(color))
	b.add_theme_stylebox_override("hover", frame(color.lightened(0.18)))
	b.add_theme_stylebox_override("pressed", pressed_frame(color.darkened(0.1)))
	b.add_theme_stylebox_override("hover_pressed", pressed_frame(color.darkened(0.1)))


static func dim(parent: Control) -> ColorRect:
	var overlay := ColorRect.new()
	overlay.color = SHADE
	parent.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return overlay


## 글자 Label 하나
static func label(text: String, color := Color("fff9e4"), font_size := 12) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	if font_size != 12:
		l.add_theme_font_size_override("font_size", font_size)
	return l


## 아이콘 + 글자 버튼
static func icon_button(text: String, icon_id: String, tooltip := "") -> Button:
	var b := Button.new()
	b.text = text
	if icon_id != "":
		b.icon = Icons.get_icon(icon_id)
	b.tooltip_text = tooltip
	b.focus_mode = Control.FOCUS_NONE
	return b


## 창 열기: 살짝 작게 시작해 커지며 나타난다 (정수 배율 화면에서도 0.12초라 번짐이 눈에 띄지 않는다)
static func pop_in(c: Control) -> void:
	c.pivot_offset = c.size * 0.5
	c.scale = Vector2(0.94, 0.94)
	c.modulate.a = 0.0
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, 0.08)


## 창 닫기: 줄어들며 사라진 뒤 done 을 부른다
static func pop_out(c: Control, done: Callable) -> void:
	c.pivot_offset = c.size * 0.5
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "scale", Vector2(0.95, 0.95), 0.08)
	tw.tween_property(c, "modulate:a", 0.0, 0.08)
	tw.chain().tween_callback(func():
		c.scale = Vector2.ONE
		c.modulate.a = 1.0
		done.call())


## 받침에 맞는 조사: josa("붕어", "을", "를") → "붕어를". 한글이 아니면 둘을 함께 쓴다.
static func josa(word: String, with_final: String, without_final: String) -> String:
	if word.is_empty():
		return word
	var c := word.unicode_at(word.length() - 1)
	if c < 0xAC00 or c > 0xD7A3:
		return "%s%s(%s)" % [word, with_final, without_final]
	var has_final := (c - 0xAC00) % 28 != 0
	if with_final == "으로" and (c - 0xAC00) % 28 == 8:   # ㄹ 받침은 "로"
		has_final = false
	return word + (with_final if has_final else without_final)
