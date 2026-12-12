class_name ArrowMinigame
extends Control
## 방향키 입력 미니게임. 화면에 뜬 화살표를 차례대로 누른다. 제한 시간 안에 다 누르면 성공.
## 틀리면 시간이 깎이고 칸이 흔들린다. 키: ← ↑ → ↓ 또는 W A S D.
## 화살표 수와 제한 시간은 입질 세기(difficulty)와 낚싯대 단계로 정한다.

signal finished(success: bool)

const KEY_DIR := {KEY_RIGHT: 0, KEY_UP: 1, KEY_LEFT: 2, KEY_DOWN: 3, KEY_D: 0, KEY_W: 1, KEY_A: 2, KEY_S: 3}
const CELL := 26.0
const WRONG_PENALTY := 0.6

var auto_play: bool = false
var sequence: Array[int] = []
var index: int = 0
var time_left: float = 0.0
var time_total: float = 1.0
var mistakes: int = 0

var _active: bool = false
var _shake: float = 0.0
var _flash: float = 0.0
var _auto_t: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	size = Vector2(260, 64)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_rng.randomize()


func start(difficulty: float, rod_level: int) -> void:
	var count := clampi(4 + roundi(difficulty * 4.0), 4, 8)
	sequence.clear()
	for i in count:
		var d := _rng.randi() % 4
		if i > 0 and d == sequence[i - 1] and _rng.randf() < 0.5:
			d = (d + 1 + _rng.randi() % 3) % 4   # 같은 키가 너무 자주 이어지지 않게
		sequence.append(d)
	index = 0
	mistakes = 0
	time_total = count * lerpf(0.95, 0.6, difficulty) + 0.12 * rod_level + 0.6
	time_left = time_total
	_active = true
	_auto_t = 0.0
	visible = true
	queue_redraw()


func stop() -> void:
	_active = false
	visible = false


func is_active() -> bool:
	return _active


## 방향 하나 입력 (키 입력·테스트 공용)
func press(d: int) -> void:
	if not _active:
		return
	if d == sequence[index]:
		index += 1
		Sfx.play("click")
		if index >= sequence.size():
			_end(true)
	else:
		mistakes += 1
		time_left -= WRONG_PENALTY
		_shake = 0.25
		_flash = 0.25
		Sfx.play("wrong")
	queue_redraw()


func _end(ok: bool) -> void:
	_active = false
	visible = false
	finished.emit(ok)


func _process(delta: float) -> void:
	if not _active:
		return
	time_left -= delta
	_shake = maxf(0.0, _shake - delta)
	_flash = maxf(0.0, _flash - delta)
	if auto_play:
		_auto_t += delta
		if _auto_t > 0.16:
			_auto_t = 0.0
			press(sequence[index])
			if not _active:
				return
	if time_left <= 0.0:
		_end(false)
		return
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	if event is InputEventKey and event.pressed and not event.echo and KEY_DIR.has(event.keycode):
		press(KEY_DIR[event.keycode])
		get_viewport().set_input_as_handled()


func _draw() -> void:
	var n := sequence.size()
	var w := n * CELL + 12
	var ox := (size.x - w) * 0.5 + (sin(_shake * 80.0) * 4.0 if _shake > 0.0 else 0.0)
	draw_rect(Rect2(ox, 0, w, 50), Color(0.05, 0.07, 0.12, 0.85))
	draw_rect(Rect2(ox, 0, w, 50), Color(1, 0.3, 0.3, _flash * 2.0) if _flash > 0.0 else Color(0.8, 0.85, 1, 0.5), false, 1.0)
	for i in n:
		var r := Rect2(ox + 6 + i * CELL, 6, CELL - 4, CELL - 4)
		var col := Color(0.35, 0.38, 0.45)
		var arrow_col := Color(0.85, 0.88, 0.95)
		if i < index:
			col = Color(0.25, 0.6, 0.35)
			arrow_col = Color(0.75, 1.0, 0.8)
		elif i == index:
			col = Color(0.85, 0.7, 0.2)
			arrow_col = Color(1, 1, 0.85)
			r = r.grow(1.0)
		draw_rect(r, col)
		_draw_arrow(r.get_center(), sequence[i], arrow_col)
	# 남은 시간
	var t := clampf(time_left / time_total, 0.0, 1.0)
	draw_rect(Rect2(ox + 6, 38, w - 12, 6), Color(0.1, 0.1, 0.12))
	draw_rect(Rect2(ox + 6, 38, (w - 12) * t, 6), Color(1, 0.35, 0.3).lerp(Color(0.45, 0.9, 1.0), t))


func _draw_arrow(c: Vector2, d: int, col: Color) -> void:
	var pts := PackedVector2Array([Vector2(7, 0), Vector2(-1, -7), Vector2(-1, -3), Vector2(-7, -3),
		Vector2(-7, 3), Vector2(-1, 3), Vector2(-1, 7)])
	var ang: float = [0.0, -PI / 2, PI, PI / 2][d]
	var out := PackedVector2Array()
	for p in pts:
		out.append(c + p.rotated(ang))
	draw_colored_polygon(out, col)
