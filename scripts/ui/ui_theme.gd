class_name UiTheme
extends RefCounted
## HUD 공용 테마: 불투명한 남색 패널과 버튼. 맵 위에 겹쳐도 글자가 잘 읽히게 한다.


static func make() -> Theme:
	var t := Theme.new()
	var panel := _box(Color(0.07, 0.09, 0.14, 0.95), Color(0.55, 0.65, 0.85, 0.9), 6)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "TabContainer", _box(Color(0.1, 0.12, 0.19, 0.97), Color(0.35, 0.42, 0.6), 6))
	t.set_stylebox("tab_selected", "TabContainer", _box(Color(0.2, 0.26, 0.4), Color(0.55, 0.65, 0.85), 4))
	t.set_stylebox("tab_unselected", "TabContainer", _box(Color(0.1, 0.12, 0.19, 0.9), Color(0.3, 0.35, 0.5), 4))
	t.set_stylebox("tab_hovered", "TabContainer", _box(Color(0.16, 0.2, 0.3), Color(0.45, 0.55, 0.75), 4))
	t.set_stylebox("normal", "Button", _box(Color(0.15, 0.19, 0.29, 0.95), Color(0.4, 0.5, 0.7), 4))
	t.set_stylebox("hover", "Button", _box(Color(0.22, 0.28, 0.42, 0.97), Color(0.6, 0.7, 0.9), 4))
	t.set_stylebox("pressed", "Button", _box(Color(0.1, 0.13, 0.2), Color(0.6, 0.7, 0.9), 4))
	t.set_stylebox("disabled", "Button", _box(Color(0.12, 0.13, 0.16, 0.9), Color(0.25, 0.27, 0.32), 4))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_disabled_color", "Button", Color(0.5, 0.52, 0.58))
	return t


static func _box(bg: Color, border: Color, margin: float) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = maxf(2.0, margin - 3.0)
	s.content_margin_bottom = maxf(2.0, margin - 3.0)
	return s
