class_name RareBanner
extends Control
## 희귀 물고기 전체 알림 배너 (서버 rare_catch: starlight_koi · golden_carp).
## 화면 위 가운데로 내려와 빛줄기가 한 번 지나간 뒤 올라간다. 여러 개가 오면 하나씩 차례로 보여 준다.
## 같은 사람·같은 물고기 알림이 짧은 시간에 두 번 오면 한 번만 보여 준다(Lobby 에서 1차, 여기서 2차).

const SHOW_SEC := 3.4
const SLIDE_SEC := 0.25
const MAX_QUEUE := 6
const DEDUPE_SEC := 6.0

var queue: Array = []               # [{name, fish_id}]
var showing: bool = false
var shown_count: int = 0
var _panel: PanelContainer
var _icon: FishIconView
var _title: Label
var _text: Label
var _glint_t: float = -1.0
var _recent: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	offset_top = 0
	offset_bottom = 64
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.visible = false
	add_child(_panel)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	_panel.add_child(h)
	var star := TextureRect.new()
	star.texture = UiTheme.Icons.get_icon("star")
	star.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	h.add_child(star)
	_icon = FishIconView.new()
	_icon.custom_minimum_size = Vector2(32, 32)
	h.add_child(_icon)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_child(col)
	_title = UiTheme.label("", UiTheme.GOLD)
	col.add_child(_title)
	_text = UiTheme.label("", Color.WHITE, 16)
	col.add_child(_text)
	_panel.draw.connect(_draw_glint)


## 알림 하나 넣기. 바로 보여 줄 수 없으면 줄을 선다.
func push(player_name: String, fish_id: String) -> bool:
	var f := FishDB.get_fish(fish_id)
	if f == null:
		return false
	var now := Time.get_ticks_msec() / 1000.0
	var key := "%s|%s" % [player_name, fish_id]
	if _recent.has(key) and now - float(_recent[key]) < DEDUPE_SEC:
		return false
	_recent[key] = now
	queue.append({"name": player_name, "fish_id": fish_id})
	while queue.size() > MAX_QUEUE:
		queue.pop_front()
	if not showing:
		_show_next()
	return true


func _show_next() -> void:
	if queue.is_empty():
		showing = false
		_panel.visible = false
		return
	showing = true
	var item: Dictionary = queue.pop_front()
	var f := FishDB.get_fish(item["fish_id"])
	var color := FishDB.rarity_color(f.rarity)
	_panel.add_theme_stylebox_override("panel", UiTheme.frame(UiTheme.RARITY_FRAME.get(f.rarity, UiTheme.DEEP), 12, 5))
	_icon.fish = f
	_title.text = "★ %s 희귀어 출현! ★" % FishDB.rarity_name(f.rarity)
	_title.add_theme_color_override("font_color", color.lightened(0.2))
	var who: String = item["name"]
	var fish_obj := UiTheme.josa(f.display_name, "을", "를")
	_text.text = ("내가 %s 낚았습니다!" % fish_obj) if who == "나" else ("%s님이 %s 낚았습니다!" % [who, fish_obj])
	_panel.visible = true
	_panel.reset_size()
	await get_tree().process_frame
	var w := _panel.size.x
	var x := floorf((size.x - w) * 0.5)
	_panel.position = Vector2(x, -_panel.size.y - 4)
	shown_count += 1
	Sfx.play("rare")
	var tw := create_tween()
	tw.tween_property(_panel, "position:y", 30.0, SLIDE_SEC).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): _glint_t = 0.0)
	tw.tween_interval(SHOW_SEC if queue.is_empty() else SHOW_SEC * 0.6)   # 줄이 길면 조금 빨리 넘긴다
	tw.tween_property(_panel, "position:y", -_panel.size.y - 4, SLIDE_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(_show_next)


func _process(delta: float) -> void:
	if _glint_t >= 0.0:
		_glint_t += delta
		if _glint_t > 0.7:
			_glint_t = -1.0
		_panel.queue_redraw()


## 빛줄기: 2px 계단 모양 사선이 왼쪽에서 오른쪽으로 지나간다
func _draw_glint() -> void:
	if _glint_t < 0.0:
		return
	var w := _panel.size.x
	var h := _panel.size.y
	var x0 := -h + (_glint_t / 0.7) * (w + h)
	var y := 3.0
	while y < h - 3.0:
		var x := floorf(x0 + (h - y) * 0.6)
		if x > 3 and x < w - 6:
			_panel.draw_rect(Rect2(x, y, 4, 2), Color(1, 1, 1, 0.35))
		y += 2.0
