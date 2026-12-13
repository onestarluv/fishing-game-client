class_name MarketPanel
extends PixelWindow
## 시세표. 서버가 1분마다 보내는 market 메시지(Market 자동 로드)로 저절로 갱신된다.
## 첫 시세를 받기 전에는 "기준가"라고 크게 표시한다. 실제 판매가는 판매 응답의 unitPrice 다.

var _badge: Label
var _age: Label
var _rows: VBoxContainer
var _age_t: float = 0.0


func _init() -> void:
	setup("시세표", "chart", Vector2(472, 268))


func _ready() -> void:
	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 6)
	body.add_child(info)
	_badge = UiTheme.label("", UiTheme.INK)
	var badge_box := PanelContainer.new()
	badge_box.name = "Badge"
	badge_box.add_child(_badge)
	info.add_child(badge_box)
	_age = UiTheme.label("", UiTheme.MUTED)
	_age.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(_age)

	var head := _row_box()
	for spec in [["물고기", 150, HORIZONTAL_ALIGNMENT_LEFT], ["기준가", 58, HORIZONTAL_ALIGNMENT_RIGHT],
			["현재가", 62, HORIZONTAL_ALIGNMENT_RIGHT], ["직전 대비", 72, HORIZONTAL_ALIGNMENT_RIGHT],
			["기준 대비", 70, HORIZONTAL_ALIGNMENT_RIGHT]]:
		var l := UiTheme.label(spec[0], UiTheme.MUTED)
		l.custom_minimum_size.x = spec[1]
		l.horizontal_alignment = spec[2]
		head.add_child(l)
	body.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 1)
	scroll.add_child(_rows)
	var foot := UiTheme.label("실제 판매가는 팔 때의 서버 시세로 정해집니다. 시세는 1분마다 바뀝니다.", UiTheme.MUTED)
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(foot)
	Market.updated.connect(_refresh)


func open_window() -> void:
	super.open_window()
	_refresh()


func _row_box() -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	return h


func _refresh() -> void:
	if not is_inside_tree() or _rows == null:
		return
	_badge.text = " 실시간 " if Market.live else " 기준가 "
	var badge_box: PanelContainer = _badge.get_parent()
	badge_box.add_theme_stylebox_override("panel", UiTheme.frame(UiTheme.FOAM if Market.live else UiTheme.GOLD, 4, 1))
	_age.text = Market.age_text()
	for c in _rows.get_children():
		c.queue_free()
	var odd := false
	for f in FishDB.fish_list:
		var line := PanelContainer.new()
		line.add_theme_stylebox_override("panel", UiTheme.frame(Color("21414c") if odd else Color("1c3a44"), 4, 1))
		odd = not odd
		var h := _row_box()
		line.add_child(h)
		var name_box := HBoxContainer.new()
		name_box.custom_minimum_size.x = 146
		name_box.add_theme_constant_override("separation", 4)
		h.add_child(name_box)
		var icon := FishIconView.new()
		icon.fish = f
		icon.custom_minimum_size = Vector2(16, 16)
		name_box.add_child(icon)
		var n := UiTheme.label(f.display_name, FishDB.rarity_color(f.rarity).lightened(0.15))
		n.clip_text = true
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.tooltip_text = "%s · %s" % [f.display_name, FishDB.rarity_name(f.rarity)]
		n.mouse_filter = Control.MOUSE_FILTER_PASS
		name_box.add_child(n)
		_cell(h, "%dG" % f.base_price, 58, UiTheme.MUTED)
		var live := Market.has_live_price(f.id)
		_cell(h, "%dG" % Market.price_of(f.id) if live else "-", 62, UiTheme.GOLD)
		var d := Market.delta_prev(f.id)
		if not live:
			_cell(h, "대기", 72, UiTheme.MUTED)
		elif d > 0:
			_cell(h, "▲ %d" % d, 72, UiTheme.UP)
		elif d < 0:
			_cell(h, "▼ %d" % -d, 72, UiTheme.DOWN)
		else:
			_cell(h, "-  0", 72, UiTheme.MUTED)
		var pct := Market.change_vs_base(f.id)
		var pct_color := UiTheme.UP if pct > 0.05 else (UiTheme.DOWN if pct < -0.05 else UiTheme.MUTED)
		_cell(h, ("%+.1f%%" % pct) if live else "0.0%", 70, pct_color)
		_rows.add_child(line)


func _cell(h: HBoxContainer, text: String, width: int, color: Color) -> void:
	var l := UiTheme.label(text, color)
	l.custom_minimum_size.x = width
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(l)


func _process(delta: float) -> void:
	if not _open:
		return
	_age_t += delta
	if _age_t >= 1.0:
		_age_t = 0.0
		_age.text = Market.age_text()
