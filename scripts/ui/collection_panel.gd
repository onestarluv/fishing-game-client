class_name CollectionPanel
extends Control
## 가방(인벤토리) · 도감 · 낚시점 화면. 어디서나 Tab / I(가방) · B(도감) 로 열어 볼 수 있고 Tab / Esc 로 닫는다.
## 팔기는 어시장 상인, 낚싯대 강화는 낚시점 사장에게 말을 걸어 열었을 때만 된다 (open 의 opts).
## 판매와 낚싯대 강화는 Backend 를 거친다 (서버가 단가·비용을 정함).

signal closed

var _tabs: TabContainer
var _bag_list: VBoxContainer
var _dex_grid: GridContainer
var _dex_detail: Label
var _shop_box: VBoxContainer
var _status: Label
var _balance_label: Label
var _can_sell: bool = false
var _can_upgrade: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.position = Vector2.ZERO
	dim.size = Vector2(640, 360)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.position = Vector2(80, 36)
	panel.size = Vector2(480, 280)
	add_child(panel)

	var root := VBoxContainer.new()
	panel.add_child(root)

	var header := HBoxContainer.new()
	root.add_child(header)
	_balance_label = Label.new()
	_balance_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_balance_label)
	var close_btn := Button.new()
	close_btn.text = "닫기 (Tab)"
	close_btn.pressed.connect(close)
	header.add_child(close_btn)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_tabs)

	# 가방
	var bag_scroll := ScrollContainer.new()
	bag_scroll.name = "가방"
	_tabs.add_child(bag_scroll)
	_bag_list = VBoxContainer.new()
	_bag_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bag_scroll.add_child(_bag_list)

	# 도감
	var dex_box := HBoxContainer.new()
	dex_box.name = "도감"
	_tabs.add_child(dex_box)
	var dex_scroll := ScrollContainer.new()
	dex_scroll.custom_minimum_size = Vector2(260, 0)
	dex_box.add_child(dex_scroll)
	_dex_grid = GridContainer.new()
	_dex_grid.columns = 5
	dex_scroll.add_child(_dex_grid)
	_dex_detail = Label.new()
	_dex_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dex_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dex_detail.text = "칸을 누르면 설명이 나옵니다."
	dex_box.add_child(_dex_detail)

	# 상점
	_shop_box = VBoxContainer.new()
	_shop_box.name = "낚시점"
	_tabs.add_child(_shop_box)

	_status = Label.new()
	_status.modulate = Color(1, 0.9, 0.6)
	root.add_child(_status)

	GameState.changed.connect(_refresh)


## opts: {"sell": true} 어시장에서 열 때, {"upgrade": true} 낚시점에서 열 때
func open(tab: int = 0, opts: Dictionary = {}) -> void:
	visible = true
	_can_sell = bool(opts.get("sell", false))
	_can_upgrade = bool(opts.get("upgrade", false))
	_tabs.current_tab = tab
	_status.text = ""
	if _can_sell:
		_status.text = "어시장 — 팔 물고기를 고르세요."
	elif _can_upgrade:
		_status.text = "낚시점 — 낚싯대를 강화할 수 있어요."
	_refresh()
	Sfx.play("open")


func close() -> void:
	if not visible:
		return
	visible = false
	Sfx.play("close")
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_TAB, KEY_I, KEY_B, KEY_ESCAPE]:
			close()
			get_viewport().set_input_as_handled()


func _refresh() -> void:
	if not is_inside_tree():
		return
	var pending := GameState.pending_registration().size()
	_balance_label.text = "골드 %d   낚싯대 Lv.%d   도감 %d/%d%s" % [
		GameState.balance, GameState.rod_level, GameState.discovered_count(), FishDB.fish_list.size(),
		"   (등록 대기 %d)" % pending if pending > 0 else ""]
	_refresh_bag()
	_refresh_dex()
	_refresh_shop()


func _refresh_bag() -> void:
	for c in _bag_list.get_children():
		c.queue_free()
	var any := false
	for f in FishDB.fish_list:
		var n := GameState.count_of(f.id)
		if n <= 0:
			continue
		any = true
		var row := HBoxContainer.new()
		var icon := FishIconView.new()
		icon.fish = f
		icon.custom_minimum_size = Vector2(24, 24)
		row.add_child(icon)
		var name_label := Label.new()
		name_label.text = "%s  x%d" % [f.display_name, n]
		name_label.modulate = FishDB.rarity_color(f.rarity)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var price := Label.new()
		price.text = "약 %dG" % f.base_price   # 표시용 기준가. 실제 단가는 판매 응답의 unitPrice
		row.add_child(price)
		if not _can_sell:
			_bag_list.add_child(row)
			continue
		var sell1 := Button.new()
		sell1.text = "1개 팔기"
		sell1.pressed.connect(_sell.bind(f.id, 1))
		row.add_child(sell1)
		var sell_all := Button.new()
		sell_all.text = "모두"
		sell_all.pressed.connect(_sell.bind(f.id, n))
		row.add_child(sell_all)
		_bag_list.add_child(row)
	if not any:
		var empty := Label.new()
		empty.text = "가방이 비어 있습니다. 바닷가에서 낚시를 해 보세요!"
		_bag_list.add_child(empty)
	elif not _can_sell:
		var hint := Label.new()
		hint.text = "물고기는 마을 어시장 상인에게 팔 수 있어요."
		hint.modulate = Color(0.75, 0.8, 0.9)
		_bag_list.add_child(hint)


func _refresh_dex() -> void:
	for c in _dex_grid.get_children():
		c.queue_free()
	for f in FishDB.fish_list:
		var found := GameState.is_discovered(f.id)
		var waiting := not found and GameState.is_caught(f.id)
		var cell := Button.new()
		cell.custom_minimum_size = Vector2(46, 46)
		cell.tooltip_text = f.display_name if found else ("등록 대기" if waiting else "???")
		if waiting:
			cell.modulate = Color(1, 0.95, 0.6)
		var icon := FishIconView.new()
		icon.fish = f
		icon.silhouette = not found
		icon.set_anchors_preset(Control.PRESET_FULL_RECT)
		icon.offset_left = 4
		icon.offset_top = 4
		icon.offset_right = -4
		icon.offset_bottom = -4
		cell.add_child(icon)
		cell.pressed.connect(_show_dex_detail.bind(f))
		_dex_grid.add_child(cell)


func _show_dex_detail(f: FishData) -> void:
	Sfx.play("click")
	var pct := FishDB.probability(f.id) * 100.0
	if GameState.is_caught(f.id) and not GameState.is_discovered(f.id):
		_dex_detail.text = "??? (등록 대기)\n등급: %s\n\n잡았지만 아직 도감에 올리지 않았습니다.\n마을 도감관 앞의 도감 관리인에게 가져가세요." % FishDB.rarity_name(f.rarity)
		return
	if not GameState.is_discovered(f.id):
		_dex_detail.text = "???\n등급: %s\n출현 확률: %.1f%%\n\n아직 잡지 못했습니다." % [FishDB.rarity_name(f.rarity), pct]
		return
	var e: Dictionary = GameState.dex[f.id]
	var when := Time.get_datetime_string_from_unix_time(int(e.get("first_caught", 0)), true)
	_dex_detail.text = "%s\n등급: %s\n출현 확률: %.1f%%\n기준가: %dG\n잡은 수: %d\n처음 잡은 날: %s\n\n%s" % [
		f.display_name, FishDB.rarity_name(f.rarity), pct, f.base_price, int(e.get("count", 0)), when, f.description]


func _refresh_shop() -> void:
	for c in _shop_box.get_children():
		c.queue_free()
	var info := Label.new()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "낚싯대 Lv.%d\n강화하면 릴 감기 구간이 넓어지고, 입질 반응 시간과 방향키 제한 시간이 늘어납니다." % GameState.rod_level
	_shop_box.add_child(info)
	if not _can_upgrade:
		var where := Label.new()
		where.text = "강화는 마을 낚시점 사장에게 말을 걸어서 할 수 있어요."
		where.modulate = Color(0.75, 0.8, 0.9)
		_shop_box.add_child(where)
		return
	var cost := Backend.next_upgrade_cost(GameState.ROD_TARGET)
	var btn := Button.new()
	if Backend.is_offline() and cost < 0:
		btn.text = "최대 단계입니다"
		btn.disabled = true
	elif cost < 0:
		btn.text = "낚싯대 강화 (비용은 서버가 결정)"
	else:
		btn.text = "낚싯대 강화 (%dG)" % cost
	btn.pressed.connect(_upgrade_rod)
	_shop_box.add_child(btn)


func _sell(fish_id: String, qty: int) -> void:
	if Backend.busy or not _can_sell:
		return
	_status.text = "판매 중…"
	var r: BackendResult = await Backend.sell(fish_id, qty)
	if r.ok:
		GameState.apply_sale(r)
		Sfx.play("coin")
		_status.text = "%s %s개를 %sG에 팔았습니다 (개당 %sG)" % [
			FishDB.get_fish(fish_id).display_name, r.get_str("quantity"), r.get_str("totalAmount"), r.get_str("unitPrice")]
	else:
		Sfx.play("fail")
		_status.text = "판매 실패: %s" % r.error_text()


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
		_status.text = "강화 실패: %s" % r.error_text()
