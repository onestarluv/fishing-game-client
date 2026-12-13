class_name PlayerAvatar
extends Node2D
## 맵 위의 플레이어 한 명. 내 캐릭터와 다른 플레이어가 같은 클래스를 쓴다.
## 노드 위치 = 발 위치. dir(0 오른쪽·1 위·2 왼쪽·3 아래), moving, state 만 바꾸면 애니메이션이 따라간다.
##
## state 는 프레즌스 메시지의 "state" 값과 같다:
##   idle(걷기/서 있기), charging, casting, waiting, bite, reeling, caught
## 다른 플레이어는 target_pos 로 받은 위치까지 부드럽게 따라간다.

signal cast_finished

const LOOKS := [   # [걷기 시트, 낚시 시트]
	["res://assets/thirdparty/limezu/characters/farmer_1_walk.png", "res://assets/thirdparty/limezu/fishing/farmer_1_fishing.png"],
	["res://assets/thirdparty/limezu/characters/farmer_2_walk.png", "res://assets/thirdparty/limezu/fishing/farmer_2_fishing.png"],
]
## 같은 시트라도 색을 살짝 달리해 구분한다 (look 번호 = 시트 x 색조)
const TINTS := [Color.WHITE, Color(1.0, 0.86, 0.86), Color(0.86, 0.94, 1.0), Color(0.9, 1.0, 0.86)]
const FRAME := Vector2(48, 64)
const WALK_FEET := Vector2(24, 63)
## 낚시 시트는 방향마다 캐릭터가 그려진 자리가 다르다 (LimeZu 시트를 맞춰 보고 잰 값)
const FISH_FEET: Array[Vector2] = [Vector2(9, 53), Vector2(24, 63), Vector2(39, 53), Vector2(24, 31)]
## 발에서 찌까지 (낚시 시트 대기 프레임 기준)
const BOBBER_OFFSET: Array[Vector2] = [Vector2(34, 7), Vector2(0, -41), Vector2(-35, 7), Vector2(2, 29)]
const FISH_ANIMS := {   # 이름: [시작, 끝, fps, 반복]   (방향 블록 32프레임 안에서)
	"fstand": [0, 0, 1, false],
	"throw": [0, 8, 14, false],
	"fwait": [9, 14, 6, true],
	"freel": [15, 20, 8, true],
	"fbite": [21, 22, 8, true],
	"fcaught": [23, 31, 12, false],
}
const STATE_ANIM := {
	"charging": "fstand", "casting": "throw", "waiting": "fwait",
	"bite": "fbite", "reeling": "freel", "caught": "fcaught",
}
const FOLLOW_SPEED := 140.0

static var _frames_cache: Dictionary = {}  # look -> SpriteFrames (없으면 null)

var player_id: String = ""
var display_name: String = "":
	set(value):
		display_name = value
		if _name_label != null:
			_name_label.text = value
var look: int = 0
var is_local: bool = false
var dir: int = 3
var moving: bool = false
var state: String = "idle"
var power: float = -1.0                    # 0~1 이면 힘 막대를 그린다
var target_pos: Vector2 = Vector2.INF      # 다른 플레이어: 서버가 알려 준 위치
var net_moving: bool = false               # 다른 플레이어: 서버가 알려 준 "걷는 중"

var _sprite: AnimatedSprite2D
var _name_label: Label
var _alert_on: bool = false
var _popup: FishIconView
var _popup_t: float = -1.0
var _ripple_t: float = -1.0
var _time: float = 0.0
var _anim: String = ""


func setup(id: String, p_name: String, p_look: int, local: bool) -> void:
	player_id = id
	display_name = p_name
	look = p_look
	is_local = local


func _ready() -> void:
	_sprite = AnimatedSprite2D.new()
	_sprite.centered = false
	_sprite.modulate = TINTS[(look / LOOKS.size()) % TINTS.size()]
	var frames := _get_frames(look % LOOKS.size())
	if frames != null:
		_sprite.sprite_frames = frames
		_sprite.animation_finished.connect(_on_anim_finished)
	add_child(_sprite)

	_name_label = Label.new()
	_name_label.text = display_name
	_name_label.add_theme_font_size_override("font_size", 12)
	_name_label.add_theme_color_override("font_color", Color(1, 0.92, 0.4) if is_local else Color.WHITE)
	_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_name_label.add_theme_constant_override("outline_size", 3)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.size = Vector2(140, 14)
	_name_label.position = Vector2(-70, -38)
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_name_label)

	_popup = FishIconView.new()
	_popup.custom_minimum_size = Vector2(16, 16)
	_popup.size = Vector2(16, 16)
	_popup.visible = false
	add_child(_popup)

	_refresh_anim()


static func _get_frames(sheet_index: int) -> SpriteFrames:
	if _frames_cache.has(sheet_index):
		return _frames_cache[sheet_index]
	var sf: SpriteFrames = null
	var paths: Array = LOOKS[sheet_index]
	if ResourceLoader.exists(paths[0]) and ResourceLoader.exists(paths[1]):
		var walk: Texture2D = load(paths[0])
		var fish: Texture2D = load(paths[1])
		sf = SpriteFrames.new()
		for d in 4:
			# 걷기 시트: 1줄 = 대기, 2줄 = 걷기, 방향마다 6프레임
			_add_anim(sf, "idle_%d" % d, walk, 1, d * 6, d * 6 + 5, 6, true)
			_add_anim(sf, "walk_%d" % d, walk, 2, d * 6, d * 6 + 5, 10, true)
			for a in FISH_ANIMS:
				var spec: Array = FISH_ANIMS[a]
				_add_anim(sf, "%s_%d" % [a, d], fish, 0, d * 32 + spec[0], d * 32 + spec[1], spec[2], spec[3])
		sf.remove_animation("default")
	_frames_cache[sheet_index] = sf
	return sf


static func _add_anim(sf: SpriteFrames, anim: String, sheet: Texture2D, row: int, first: int, last: int, fps: float, loop: bool) -> void:
	sf.add_animation(anim)
	sf.set_animation_speed(anim, fps)
	sf.set_animation_loop(anim, loop)
	for i in range(first, last + 1):
		var t := AtlasTexture.new()
		t.atlas = sheet
		t.region = Rect2(Vector2(i * FRAME.x, row * FRAME.y), FRAME)
		sf.add_frame(anim, t)


func bobber_local() -> Vector2:
	return BOBBER_OFFSET[dir]


func is_fishing() -> bool:
	return STATE_ANIM.has(state)


func set_state(s: String) -> void:
	state = s
	if _sprite == null:
		return
	_alert_on = s == "bite"
	if s != "charging":
		power = -1.0
	_ripple_t = 0.0 if s in ["waiting", "bite", "reeling"] else -1.0
	_anim = ""
	_refresh_anim()
	if s == "casting" and _sprite.sprite_frames == null:
		# 시트가 없으면 던지기 애니메이션 대신 바로 끝낸다
		_on_anim_finished.call_deferred()
	queue_redraw()


func set_dir(d: int) -> void:
	if d >= 0 and d < 4 and d != dir:
		dir = d
		_refresh_anim()


func set_moving(m: bool) -> void:
	if m != moving:
		moving = m
		_refresh_anim()


func _refresh_anim() -> void:
	if _sprite == null:
		return
	var base: String = STATE_ANIM.get(state, "walk" if moving else "idle")
	var anim := "%s_%d" % [base, dir]
	var fishing := STATE_ANIM.has(state)
	_sprite.position = -(FISH_FEET[dir] if fishing else WALK_FEET)
	if anim == _anim:
		return
	_anim = anim
	if _sprite.sprite_frames != null:
		_sprite.play(anim)


## 잡은 물고기를 머리 위로 띄워 보여 준다 (다른 플레이어 것도)
func show_catch(f: FishData) -> void:
	_popup.fish = f
	_popup.visible = true
	_popup_t = 0.0


func _on_anim_finished() -> void:
	if state == "casting":
		cast_finished.emit()


func _process(delta: float) -> void:
	_time += delta
	if not is_local and target_pos != Vector2.INF:
		var dist := position.distance_to(target_pos)
		if dist > 64.0:
			position = target_pos          # 너무 멀면 순간이동 (재접속·끊김)
		elif dist > 0.1:
			position = position.move_toward(target_pos, maxf(FOLLOW_SPEED, dist * 6.0) * delta)
		set_moving(net_moving or dist > 1.5)
	if _popup_t >= 0.0:
		_popup_t += delta
		_popup.position = Vector2(-8, -54 - _popup_t * 12.0)
		_popup.modulate.a = clampf(2.5 - _popup_t, 0.0, 1.0)
		if _popup_t > 2.5:
			_popup_t = -1.0
			_popup.visible = false
	if _ripple_t >= 0.0:
		_ripple_t = fmod(_ripple_t + delta, 1.2)
	queue_redraw()


func _draw() -> void:
	var bob := bobber_local()
	if _sprite != null and _sprite.sprite_frames == null:
		_draw_fallback(bob)
	if _ripple_t >= 0.0:
		var rr := 2.0 + _ripple_t * 10.0
		draw_arc(bob + Vector2(0, 1), rr, 0, TAU, 20, Color(1, 1, 1, maxf(0.0, 0.7 - _ripple_t * 0.6)), 1.0)
	if state == "bite":
		draw_arc(bob + Vector2(0, 1), 4.0 + sin(_time * 25.0) * 1.5, 0, TAU, 16, Color(1, 1, 0.6, 0.9), 1.0)
	if _alert_on:
		# 입질! 말풍선
		var o := Vector2(4, -56 + sin(_time * 30.0) * 1.5)
		draw_rect(Rect2(o + Vector2(-1, -1), Vector2(12, 16)), Color(0.15, 0.1, 0.08))
		draw_rect(Rect2(o, Vector2(10, 14)), Color(1, 0.97, 0.85))
		draw_colored_polygon(PackedVector2Array([o + Vector2(1, 14), o + Vector2(5, 14), o + Vector2(0, 18)]), Color(1, 0.97, 0.85))
		draw_rect(Rect2(o + Vector2(4, 2), Vector2(2, 7)), Color(0.9, 0.15, 0.1))
		draw_rect(Rect2(o + Vector2(4, 10), Vector2(2, 2)), Color(0.9, 0.15, 0.1))
	if is_local:
		# 내 캐릭터 표시: 발밑 화살표
		draw_colored_polygon(PackedVector2Array([Vector2(-3, 3), Vector2(3, 3), Vector2(0, 6)]), Color(1, 0.92, 0.4))
	if power >= 0.0:
		draw_rect(Rect2(-14, -44, 28, 4), Color(0.1, 0.08, 0.06))
		draw_rect(Rect2(-13, -43, 26 * power, 2), Color(1.0, 0.4, 0.3).lerp(Color(0.5, 1.0, 0.4), power))


## 시트가 없을 때(에셋 복사 전) 쓰는 대체 그림
func _draw_fallback(bob: Vector2) -> void:
	draw_rect(Rect2(-5, -16, 10, 14), TINTS[look % TINTS.size()] * Color(0.4, 0.55, 0.9))
	draw_circle(Vector2(0, -20), 5, Color(1, 0.85, 0.7))
	if is_fishing() and state != "charging":
		draw_line(Vector2(0, -10), bob, Color(1, 1, 1, 0.8), 1.0)
		draw_circle(bob, 2, Color(1, 0.2, 0.2))
