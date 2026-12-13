class_name ReelMinigame
extends Control
## 릴링 미니게임. 세로 막대 안에서 움직이는 물고기를 "잡기 구간"으로 따라간다.
##
## - Space(또는 마우스 왼쪽)를 누르고 있으면 구간이 올라가고, 떼면 내려간다.
## - 구간 안에 물고기가 있으면 진행도가 차고, 벗어나면 줄어든다.
## - 진행도 100% = 성공, 0% = 실패(줄이 끊어짐).

signal finished(success: bool)

const WATER := Rect2(10, 26, 42, 150)
const GAUGE := Rect2(60, 26, 10, 150)
const WOOD := Color("b57648")
const BRASS := Color("e7ae60")
const START_PROGRESS := 0.3

var difficulty: float = 0.3          # 0(쉬움) ~ 1(어려움)
var zone_size: float = 0.25          # 막대 길이 대비 잡기 구간 비율
var auto_play: bool = false          # 테스트용: 구간이 알아서 물고기를 따라간다

var progress: float = START_PROGRESS
var running: bool = false
var fish_pos: float = 0.5            # 0(아래) ~ 1(위)
var _fish_target: float = 0.5
var _retarget_in: float = 0.0
var zone_pos: float = 0.2            # 구간 아래쪽 끝
var _zone_vel: float = 0.0
var _t: float = 0.0
var _holding := false
var _frame := UiTheme.frame(UiTheme.DEEP)
var _rim := UiTheme.frame(WOOD)
var _key_up := UiTheme.frame(UiTheme.PAPER)
var _key_down := UiTheme.frame(UiTheme.GOLD)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(80, 212)
	size = custom_minimum_size
	visible = false


func start(p_difficulty: float, p_zone_size: float) -> void:
	difficulty = clampf(p_difficulty, 0.0, 1.0)
	zone_size = clampf(p_zone_size, 0.1, 0.6)
	progress = START_PROGRESS
	fish_pos = 0.5
	_fish_target = 0.5
	_retarget_in = 0.0
	zone_pos = 0.5 - zone_size * 0.5
	_zone_vel = 0.0
	_holding = false
	running = true
	visible = true
	queue_redraw()


func stop() -> void:
	running = false
	visible = false


func _process(delta: float) -> void:
	if not running:
		return
	_t += delta
	_update_fish(delta)
	_update_zone(delta)
	if _inside_zone():
		progress += 0.32 * delta
	else:
		progress -= (0.16 + 0.22 * difficulty) * delta
	progress = clampf(progress, 0.0, 1.0)
	queue_redraw()
	if progress >= 1.0 or progress <= 0.0:
		var ok := progress >= 1.0
		stop()
		finished.emit(ok)


func _update_fish(delta: float) -> void:
	_retarget_in -= delta
	if _retarget_in <= 0.0:
		# 어려울수록 자주, 멀리 움직인다
		_retarget_in = randf_range(0.5, 1.4) * lerpf(1.3, 0.45, difficulty)
		var jump := randf_range(0.15, 0.35 + 0.5 * difficulty)
		_fish_target = clampf(fish_pos + jump * (1.0 if randf() < 0.5 else -1.0), 0.03, 0.97)
	var speed := lerpf(0.35, 1.3, difficulty)
	fish_pos = move_toward(fish_pos, _fish_target, speed * delta)
	fish_pos += sin(_t * 9.0) * 0.002 * difficulty


func _update_zone(delta: float) -> void:
	_holding = Input.is_key_pressed(KEY_SPACE) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if auto_play:
		_holding = fish_pos > zone_pos + zone_size * 0.5
	_zone_vel += (2.6 if _holding else -2.2) * delta
	_zone_vel = clampf(_zone_vel, -1.2, 1.2)
	zone_pos += _zone_vel * delta
	var max_pos := 1.0 - zone_size
	if zone_pos < 0.0:
		zone_pos = 0.0
		_zone_vel = absf(_zone_vel) * 0.3   # 바닥에서 살짝 튕긴다
	elif zone_pos > max_pos:
		zone_pos = max_pos
		_zone_vel = 0.0


func _inside_zone() -> bool:
	return fish_pos >= zone_pos and fish_pos <= zone_pos + zone_size


func _draw() -> void:
	draw_style_box(_frame, Rect2(Vector2.ZERO, size))
	var font := get_theme_default_font()
	var color := UiTheme.CORAL if progress < 0.2 else UiTheme.GOLD
	draw_string(font, Vector2(6, 16), "릴 감기", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiTheme.PAPER)
	draw_string(font, Vector2(40, 16), "%d%%" % floori(progress * 100), HORIZONTAL_ALIGNMENT_RIGHT, 34, 12, color)
	draw_style_box(_rim, Rect2(4, 20, 72, 162))
	for x in [6, 71]:
		for y in [22, 177]:
			draw_rect(Rect2(x, y, 3, 3), UiTheme.INK)
			draw_rect(Rect2(x, y, 2, 2), BRASS)
	_draw_water()
	_draw_target()
	_draw_progress()
	var key_y := 187 if _holding else 185
	draw_style_box(_key_down if _holding else _key_up, Rect2(8, key_y, 64, 21))
	draw_string(font, Vector2(15, key_y + 15), "Space", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiTheme.INK)
	# 누르면 상승, 놓으면 하강하는 조작 방향
	for i in 4:
		var y := key_y + (8 + i if _holding else 12 - i)
		draw_rect(Rect2(60 - i, y, 2 + i * 2, 1), UiTheme.INK)


func _draw_water() -> void:
	draw_rect(WATER.grow(2), UiTheme.INK)
	for band in 6:
		var shade := Color("388ea1").lerp(Color("1e4969"), band / 5.0)
		draw_rect(Rect2(WATER.position + Vector2(0, band * 25), Vector2(WATER.size.x, 25)), shade)
	# 가장자리를 따라 떠오르는 기포
	for i in 9:
		var x := WATER.position.x + (4 if i % 2 == 0 else 33) + (i * 7) % 4
		var y := WATER.position.y + floorf(fposmod(i * 17.0 - _t * (6 + i), WATER.size.y - 4))
		var radius := 3 if i % 3 == 0 else 1
		draw_rect(Rect2(x, y, radius, radius), Color("b7f5f58c"), false, 1.0)


func _draw_target() -> void:
	# 판정과 동일한 위·아래 경계에 맞춰 띠를 그린다.
	var top := roundf(WATER.end.y - (zone_pos + zone_size) * WATER.size.y)
	var bottom := roundf(WATER.end.y - zone_pos * WATER.size.y)
	var zone := Rect2(WATER.position.x, top, WATER.size.x, bottom - top)
	var inside := _inside_zone()
	var edge := Color("e0ffb0") if inside else Color("87dfa9")
	draw_rect(zone, Color("4bc788") if inside else Color("307c68"))
	draw_rect(zone, edge, false, 2.0)
	for x in [zone.position.x, zone.end.x - 4]:
		for y in [top, bottom - 5]:
			draw_rect(Rect2(x, y, 4, 5), edge)
	var center_y := roundf(WATER.end.y - fish_pos * WATER.size.y)
	# 양 끝에서 지느러미가 틀 밖으로 튀어나오지 않게 그림만 안쪽으로 옮긴다.
	var center := Vector2(WATER.get_center().x, clampf(center_y, WATER.position.y + 12, WATER.end.y - 12))
	draw_texture_rect(UiTheme.Icons.get_icon("reel_fish"), Rect2(center - Vector2(16, 16), Vector2(32, 32)), false)
	# 물고기 중심이 잡기 구간에 들어왔는지 양옆의 눈금으로도 표시한다.
	for x in [WATER.position.x, WATER.end.x - 5]:
		draw_rect(Rect2(x, center_y - 1, 5, 2), UiTheme.PAPER if inside else UiTheme.GOLD)


func _draw_progress() -> void:
	draw_rect(GAUGE.grow(2), UiTheme.INK)
	var h := roundf(GAUGE.size.y * progress)
	var fill := Rect2(GAUGE.position.x, GAUGE.end.y - h, GAUGE.size.x, h)
	var color := UiTheme.CORAL if progress < 0.2 else UiTheme.GOLD
	draw_rect(fill, color)
	draw_rect(Rect2(fill.position, Vector2(2, h)), color.lightened(0.45))
	for i in range(1, 10):
		draw_rect(Rect2(GAUGE.position.x, GAUGE.position.y + i * 15, GAUGE.size.x, 1), UiTheme.INK)
	if h > 0:
		draw_rect(Rect2(fill.position, Vector2(GAUGE.size.x, 1)), UiTheme.PAPER)
