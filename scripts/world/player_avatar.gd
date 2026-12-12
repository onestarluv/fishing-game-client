class_name PlayerAvatar
extends Node2D
## 선착장 위의 플레이어 한 명. 내 캐릭터와 다른 플레이어가 같은 클래스를 쓴다.
## 노드 위치 = 발 위치. 상태 이름(state)만 바꾸면 애니메이션·말풍선·찌 물결이 따라간다.
##
## 상태 이름은 프레즌스 메시지의 "state" 값과 같다:
##   idle, charging, casting, waiting, bite, reeling, caught

signal cast_finished

const SHEETS := [
	"res://assets/thirdparty/limezu/fishing/farmer_1_fishing.png",
	"res://assets/thirdparty/limezu/fishing/farmer_2_fishing.png",
]
## 같은 시트라도 색을 살짝 달리해 구분한다 (look 번호 = 시트 x 색조)
const TINTS := [Color.WHITE, Color(1.0, 0.86, 0.86), Color(0.86, 0.94, 1.0), Color(0.9, 1.0, 0.86)]
const FRAME_SIZE := Vector2(48, 64)
const DOWN_BLOCK := 3 * 32                 # LimeZu 낚시 시트: 방향 블록 32프레임씩, 아래 방향은 4번째
const FEET_IN_FRAME := Vector2(24, 31)
const BOBBER_IN_FRAME := Vector2(26, 59)
const ANIMS := {                           # [시작, 끝, fps, 반복]
	"stand": [0, 0, 1, false],
	"throw": [0, 8, 14, false],
	"idle": [9, 14, 6, true],
	"idle2": [15, 20, 8, true],
	"bite": [21, 22, 8, true],
	"caught": [23, 31, 12, false],
}
const STATE_ANIM := {
	"idle": "stand", "charging": "stand", "casting": "throw", "waiting": "idle",
	"bite": "bite", "reeling": "idle2", "caught": "caught",
}

static var _frames_cache: Dictionary = {}  # 시트 경로 -> SpriteFrames (없으면 null)

var player_id: String = ""
var display_name: String = ""
var look: int = 0
var is_local: bool = false
var spot: int = -1
var state: String = "idle"
var power: float = -1.0                    # 0~1 이면 힘 막대를 그린다

var _sprite: AnimatedSprite2D
var _name_label: Label
var _alert: Label
var _popup: FishIconView
var _popup_t: float = -1.0
var _ripple_t: float = -1.0
var _time: float = 0.0


func setup(id: String, p_name: String, p_look: int, local: bool) -> void:
	player_id = id
	display_name = p_name
	look = p_look
	is_local = local


func _ready() -> void:
	_sprite = AnimatedSprite2D.new()
	_sprite.centered = false
	_sprite.position = -FEET_IN_FRAME
	_sprite.modulate = TINTS[(look / SHEETS.size()) % TINTS.size()]
	var frames := _get_frames(SHEETS[look % SHEETS.size()])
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
	_name_label.size = Vector2(90, 14)
	_name_label.position = Vector2(-45, -40)
	add_child(_name_label)

	_alert = Label.new()
	_alert.text = "!"
	_alert.add_theme_font_size_override("font_size", 24)
	_alert.add_theme_color_override("font_color", Color(1, 0.9, 0.2))
	_alert.add_theme_color_override("font_outline_color", Color.BLACK)
	_alert.add_theme_constant_override("outline_size", 4)
	_alert.position = Vector2(8, -52)
	_alert.visible = false
	add_child(_alert)

	_popup = FishIconView.new()
	_popup.custom_minimum_size = Vector2(16, 16)
	_popup.size = Vector2(16, 16)
	_popup.visible = false
	add_child(_popup)

	set_state(state)


static func _get_frames(path: String) -> SpriteFrames:
	if _frames_cache.has(path):
		return _frames_cache[path]
	var sf: SpriteFrames = null
	if ResourceLoader.exists(path):
		var sheet: Texture2D = load(path)
		sf = SpriteFrames.new()
		for anim_name in ANIMS:
			var a: Array = ANIMS[anim_name]
			sf.add_animation(anim_name)
			sf.set_animation_speed(anim_name, a[2])
			sf.set_animation_loop(anim_name, a[3])
			for i in range(a[0], a[1] + 1):
				var t := AtlasTexture.new()
				t.atlas = sheet
				t.region = Rect2(Vector2((DOWN_BLOCK + i) * FRAME_SIZE.x, 0), FRAME_SIZE)
				sf.add_frame(anim_name, t)
		sf.remove_animation("default")
	_frames_cache[path] = sf
	return sf


func bobber_local() -> Vector2:
	return BOBBER_IN_FRAME - FEET_IN_FRAME


func set_state(s: String) -> void:
	state = s
	if _sprite == null:
		return
	_alert.visible = s == "bite"
	if s != "charging":
		power = -1.0
	_ripple_t = 0.0 if s in ["waiting", "bite", "reeling"] else -1.0
	var anim: String = STATE_ANIM.get(s, "stand")
	if _sprite.sprite_frames != null:
		_sprite.play(anim)
	elif s == "casting":
		# 시트가 없으면 던지기 애니메이션 대신 바로 끝낸다
		_on_anim_finished.call_deferred()
	queue_redraw()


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
	if _alert.visible:
		_alert.position.y = -52 + sin(_time * 30.0) * 2.0
	if _popup_t >= 0.0:
		_popup_t += delta
		_popup.position = Vector2(-8, -56 - _popup_t * 12.0)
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
	if is_local:
		# 내 캐릭터 표시: 발밑 화살표
		draw_colored_polygon(PackedVector2Array([Vector2(-3, 4), Vector2(3, 4), Vector2(0, 7)]), Color(1, 0.92, 0.4))
	if power >= 0.0:
		draw_rect(Rect2(-14, -46, 28, 4), Color(0.1, 0.08, 0.06))
		draw_rect(Rect2(-13, -45, 26 * power, 2), Color(1.0, 0.4, 0.3).lerp(Color(0.5, 1.0, 0.4), power))


## 시트가 없을 때(에셋 복사 전) 쓰는 대체 그림
func _draw_fallback(bob: Vector2) -> void:
	draw_rect(Rect2(-5, -16, 10, 14), TINTS[look % TINTS.size()] * Color(0.4, 0.55, 0.9))
	draw_circle(Vector2(0, -20), 5, Color(1, 0.85, 0.7))
	if state in ["waiting", "bite", "reeling", "caught"]:
		draw_line(Vector2(4, -10), bob, Color(1, 1, 1, 0.8), 1.0)
		draw_circle(bob, 2, Color(1, 0.2, 0.2))
