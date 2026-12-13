class_name Npc
extends Node2D
## 마을 NPC. 노드 위치 = 발 위치. 말을 걸 수 있을 만큼 가까우면 말풍선 표시가 뜬다.
## 역할(role)에 따라 world_scene 이 할 일을 정한다: merchant 판매 · curator 도감 등록 · rodshop 강화 · keeper 안내.
## 그림: LimeZu Modern Interiors 기본 캐릭터 시트 (16x32 프레임, 1줄 = 대기 애니메이션, 방향마다 6프레임)

const SPRITE_DIR := "res://assets/thirdparty/limezu/characters/"
const FRAME := Vector2(16, 32)
const FEET := Vector2(8, 31)

var npc_id: String = ""
var role: String = ""
var display_name: String = ""
var _label: Label
var lines: Array = []
var dir: int = 3
var highlighted: bool = false:
	set(v):
		if v != highlighted:
			highlighted = v
			queue_redraw()

var _sprite: AnimatedSprite2D
var _sprite_key: String = ""
var _time: float = 0.0


func setup(def: Dictionary) -> void:
	npc_id = str(def.get("id", ""))
	role = str(def.get("role", ""))
	display_name = str(def.get("name", "주민"))
	lines = def.get("lines", [])
	dir = int(def.get("dir", 3))
	_sprite_key = str(def.get("sprite", ""))
	position = WorldMap.cell_center(Vector2i(int(def["at"][0]), int(def["at"][1])))


func _ready() -> void:
	_sprite = AnimatedSprite2D.new()
	_sprite.centered = false
	_sprite.position = -FEET
	var path := SPRITE_DIR + _sprite_key + ".png"
	if ResourceLoader.exists(path):
		var sheet: Texture2D = load(path)
		var sf := SpriteFrames.new()
		for d in 4:
			var anim := "idle_%d" % d
			sf.add_animation(anim)
			sf.set_animation_speed(anim, 5)
			for i in 6:
				var t := AtlasTexture.new()
				t.atlas = sheet
				t.region = Rect2(Vector2((d * 6 + i) * FRAME.x, FRAME.y), FRAME)
				sf.add_frame(anim, t)
		sf.remove_animation("default")
		_sprite.sprite_frames = sf
		_sprite.play("idle_%d" % dir)
	add_child(_sprite)

	var label := Label.new()
	label.z_index = 2
	label.text = display_name
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(0.6, 1.0, 0.7))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 3)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size = Vector2(120, 14)
	label.position = Vector2(-60, -40)
	_label = label
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)


func face(d: int) -> void:
	dir = d
	if _sprite != null and _sprite.sprite_frames != null:
		_sprite.play("idle_%d" % dir)


## p 쪽을 바라본다
func face_towards(p: Vector2) -> void:
	var v := p - position
	if absf(v.x) > absf(v.y):
		face(0 if v.x > 0 else 2)
	else:
		face(3 if v.y > 0 else 1)


func _process(delta: float) -> void:
	_time += delta
	if highlighted:
		queue_redraw()


func _draw() -> void:
	if _sprite != null and _sprite.sprite_frames == null:
		draw_rect(Rect2(-5, -18, 10, 16), Color(0.3, 0.6, 0.4))
		draw_circle(Vector2(0, -22), 5, Color(1, 0.85, 0.7))
	if highlighted:
		# 말풍선
		var y := -50.0 + sin(_time * 4.0) * 1.5
		draw_rect(Rect2(-8, y, 16, 10), Color(1, 1, 1, 0.95))
		draw_colored_polygon(PackedVector2Array([Vector2(-2, y + 10), Vector2(3, y + 10), Vector2(0, y + 13)]), Color(1, 1, 1, 0.95))
		for i in 3:
			draw_rect(Rect2(-5 + i * 4, y + 4, 2, 2), Color(0.2, 0.2, 0.25))


## 이름표가 차지하는 맵 좌표 영역 (플레이어 이름표가 피해 간다)
func name_rect() -> Rect2:
	if _label == null:
		return Rect2(position, Vector2.ZERO)
	var font := _label.get_theme_font("font")
	var w := font.get_string_size(display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 6.0 if font != null else display_name.length() * 8.0
	return Rect2(position + Vector2(-w * 0.5, _label.position.y), Vector2(w, 13))
