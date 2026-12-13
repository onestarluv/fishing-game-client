class_name AvatarPreview
extends Control
## 캐릭터 외형 미리보기. PlayerAvatar 와 같은 시트·색조를 정수 배율로 그린다.
##   portrait = true  얼굴·상반신만 잘라 작게 (랭킹 목록)
##   animate  = true  대기 애니메이션 재생 (캐릭터 선택)

## 48x64 걷기 프레임 안에서 캐릭터가 그려진 곳 (시트를 재 보면 x 16~31, y 40~63. 걷기 흔들림 1px 여유)
const BODY := Rect2(16, 39, 16, 25)
const FACE := Rect2(16, 40, 16, 13)      # 모자·얼굴

var look: int = 0:
	set(v):
		look = posmod(v, PlayerAvatar.LOOK_COUNT)
		_frames = PlayerAvatar.look_frames(look)
		queue_redraw()
var dir: int = 3:
	set(v):
		dir = clampi(v, 0, 3)
		queue_redraw()
var portrait: bool = false
var animate: bool = true
var walking: bool = false

var _frames: SpriteFrames
var _t: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frames = PlayerAvatar.look_frames(0)


func _process(delta: float) -> void:
	if animate and is_visible_in_tree():
		_t += delta
		queue_redraw()


func _draw() -> void:
	var region := FACE if portrait else BODY
	var scale_i := maxi(1, int(floor(minf(size.x / region.size.x, size.y / region.size.y))))
	var draw_size := region.size * scale_i
	var origin := ((size - draw_size) * 0.5).floor()
	if portrait:
		draw_rect(Rect2(Vector2.ZERO, size), Color(UiTheme.INK, 0.55))
	var anim := "%s_%d" % ["walk" if walking else "idle", dir]
	if _frames == null or not _frames.has_animation(anim):
		_draw_fallback(origin, draw_size)
		return
	var count := _frames.get_frame_count(anim)
	var fps := _frames.get_animation_speed(anim)
	var frame := int(_t * fps) % count if animate else 0
	var tex: AtlasTexture = _frames.get_frame_texture(anim, frame)
	var sub := Rect2(tex.region.position + region.position, region.size)
	draw_texture_rect_region(tex.atlas, Rect2(origin, draw_size), sub, PlayerAvatar.look_tint(look))


func _draw_fallback(origin: Vector2, draw_size: Vector2) -> void:
	# 에셋 복사 전: 색만 다른 도형
	var s := draw_size.x / 16.0
	var body_color := PlayerAvatar.look_tint(look) * (Color(0.4, 0.55, 0.9) if look % 2 == 0 else Color(0.9, 0.5, 0.4))
	var bob := floorf(sin(_t * 4.0) * 1.0) * s if animate else 0.0
	if portrait:
		draw_circle(origin + Vector2(8, 9) * s, 5 * s, Color(1, 0.85, 0.7))
		draw_rect(Rect2(origin + Vector2(3, 3) * s, Vector2(10, 3) * s), body_color.darkened(0.3))
		return
	draw_rect(Rect2(origin + Vector2(3, 16 + bob / s) * s, Vector2(10, 16) * s), body_color)
	draw_circle(origin + Vector2(8, 10 + bob / s) * s, 6 * s, Color(1, 0.85, 0.7))
