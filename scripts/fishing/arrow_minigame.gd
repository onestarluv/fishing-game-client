class_name ArrowMinigame
extends Control
## 방향키 입력 미니게임. 화면에 뜬 화살표를 차례대로 누른다. 제한 시간 안에 다 누르면 성공.
## 틀리면 시간이 깎이고 칸이 흔들린다. 키: ← ↑ → ↓ 또는 W A S D.
## 화살표 수와 제한 시간은 입질 세기(difficulty)와 낚싯대 단계로 정한다.

signal finished(success: bool)

const KEY_DIR := {KEY_RIGHT: 0, KEY_UP: 1, KEY_LEFT: 2, KEY_DOWN: 3, KEY_D: 0, KEY_W: 1, KEY_A: 2, KEY_S: 3}
const CELL := 34
const WRONG_PENALTY := 0.6

var auto_play: bool = false
var sequence: Array[int] = []
var index: int = 0
var time_left: float = 0.0
var time_total: float = 1.0
var mistakes: int = 0

var _active: bool = false
var _shake: float = 0.0
var _penalty_left := 0.0
var _panel := UiTheme.frame(UiTheme.DEEP)
var _waiting_key := UiTheme.frame(UiTheme.PAPER)
var _current_key := UiTheme.frame(UiTheme.GOLD)
var _done_key := UiTheme.frame(Color("336561"))
var _wrong_key := UiTheme.frame(UiTheme.CORAL)
var _auto_t: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	size = Vector2(320, 78)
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
	_shake = 0.0
	_penalty_left = 0.0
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
		_shake = 0.0
		index += 1
		Sfx.play("click")
		if index >= sequence.size():
			_end(true)
	else:
		mistakes += 1
		time_left -= WRONG_PENALTY
		_shake = 0.25
		_penalty_left = 0.5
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
	_penalty_left = maxf(0.0, _penalty_left - delta)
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
	var w := sequence.size() * CELL + 16
	var x := (size.x - w) * 0.5
	var font := get_theme_default_font()
	var warning := time_left <= 1.5 or _penalty_left > 0.0
	var color := UiTheme.CORAL if warning else UiTheme.FOAM
	draw_style_box(_panel, Rect2(x, 0, w, size.y))
	draw_string(font, Vector2(x + 10, 17), "방향 입력  %d/%d" % [index, sequence.size()], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiTheme.PAPER)
	var timer := "-%.1f초" % WRONG_PENALTY if _penalty_left > 0.0 else "%.1f초" % time_left
	draw_string(font, Vector2(x + w - 62, 17), timer, HORIZONTAL_ALIGNMENT_RIGHT, 52, 12, color)
	for i in sequence.size():
		var r := Rect2(x + 10 + i * CELL, 27, 30, 30)
		if i < index:
			draw_style_box(_done_key, r)
			_draw_check(r.get_center())
			continue
		if i == index:
			r.position.y -= 3
			r.position.x += roundf(sin(_shake * 80.0) * 3.0)
			draw_style_box(_wrong_key if _shake > 0 else _current_key, r.grow(1))
		else:
			draw_style_box(_waiting_key, r)
		_draw_arrow(r.get_center() - Vector2(0, 1), sequence[i])
	var rail := Rect2(x + 10, 64, w - 20, 5)
	draw_rect(rail.grow(1), UiTheme.INK.darkened(0.4))
	rail.size.x = roundf(rail.size.x * clampf(time_left / time_total, 0.0, 1.0))
	draw_rect(rail, color)
	draw_rect(Rect2(rail.position, Vector2(rail.size.x, 1)), color.lightened(0.45))


func _draw_check(center: Vector2) -> void:
	for i in 4:
		draw_rect(Rect2(center + Vector2(-8 + i * 2, -2 + i * 2), Vector2(4, 4)), UiTheme.FOAM)
	for i in 5:
		draw_rect(Rect2(center + Vector2(-2 + i * 2, 4 - i * 2), Vector2(4, 4)), UiTheme.FOAM)


func _draw_arrow(center: Vector2, d: int) -> void:
	draw_set_transform(center, -d * PI * 0.5)
	draw_rect(Rect2(-8, -2, 16, 4), UiTheme.INK)
	for i in 4:
		for side in [-1, 1]:
			draw_rect(Rect2(4 - i * 2, side * i * 2 - 2, 4, 4), UiTheme.INK)
	draw_set_transform(Vector2.ZERO)
