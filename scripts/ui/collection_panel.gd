class_name CollectionPanel
extends Control
## 가방(인벤토리) · 도감 · 낚시점 화면. 어디서나 Tab / I(가방) · B(도감) 로 열어 볼 수 있고 Tab / Esc 로 닫는다.
## 팔기는 어시장 상인, 낚싯대 강화는 낚시점 사장에게 말을 걸어 열었을 때만 된다 (open 의 opts).
## 판매와 낚싯대 강화는 Backend 를 거친다 (서버가 단가·비용을 정함).
## 판매 화면은 현재 시세(Market)로 예상 금액을 보여 주고, 실제 결과가 다르면 서버 결과를 따른다고 알려 준다.

signal closed

const PANEL_SIZE := Vector2(476, 252)

var _panel: PanelContainer
var _tabs: TabContainer
var _bag_list: VBoxContainer
var _dex_grid: GridContainer
var _dex_detail: Label
var _selected_fish: FishData
var _shop_box: VBoxContainer
var _status: Label
var _balance_label: Label
var _can_sell: bool = false
var _can_upgrade: bool = false
var _open: bool = false
var _sell_qty: Dictionary = {}      # fishId -> 팔 수량 (선택)
var _tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	UiTheme.dim(self)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = PANEL_SIZE
	_panel.add_theme_stylebox_override("panel", UiTheme.frame(UiTheme.SEA, 9, 7))
	center.add_child(_panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 5)
	_panel.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 5)
	root.add_child(header)
	var coin := TextureRect.new()
	coin.texture = UiTheme.Icons.get_icon("coin")
	coin.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	header.add_child(coin)
	_balance_label = Label.new()
	_balance_label.add_theme_color_override("font_color", UiTheme.PAPER)
	_balance_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_balance_label.clip_text = true
	header.add_child(_balance_label)
	var close_btn := UiTheme.icon_button("닫기", "close", "닫기 [Esc]")
	close_btn.pressed.connect(close)
	header.add_child(close_btn)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.tab_focus_mode = Control.FOCUS_NONE
	root.add_child(_tabs)

	# 가방
	var bag_scroll := ScrollContainer.new()
	bag_scroll.name = "가방"
	bag_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(bag_scroll)
	_bag_list = VBoxContainer.new()
	_bag_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bag_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag_list.add_theme_constant_override("separation", 3)
	bag_scroll.add_child(_bag_list)

	# 도감
	var dex_box := HBoxContainer.new()
	dex_box.name = "도감"
	_tabs.add_child(dex_box)
	var dex_scroll := ScrollContainer.new()
	dex_scroll.custom_minimum_size = Vector2(250, 0)
	dex_box.add_child(dex_scroll)
	var center_grid := CenterContainer.new()
	center_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dex_scroll.add_child(center_grid)
	_dex_grid = GridContainer.new()
	_dex_grid.columns = 5
	center_grid.add_child(_dex_grid)
	_dex_detail = Label.new()
	_dex_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dex_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dex_detail.add_theme_constant_override("line_spacing", 3)
	dex_box.add_child(_dex_detail)

	# 상점
	_shop_box = VBoxContainer.new()
	_shop_box.name = "낚시점"
	_shop_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_shop_box.add_theme_constant_override("separation", 10)
	_tabs.add_child(_shop_box)

	_status = Label.new()
	_status.add_theme_color_override("font_color", UiTheme.GOLD)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = PANEL_SIZE.x - 24
	root.add_child(_status)

	GameState.changed.connect(_refresh)
	Market.updated.connect(func():
		if _open and _can_sell:
			_refresh_bag())


func is_open() -> bool:
	return _open


## opts: {"sell": true} 어시장에서 열 때, {"upgrade": true} 낚시점에서 열 때
func open(tab: int = 0, opts: Dictionary = {}) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_panel.scale = Vector2.ONE
	_panel.modulate.a = 1.0
	_open = true
	visible = true
	_can_sell = bool(opts.get("sell", false))
	_can_upgrade = bool(opts.get("upgrade", false))
	_selected_fish = null
	_sell_qty.clear()
	_tabs.current_tab = tab
	_status.text = ""
	if _can_sell:
		_status.text = "어시장 — %s" % ("실시간 시세로 팝니다." if Market.live else "아직 시세를 받지 못해 기준가로 예상합니다.")
	elif _can_upgrade:
		_status.text = "낚시점 — 낚싯대를 강화할 수 있어요."
	_refresh()
	UiTheme.pop_in(_panel)
	Sfx.play("open")


func close() -> void:
	if not _open:
		return
	_open = false
	Sfx.play("close")
	closed.emit()
	if not is_inside_tree():
		visible = false
		return
	_panel.pivot_offset = _panel.size * 0.5
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(_panel, "scale", Vector2(0.95, 0.95), 0.08)
	_tween.tween_property(_panel, "modulate:a", 0.0, 0.08)
	_tween.chain().tween_callback(func():
		if not _open:
			visible = false
		_panel.scale = Vector2.ONE
		_panel.modulate.a = 1.0)


func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_TAB, KEY_I, KEY_B, KEY_ESCAPE]:
			close()
			get_viewport().set_input_as_handled()


func _refresh() -> void:
	if not is_inside_tree() or not _open:
		return
	var pending := GameState.pending_registration().size()
	_balance_label.text = "%dG%s   낚싯대 Lv.%d   도감 %d/%d%s" % [
		GameState.balance, "*" if GameState.balance_estimated else "", GameState.rod_level,
		GameState.discovered_count(), FishDB.fish_list.size(),
		"  (등록 대기 %d)" % pending if pending > 0 else ""]
	_balance_label.tooltip_text = "* 서버 조회 API 가 없어 이 기기에서 계산한 잔액입니다" if GameState.balance_estimated else ""
	_refresh_bag()
	_refresh_dex()
	_refresh_shop()


func _price_text(f: FishData) -> String:
	if Market.has_live_price(f.id):
		return "시세 %dG" % Market.price_of(f.id)
	return "기준가 %dG" % f.base_price


func _refresh_bag() -> void:
	for c in _bag_list.get_children():
		c.queue_free()
	_bag_list.alignment = BoxContainer.ALIGNMENT_BEGIN
	var any := false
	for f in FishDB.fish_list:
		var n := GameState.count_of(f.id)
		if n <= 0:
			continue
		any = true
		var line := PanelContainer.new()
		line.add_theme_stylebox_override("panel", UiTheme.frame(Color("21414c"), 4, 1))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		line.add_child(row)
		var icon := FishIconView.new()
		icon.fish = f
		icon.custom_minimum_size = Vector2(24, 24)
		row.add_child(icon)
		var name_label := Label.new()
		name_label.text = "%s  × %d" % [f.display_name, n]
		name_label.clip_text = true
		name_label.add_theme_color_override("font_color", FishDB.rarity_color(f.rarity).lightened(0.15))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var price := Label.new()
		price.add_theme_color_override("font_color", UiTheme.GOLD if Market.has_live_price(f.id) else UiTheme.MUTED)
		price.text = _price_text(f)   # 표시용. 실제 단가는 판매 응답의 unitPrice
		row.add_child(price)
		if _can_sell:
			_add_sell_controls(row, f, n)
		_bag_list.add_child(line)
	if not any:
		_bag_list.alignment = BoxContainer.ALIGNMENT_CENTER
		var bag := TextureRect.new()
		bag.texture = UiTheme.Icons.get_icon("bag")
		bag.custom_minimum_size = Vector2(32, 32)
		bag.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_bag_list.add_child(bag)
		var empty := Label.new()
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_theme_color_override("font_color", UiTheme.PAPER)
		empty.text = "가방이 비었어요"
		_bag_list.add_child(empty)
		var guide := Label.new()
		guide.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		guide.add_theme_color_override("font_color", UiTheme.MUTED)
		guide.text = "선착장에서 바다를 보고 Space를 꾹 눌렀다 떼세요."
		_bag_list.add_child(guide)
	elif not _can_sell:
		var hint := Label.new()
		hint.text = "물고기는 마을 어시장 상인에게 팔 수 있어요."
		hint.modulate = UiTheme.MUTED
		_bag_list.add_child(hint)


## [−] 수량 [+] [전체] [팔기 · 예상 금액]
func _add_sell_controls(row: HBoxContainer, f: FishData, have: int) -> void:
	var qty := clampi(int(_sell_qty.get(f.id, 1)), 1, have)
	_sell_qty[f.id] = qty
	var minus := Button.new()
	minus.text = "-"
	minus.focus_mode = Control.FOCUS_NONE
	minus.disabled = qty <= 1
	minus.pressed.connect(func(): _set_qty(f.id, qty - 1, have))
	row.add_child(minus)
	var q := Label.new()
	q.text = str(qty)
	q.custom_minimum_size.x = 22
	q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(q)
	var plus := Button.new()
	plus.text = "+"
	plus.focus_mode = Control.FOCUS_NONE
	plus.disabled = qty >= have
	plus.pressed.connect(func(): _set_qty(f.id, qty + 1, have))
	row.add_child(plus)
	var all := Button.new()
	all.text = "전체"
	all.focus_mode = Control.FOCUS_NONE
	all.disabled = qty == have
	all.pressed.connect(func(): _set_qty(f.id, have, have))
	row.add_child(all)
	var sell := Button.new()
	sell.text = "팔기 %dG" % Market.expected_total(f.id, qty)
	sell.tooltip_text = "예상 금액 = %s × %d. 실제 금액은 서버 시세로 정해집니다." % [_price_text(f), qty]
	sell.custom_minimum_size.x = 74
	sell.focus_mode = Control.FOCUS_NONE
	sell.disabled = Backend.busy
	UiTheme.tint_button(sell, UiTheme.GOLD)
	sell.pressed.connect(_sell.bind(f.id, qty))
	row.add_child(sell)


func _set_qty(fish_id: String, qty: int, have: int) -> void:
	_sell_qty[fish_id] = clampi(qty, 1, have)
	Sfx.play("click")
	_refresh_bag()


func _refresh_dex() -> void:
	for c in _dex_grid.get_children():
		c.queue_free()
	if _selected_fish == null:
		for f in FishDB.fish_list:
			if GameState.is_caught(f.id):
				_selected_fish = f
				break
		if _selected_fish == null and not FishDB.fish_list.is_empty():
			_selected_fish = FishDB.fish_list[0]
	var group := ButtonGroup.new()
	var unknown := UiTheme.frame(Color("608891"))
	for f in FishDB.fish_list:
		var found := GameState.is_discovered(f.id)
		var waiting := not found and GameState.is_caught(f.id)
		var cell := Button.new()
		cell.custom_minimum_size = Vector2(46, 46)
		cell.tooltip_text = f.display_name if found else ("등록 대기" if waiting else "???")
		cell.toggle_mode = true
		cell.button_group = group
		cell.button_pressed = f == _selected_fish
		cell.focus_mode = Control.FOCUS_NONE
		if waiting:
			cell.add_theme_stylebox_override("normal", UiTheme.frame(UiTheme.FOAM))
		elif not found:
			cell.add_theme_stylebox_override("normal", unknown)
		var icon := FishIconView.new()
		icon.fish = f
		icon.silhouette = not found
		cell.add_child(icon)
		icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		icon.offset_left = 4
		icon.offset_top = 4
		icon.offset_right = -4
		icon.offset_bottom = -4
		cell.pressed.connect(func():
			Sfx.play("click")
			_show_dex_detail(f))
		_dex_grid.add_child(cell)
	if _selected_fish != null:
		_show_dex_detail(_selected_fish)


func _show_dex_detail(f: FishData) -> void:
	_selected_fish = f
	var pct := FishDB.probability(f.id) * 100.0
	if GameState.is_caught(f.id) and not GameState.is_discovered(f.id):
		_dex_detail.text = "등록 대기   ·   %s\n\n도감관 앞의 윤 박사에게 가져가면 등록할 수 있어요." % FishDB.rarity_name(f.rarity)
		return
	if not GameState.is_discovered(f.id):
		_dex_detail.text = "미발견   ·   %s\n출현 확률  %.1f%%\n\n아직 잡지 못했어요." % [FishDB.rarity_name(f.rarity), pct]
		return
	var e: Dictionary = GameState.dex[f.id]
	var when := Time.get_date_string_from_unix_time(int(e.get("first_caught", 0)))
	_dex_detail.text = "%s   ·   %s\n출현 확률  %.1f%%\n기준가 %dG   %s\n잡은 수  %d\n첫 발견  %s\n\n%s" % [
		f.display_name, FishDB.rarity_name(f.rarity), pct, f.base_price,
		("시세 %dG" % Market.price_of(f.id)) if Market.has_live_price(f.id) else "",
		int(e.get("count", 0)), when, f.description]


func _refresh_shop() -> void:
	for c in _shop_box.get_children():
		c.queue_free()
	var info := Label.new()
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "낚싯대 Lv.%d\n강화하면 릴 감기 구간이 넓어지고, 입질 반응 시간과 방향키 제한 시간이 늘어납니다." % GameState.rod_level
	_shop_box.add_child(info)
	if not _can_upgrade:
		var where := Label.new()
		where.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		where.text = "강화는 마을 낚시점 사장에게 말을 걸어서 할 수 있어요."
		where.modulate = UiTheme.MUTED
		_shop_box.add_child(where)
		return
	var cost := Backend.next_upgrade_cost(GameState.ROD_TARGET)
	var btn := Button.new()
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UiTheme.tint_button(btn, UiTheme.GOLD)
	if Backend.is_offline() and cost < 0:
		btn.text = "최대 단계입니다"
		btn.disabled = true
	elif cost < 0:
		var estimate := Backend.estimated_upgrade_cost(GameState.ROD_TARGET, GameState.rod_level)
		btn.text = "낚싯대 강화 (예상 %dG)" % estimate if estimate >= 0 else "낚싯대 강화"
		btn.tooltip_text = "비용은 서버 정책으로 정해지며 결과 화면에 실제 비용이 표시됩니다."
	else:
		btn.text = "낚싯대 강화 (%dG)" % cost
	btn.disabled = btn.disabled or Backend.busy
	btn.pressed.connect(_upgrade_rod)
	_shop_box.add_child(btn)


func _sell(fish_id: String, qty: int) -> void:
	if Backend.busy or not _can_sell:
		return
	var expected := Market.expected_total(fish_id, qty)
	_status.text = "판매 중…"
	_refresh_bag()
	var r: BackendResult = await Backend.sell(fish_id, qty)
	if r.ok:
		GameState.apply_sale(r)
		_sell_qty.erase(fish_id)
		Sfx.play("coin")
		var total: Variant = r.get_int("totalAmount")
		var line := "%s %s마리를 %sG에 팔았습니다 (개당 %sG)" % [
			FishDB.get_fish(fish_id).display_name, r.get_str("quantity"), r.get_str("totalAmount"), r.get_str("unitPrice")]
		if total != null and total != expected:
			line += "\n시세가 바뀌어 예상 %dG와 달랐습니다. 서버 결과를 따릅니다." % expected
		_status.text = line
	else:
		Sfx.play("fail")
		_status.text = "판매 실패: %s" % r.error_text()
		if r.is_uncertain():
			_status.text += " — 결과를 확인하면 자동으로 반영합니다."
	_refresh()


func _upgrade_rod() -> void:
	if Backend.busy or not _can_upgrade:
		return
	_status.text = "강화 중…"
	var r: BackendResult = await Backend.upgrade(GameState.ROD_TARGET)
	if r.ok:
		GameState.apply_upgrade(r)
		Sfx.play("rare")
		_status.text = "낚싯대가 Lv.%s 가 되었습니다! (-%sG)" % [r.get_str("nextState"), r.get_str("cost")]
	else:
		Sfx.play("fail")
		if r.error_code == "insufficient_balance":
			GameState.note_insufficient_balance()
		_status.text = "강화 실패: %s" % r.error_text()
		if r.is_uncertain():
			_status.text += " — 결과를 확인하면 자동으로 반영합니다."
	_refresh()
