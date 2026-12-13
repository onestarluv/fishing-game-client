class_name UiTheme
extends RefCounted
## 항구의 16px 타일에 맞춘 공용 UI.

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


static func make() -> Theme:
	var t := Theme.new()
	t.default_font_size = 12
	t.set_color("font_color", "Label", Color("fff9e4"))
	t.set_stylebox("panel", "PanelContainer", frame(SEA, 10, 8))
	t.set_stylebox("panel", "TabContainer", frame(DEEP, 8, 8))
	for type in ["TabContainer", "TabBar"]:
		t.set_stylebox("tab_selected", type, frame(GOLD, 12, 5))
		t.set_stylebox("tab_unselected", type, frame(SEA, 12, 5))
		t.set_stylebox("tab_hovered", type, frame(Color("387080"), 12, 5))
		t.set_color("font_selected_color", type, INK)
		t.set_color("font_unselected_color", type, MUTED)
		t.set_color("font_hovered_color", type, Color.WHITE)
	t.set_stylebox("normal", "Button", frame(PAPER))
	t.set_stylebox("hover", "Button", frame(Color("ffdb85")))
	t.set_stylebox("pressed", "Button", frame(GOLD))
	t.set_stylebox("hover_pressed", "Button", frame(GOLD))
	t.set_stylebox("disabled", "Button", frame(Color("90a8a8")))
	for state in ["", "hover_", "pressed_", "hover_pressed_", "focus_", "disabled_"]:
		t.set_color("font_" + state + "color", "Button", INK)
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = FOAM
	focus.set_border_width_all(1)
	focus.set_expand_margin_all(1)
	t.set_stylebox("focus", "Button", focus)
	t.set_stylebox("focus", "HSlider", focus)
	var rail := frame(DEEP, 0, 4)
	t.set_stylebox("slider", "HSlider", rail)
	var fill := frame(FOAM, 0, 4)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", frame(GOLD, 0, 4))
	for state in ["grabber", "grabber_highlight"]:
		t.set_icon(state, "HSlider", Icons.get_icon("float"))
	return t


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


static func dim(parent: Control) -> void:
	var overlay := ColorRect.new()
	overlay.color = SHADE
	parent.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
