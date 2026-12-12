class_name WorldMap
extends Node2D
## 걸어 다니는 항구 맵.
## 하는 일: 바닥 타일·선착장·소품 그리기, 지나갈 수 있는 칸 판정, 낚시 가능 판정, 길찾기(봇), 구역 이름, 미니맵 그림.
##
## 데이터
##   data/world.json        타일 시트·바닥 타일·소품 정의
##   data/maps/<id>.json    바닥 글자 지도·선착장·소품·NPC·구역 (tools/gen_map.py 가 만든다)
## 바닥 글자: , 풀  : 흙길  . 모래  ~ 바다.
## 바다에 닿은 모래 칸(물가)은 절반이 물로 그려지므로 지나갈 수 없다. 선착장 칸은 바닥과 상관없이 지나갈 수 있다.

const TILE := 16
const WORLD_PATH := "res://data/world.json"
const MAP_DIR := "res://data/maps/"
## 방향 번호는 LimeZu 캐릭터 시트 순서를 따른다: 0 오른쪽, 1 위, 2 왼쪽, 3 아래
const DIR_VEC: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 1)]
const FEET_HALF := Vector2(5, 4)          # 발 충돌 상자 (가로 반폭, 세로 높이)

var map_id: String = ""
var map_name: String = ""
var width: int = 0
var height: int = 0
var spawn_px: Vector2 = Vector2.ZERO
var npc_defs: Array = []
var zones: Array = []
var fishing_spots: Array = []             # [{cell: Vector2i, pos: Vector2, dir: int}]
var lamp_px: Vector2 = Vector2.INF        # 등대 불빛 위치 (월드 좌표)
var astar: AStarGrid2D

var _rows: PackedStringArray = []
var _pier: PackedByteArray = []
var _blocked: PackedByteArray = []        # 소품·NPC 가 막는 칸
var _def: Dictionary = {}
var _map: Dictionary = {}
var _textures: Dictionary = {}
var _ground: TileMapLayer
var _planks: TileMapLayer
var _fx: Node2D
var _beam: Node2D
var _time: float = 0.0


func load_map(id: String = "harbor") -> bool:
	_def = _read_json(WORLD_PATH)
	_map = _read_json(MAP_DIR + id + ".json")
	if _def.is_empty() or _map.is_empty():
		push_error("맵 데이터를 읽지 못했습니다: %s" % id)
		return false
	map_id = id
	map_name = str(_map.get("name", id))
	width = int(_map["width"])
	height = int(_map["height"])
	_rows = PackedStringArray(_map["tiles"])
	_pier.resize(width * height)
	_pier.fill(0)
	_blocked.resize(width * height)
	_blocked.fill(0)
	for r in _map.get("piers", []):
		for y in range(int(r[1]), int(r[1]) + int(r[3])):
			for x in range(int(r[0]), int(r[0]) + int(r[2])):
				if _in_bounds(Vector2i(x, y)):
					_pier[y * width + x] = 1
	for p in _map.get("props", []):
		var preset: Dictionary = _def["presets"].get(p["preset"], {})
		for s in preset.get("solid", []):
			for y in range(int(s[1]), int(s[1]) + int(s[3])):
				for x in range(int(s[0]), int(s[0]) + int(s[2])):
					_block(Vector2i(int(p["at"][0]) + x, int(p["at"][1]) + y))
	npc_defs = _map.get("npcs", [])
	for n in npc_defs:
		_block(Vector2i(int(n["at"][0]), int(n["at"][1])))
	zones = _map.get("zones", [])
	var sp: Array = _map.get("spawn", [width / 2, height / 2])
	spawn_px = cell_center(Vector2i(int(sp[0]), int(sp[1])))
	_build_astar()
	_find_fishing_spots()
	return true


## 그래픽을 만든다. 소품은 캐릭터와 같은 y 정렬 층(actor_layer)에 넣어야 앞뒤가 맞는다.
func build(actor_layer: Node2D) -> void:
	for sheet_id in _def.get("sheets", {}):
		var path: String = _def["sheets"][sheet_id]
		if ResourceLoader.exists(path):
			_textures[sheet_id] = load(path)
	var tileset := TileSet.new()
	tileset.tile_size = Vector2i(TILE, TILE)
	var sources := {}
	for sheet_id in _textures:
		var atlas := TileSetAtlasSource.new()
		atlas.texture = _textures[sheet_id]
		atlas.texture_region_size = Vector2i(TILE, TILE)
		sources[sheet_id] = tileset.add_source(atlas)

	_ground = TileMapLayer.new()
	_ground.tile_set = tileset
	add_child(_ground)
	_fx = Node2D.new()                    # 선착장 그림자·기둥, 물결 반짝임
	_fx.draw.connect(_draw_fx)
	add_child(_fx)
	_planks = TileMapLayer.new()
	_planks.tile_set = tileset
	add_child(_planks)

	for y in height:
		for x in width:
			var c := Vector2i(x, y)
			var g := _ground_tile(c)
			_set_tile(_ground, tileset, sources, c, g[0], g[1])
			if is_pier(c):
				var planks: Array = _def["ground"]["pier"]["tiles"]
				var t: Array = planks[(x + y * 3) % planks.size()]
				_set_tile(_planks, tileset, sources, c, _def["ground"]["pier"]["sheet"], Vector2i(t[0], t[1]))

	for p in _map.get("props", []):
		var spr := _make_prop(p)
		if spr != null:
			actor_layer.add_child(spr)

	if lamp_px != Vector2.INF:
		_beam = Node2D.new()
		_beam.z_index = 50
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_beam.material = mat
		_beam.draw.connect(_draw_beam)
		add_child(_beam)
	set_process(true)


func _process(delta: float) -> void:
	_time += delta
	if _fx != null:
		_fx.queue_redraw()
	if _beam != null:
		_beam.queue_redraw()


# --- 칸 질의 ----------------------------------------------------------------

static func to_cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))


static func cell_center(c: Vector2i) -> Vector2:
	return Vector2(c.x * TILE + TILE * 0.5, c.y * TILE + TILE * 0.5 + 2)


func size_px() -> Vector2:
	return Vector2(width * TILE, height * TILE)


func tile_char(c: Vector2i) -> String:
	if not _in_bounds(c):
		return "~"
	return _rows[c.y][c.x]


func is_pier(c: Vector2i) -> bool:
	return _in_bounds(c) and _pier[c.y * width + c.x] == 1


## 바다에 맞닿은(상하좌우) 모래 칸 = 물가
func is_shore(c: Vector2i) -> bool:
	if tile_char(c) != ".":
		return false
	for d in DIR_VEC:
		if tile_char(c + d) == "~":
			return true
	return false


## 찌가 떨어질 수 있는 칸 (바다·물가, 선착장 제외)
func is_water_like(c: Vector2i) -> bool:
	if not _in_bounds(c) or is_pier(c):
		return false
	return tile_char(c) == "~" or is_shore(c)


func is_walkable_cell(c: Vector2i) -> bool:
	if not _in_bounds(c) or _blocked[c.y * width + c.x] == 1:
		return false
	if is_pier(c):
		return true
	var ch := tile_char(c)
	if ch == "~" or ch == " ":
		return false
	return not is_shore(c)


## 발 위치 p 에 서 있을 수 있는가 (발 상자의 네 귀퉁이 검사)
func is_walkable_px(p: Vector2) -> bool:
	for off in [Vector2(-FEET_HALF.x, -FEET_HALF.y), Vector2(FEET_HALF.x, -FEET_HALF.y),
			Vector2(-FEET_HALF.x, 0), Vector2(FEET_HALF.x, 0)]:
		if not is_walkable_cell(to_cell(p + off)):
			return false
	return true


## 발 위치 feet 에서 dir 쪽으로 던질 수 있는가: 바로 앞이 물(지나갈 수 없는 물가)이고 찌 자리도 물이어야 한다.
func can_fish(feet: Vector2, dir: int) -> bool:
	var front := to_cell(feet) + DIR_VEC[dir]
	if is_walkable_cell(front) or not is_water_like(front):
		return false
	return is_water_like(to_cell(feet + PlayerAvatar.BOBBER_OFFSET[dir]))


## 발 위치에서 낚시 가능한 방향 (없으면 -1). prefer 방향을 먼저 본다.
func fishing_dir_at(feet: Vector2, prefer: int = -1) -> int:
	if prefer >= 0 and can_fish(feet, prefer):
		return prefer
	for d in 4:
		if can_fish(feet, d):
			return d
	return -1


func zone_at(p: Vector2) -> String:
	var c := to_cell(p)
	for z in zones:
		var r: Array = z["rect"]
		if Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3])).has_point(c):
			return str(z["name"])
	return map_name


func random_walkable_in_zone(zone: String, rng: RandomNumberGenerator) -> Vector2:
	for i in 400:
		var c := Vector2i(rng.randi_range(1, width - 2), rng.randi_range(1, height - 2))
		if is_walkable_cell(c) and zone_at(cell_center(c)) == zone:
			return cell_center(c)
	return spawn_px


## 봇 길찾기: 발 위치 목록 (시작점 제외). 갈 수 없으면 빈 배열.
func find_path(from_px: Vector2, to_px: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var a := to_cell(from_px)
	var b := to_cell(to_px)
	if astar == null or not astar.is_in_boundsv(a) or not astar.is_in_boundsv(b):
		return out
	if astar.is_point_solid(a) or astar.is_point_solid(b):
		return out
	var ids := astar.get_id_path(a, b)
	for i in range(1, ids.size()):
		out.append(cell_center(ids[i]))
	if not out.is_empty():
		out[out.size() - 1] = to_px
	return out


## 미니맵 그림 (칸 1개 = 1px)
func make_minimap_image() -> Image:
	var colors: Dictionary = _def.get("colors", {})
	var col := func(key: String) -> Color: return Color.html(str(colors.get(key, "#ff00ff")))
	var img := Image.create(width, height, false, Image.FORMAT_RGBA8)
	for y in height:
		for x in width:
			var c := Vector2i(x, y)
			var k := "grass"
			if is_pier(c):
				k = "pier"
			elif _blocked[y * width + x] == 1:
				k = "solid"
			else:
				match tile_char(c):
					":": k = "dirt"
					".": k = "sand"
					"~": k = "water"
			img.set_pixel(x, y, col.call(k))
	return img


# --- 내부 ------------------------------------------------------------------

func _in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < width and c.y < height


func _block(c: Vector2i) -> void:
	if _in_bounds(c):
		_blocked[c.y * width + c.x] = 1


func _build_astar() -> void:
	astar = AStarGrid2D.new()
	astar.region = Rect2i(0, 0, width, height)
	astar.cell_size = Vector2(TILE, TILE)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	for y in height:
		for x in width:
			if not is_walkable_cell(Vector2i(x, y)):
				astar.set_point_solid(Vector2i(x, y), true)


func _find_fishing_spots() -> void:
	fishing_spots.clear()
	for y in height:
		for x in width:
			var c := Vector2i(x, y)
			if not is_walkable_cell(c):
				continue
			var p := cell_center(c)
			for d in 4:
				if can_fish(p, d):
					fishing_spots.append({"cell": c, "pos": p, "dir": d})
					break


## [시트 id, 시트 안 칸 좌표]
func _ground_tile(c: Vector2i) -> Array:
	var g: Dictionary = _def["ground"]
	match tile_char(c):
		":":
			return _autotile(g["dirt"], c, func(n: Vector2i) -> bool: return tile_char(n) == ":")
		".":
			var near_water := false
			var near_grass := false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var ch := tile_char(c + Vector2i(dx, dy))
					near_water = near_water or ch == "~"
					near_grass = near_grass or (ch in [",", ":"] and _in_bounds(c + Vector2i(dx, dy)))
			if near_water:
				return _autotile(g["sand_water"], c, func(n: Vector2i) -> bool: return tile_char(n) != "~")
			if near_grass:
				return _autotile(g["sand_grass"], c, func(n: Vector2i) -> bool:
					return not _in_bounds(n) or not (tile_char(n) in [",", ":"]))
			return [g["sand"]["sheet"], Vector2i(g["sand"]["tile"][0], g["sand"]["tile"][1])]
		"~":
			return [g["water"]["sheet"], Vector2i(g["water"]["tile"][0], g["water"]["tile"][1])]
		_:
			return [g["grass"]["sheet"], Vector2i(g["grass"]["tile"][0], g["grass"]["tile"][1])]


## 3x3 묶음 + 안쪽 모서리 2x2 방식의 자동 타일 (LimeZu 지형 시트 배치)
func _autotile(def: Dictionary, c: Vector2i, same: Callable) -> Array:
	var b := Vector2i(def["block"][0], def["block"][1])
	var inner := Vector2i(def["inner"][0], def["inner"][1])
	var n: bool = same.call(c + Vector2i(0, -1))
	var s: bool = same.call(c + Vector2i(0, 1))
	var w: bool = same.call(c + Vector2i(-1, 0))
	var e: bool = same.call(c + Vector2i(1, 0))
	var col := 1
	var row := 1
	if not w:
		col = 0
	elif not e:
		col = 2
	if not n:
		row = 0
	elif not s:
		row = 2
	var coords := b + Vector2i(col, row)
	if col == 1 and row == 1:
		if not same.call(c + Vector2i(1, 1)):
			coords = inner
		elif not same.call(c + Vector2i(-1, 1)):
			coords = inner + Vector2i(1, 0)
		elif not same.call(c + Vector2i(1, -1)):
			coords = inner + Vector2i(0, 1)
		elif not same.call(c + Vector2i(-1, -1)):
			coords = inner + Vector2i(1, 1)
	return [def["sheet"], coords]


func _set_tile(layer: TileMapLayer, ts: TileSet, sources: Dictionary, c: Vector2i, sheet_id: String, coords: Vector2i) -> void:
	if not sources.has(sheet_id):
		return
	var src: int = sources[sheet_id]
	var atlas := ts.get_source(src) as TileSetAtlasSource
	if atlas.get_tile_at_coords(coords) == Vector2i(-1, -1):
		atlas.create_tile(coords)
	layer.set_cell(c, src, coords)


## 소품 하나 = Sprite2D. 노드 위치는 그림 바닥(=발 높이)이라 캐릭터와 y 정렬이 맞는다.
func _make_prop(p: Dictionary) -> Sprite2D:
	var preset: Dictionary = _def["presets"].get(p["preset"], {})
	if preset.is_empty():
		push_warning("모르는 소품: %s" % p["preset"])
		return null
	var tex: Texture2D = null
	var region := Rect2()
	if preset.has("file"):
		if ResourceLoader.exists(preset["file"]):
			tex = load(preset["file"])
			region = Rect2(Vector2.ZERO, tex.get_size())
	elif _textures.has(preset.get("sheet", "")):
		tex = _textures[preset["sheet"]]
		var px: Array = preset["px"]
		region = Rect2(px[0], px[1], px[2], px[3])
	var top_left := Vector2(int(p["at"][0]) * TILE, int(p["at"][1]) * TILE)
	if preset.has("lamp_px"):
		lamp_px = top_left + Vector2(preset["lamp_px"][0], preset["lamp_px"][1])
	if tex == null:
		return null
	var spr := Sprite2D.new()
	spr.texture = tex
	spr.region_enabled = true
	spr.region_rect = region
	spr.centered = false
	spr.offset = Vector2(0, -region.size.y)
	spr.position = top_left + Vector2(0, region.size.y)
	spr.name = "prop_%s" % p["preset"]
	return spr


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if typeof(d) == TYPE_DICTIONARY else {}


# --- 효과 그리기 -------------------------------------------------------------

func _visible_cells() -> Rect2i:
	var vp := get_viewport()
	if vp == null:
		return Rect2i(0, 0, width, height)
	var inv := get_canvas_transform().affine_inverse()
	var rect := inv * Rect2(Vector2.ZERO, vp.get_visible_rect().size)
	var a := to_cell(rect.position) - Vector2i(1, 1)
	var b := to_cell(rect.end) + Vector2i(2, 2)
	a = a.clamp(Vector2i.ZERO, Vector2i(width, height))
	b = b.clamp(Vector2i.ZERO, Vector2i(width, height))
	return Rect2i(a, b - a)


func _draw_fx() -> void:
	var vis := _visible_cells()
	for y in range(vis.position.y, vis.end.y):
		for x in range(vis.position.x, vis.end.x):
			var c := Vector2i(x, y)
			var p := Vector2(x * TILE, y * TILE)
			if is_pier(c):
				if not is_pier(c + Vector2i(0, 1)):
					# 앞면: 그림자 → 들보 → 기둥
					_fx.draw_rect(Rect2(p + Vector2(0, 16), Vector2(16, 7)), Color(0, 0.05, 0.15, 0.25))
					_fx.draw_rect(Rect2(p + Vector2(0, 16), Vector2(16, 3)), Color(0.36, 0.22, 0.12))
					if (x % 2) == 0:
						_fx.draw_rect(Rect2(p + Vector2(6, 19), Vector2(4, 6)), Color(0.28, 0.17, 0.1))
						var w := 0.5 + 0.5 * sin(_time * 2.0 + x)
						_fx.draw_line(p + Vector2(3, 25), p + Vector2(13, 25), Color(1, 1, 1, 0.25 + 0.2 * w), 1.0)
				if not is_pier(c + Vector2i(-1, 0)):
					_fx.draw_rect(Rect2(p + Vector2(-1, 0), Vector2(1, 16)), Color(0.3, 0.18, 0.1))
				if not is_pier(c + Vector2i(1, 0)):
					_fx.draw_rect(Rect2(p + Vector2(16, 0), Vector2(2, 16)), Color(0, 0.05, 0.15, 0.25))
			elif tile_char(c) == "~":
				# 물결 반짝임: 칸마다 정해진 위상으로 짧게 빛난다
				var h := (x * 73856093) ^ (y * 19349663)
				var phase := fmod(_time * 0.6 + float(h & 1023) / 1023.0 * 6.0, 6.0)
				if phase < 1.0:
					var a := sin(phase * PI) * 0.45
					var o := Vector2(float((h >> 3) & 7) + 2.0, float((h >> 6) & 7) + 4.0)
					_fx.draw_line(p + o, p + o + Vector2(4, 0), Color(1, 1, 1, a), 1.0)


func _draw_beam() -> void:
	# 등대 불빛: 위에서 내려다본 원근을 흉내 내 세로를 눌러 그린다
	var ang := _time * 0.9
	var reach := 300.0
	var spread := 0.24
	var pts := PackedVector2Array([lamp_px])
	var cols := PackedColorArray([Color(1, 0.95, 0.7, 0.5)])
	for i in 7:
		var a := ang - spread + spread * 2.0 * i / 6.0
		pts.append(lamp_px + Vector2(cos(a), sin(a) * 0.45) * reach)
		cols.append(Color(1, 0.9, 0.6, 0.0))
	_beam.draw_polygon(pts, cols)
	var pulse := 0.6 + 0.4 * sin(_time * 3.0)
	_beam.draw_circle(lamp_px, 7.0, Color(1, 0.9, 0.55, 0.25 * pulse))
	_beam.draw_circle(lamp_px, 3.0, Color(1, 0.95, 0.75, 0.5 * pulse))
