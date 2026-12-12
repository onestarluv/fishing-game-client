class_name ReelMinigame
extends Control
## 릴링 미니게임. 세로 막대 안에서 움직이는 물고기를 "잡기 구간"으로 따라간다.
##
## - Space(또는 마우스 왼쪽)를 누르고 있으면 구간이 올라가고, 떼면 내려간다.
## - 구간 안에 물고기가 있으면 진행도가 차고, 벗어나면 줄어든다.
## - 진행도 100% = 성공, 0% = 실패(줄이 끊어짐).

signal finished(success: bool)

const BAR_SIZE := Vector2(18, 150)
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


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = BAR_SIZE + Vector2(26, 8)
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
	var inside := fish_pos >= zone_pos and fish_pos <= zone_pos + zone_size
	if inside:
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
	var holding := Input.is_key_pressed(KEY_SPACE) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if auto_play:
		holding = fish_pos > zone_pos + zone_size * 0.5
	_zone_vel += (2.6 if holding else -2.2) * delta
	_zone_vel = clampf(_zone_vel, -1.2, 1.2)
	zone_pos += _zone_vel * delta
	var max_pos := 1.0 - zone_size
	if zone_pos < 0.0:
		zone_pos = 0.0
		_zone_vel = absf(_zone_vel) * 0.3   # 바닥에서 살짝 튕긴다
	elif zone_pos > max_pos:
		zone_pos = max_pos
		_zone_vel = 0.0


func _draw() -> void:
	var o := Vector2(4, 4)
	var h := BAR_SIZE.y
	# 막대 배경
	draw_rect(Rect2(o - Vector2(2, 2), BAR_SIZE + Vector2(4, 4)), Color(0.1, 0.08, 0.06))
	draw_rect(Rect2(o, BAR_SIZE), Color(0.16, 0.32, 0.5))
	# 잡기 구간
	var zy := o.y + h * (1.0 - zone_pos - zone_size)
	var inside := fish_pos >= zone_pos and fish_pos <= zone_pos + zone_size
	draw_rect(Rect2(o.x, zy, BAR_SIZE.x, h * zone_size), Color(0.45, 0.9, 0.45, 0.85 if inside else 0.55))
	# 물고기
	var fy := o.y + h * (1.0 - fish_pos)
	var fc := Vector2(o.x + BAR_SIZE.x * 0.5, fy)
	draw_colored_polygon(PackedVector2Array([fc + Vector2(-6, 0), fc + Vector2(0, -4), fc + Vector2(5, 0), fc + Vector2(0, 4)]), Color(1, 0.75, 0.3))
	draw_colored_polygon(PackedVector2Array([fc + Vector2(4, 0), fc + Vector2(8, -3), fc + Vector2(8, 3)]), Color(1, 0.6, 0.2))
	# 진행도 막대
	var px := o.x + BAR_SIZE.x + 6
	draw_rect(Rect2(px - 1, o.y - 1, 8, h + 2), Color(0.1, 0.08, 0.06))
	var pc := Color(1.0, 0.35, 0.3).lerp(Color(0.5, 1.0, 0.4), progress)
	draw_rect(Rect2(px, o.y + h * (1.0 - progress), 6, h * progress), pc)
