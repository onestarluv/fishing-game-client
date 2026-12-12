class_name FishIconView
extends Control
## 물고기 아이콘 하나. 텍스처가 없으면(에셋 복사 전) 도형으로 그린다.
## silhouette = true 면 아직 못 잡은 물고기처럼 검은 실루엣으로 그린다.

var fish: FishData:
	set(v):
		fish = v
		queue_redraw()
var silhouette: bool = false:
	set(v):
		silhouette = v
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(32, 32)


func _draw() -> void:
	if fish == null:
		return
	var col := Color(0.05, 0.05, 0.1, 0.85) if silhouette else fish.tint
	var tex := FishDB.get_icon(fish)
	if tex != null:
		# 정수 배율로 키워 도트가 뭉개지지 않게 한다
		var ts := tex.get_size()
		var scale_i := maxi(1, int(floor(minf(size.x / ts.x, size.y / ts.y))))
		var draw_size := ts * scale_i
		var pos := ((size - draw_size) * 0.5).floor()
		draw_texture_rect(tex, Rect2(pos, draw_size), false, col)
		return
	# 대체 도형: 몸통(타원) + 꼬리(삼각형) + 눈
	var c := size * 0.5
	var r := Vector2(size.x * 0.32, size.y * 0.2)
	var body := PackedVector2Array()
	for i in 16:
		var a := TAU * i / 16.0
		body.append(c + Vector2(cos(a) * r.x, sin(a) * r.y) - Vector2(size.x * 0.06, 0))
	draw_colored_polygon(body, col)
	var tail_x := c.x + r.x - size.x * 0.06
	draw_colored_polygon(PackedVector2Array([
		Vector2(tail_x - 2, c.y), Vector2(tail_x + size.x * 0.16, c.y - r.y), Vector2(tail_x + size.x * 0.16, c.y + r.y)
	]), col.darkened(0.15))
	if not silhouette:
		draw_circle(c + Vector2(-r.x * 0.75, -r.y * 0.2), maxf(1.0, size.x * 0.03), Color.BLACK)
