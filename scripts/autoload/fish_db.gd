extends Node
## 물고기 도감 데이터 (자동 로드 FishDB). data/fish.json 을 읽어 FishData 로 들고 있는다.

const DATA_PATH := "res://data/fish.json"

var fish_list: Array[FishData] = []          # 파일 순서 = 도감 순서
var _by_id: Dictionary = {}                  # id -> FishData
var rarities: Dictionary = {}                # rarity -> {name, color, order}
var _icon_specs: Dictionary = {}             # icon key -> {path, region?}
var _icon_cache: Dictionary = {}             # icon key -> Texture2D (없으면 null)
var total_weight: float = 0.0


func _ready() -> void:
	load_data()


func load_data(path: String = DATA_PATH) -> bool:
	fish_list.clear()
	_by_id.clear()
	_icon_cache.clear()
	total_weight = 0.0
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("FishDB: %s 를 읽지 못했습니다" % path)
		return false
	rarities = parsed.get("rarities", {})
	_icon_specs = parsed.get("icons", {})
	for row in parsed.get("fish", []):
		var f := FishData.from_dict(row)
		if not FishData.is_valid_id(f.id) or _by_id.has(f.id):
			push_error("FishDB: 잘못되었거나 중복된 id '%s'" % f.id)
			continue
		if f.weight < 0.0:
			push_error("FishDB: %s 의 weight 는 0 이상이어야 합니다" % f.id)
			continue
		fish_list.append(f)
		_by_id[f.id] = f
		total_weight += f.weight
	return not fish_list.is_empty()


func has_fish(id: String) -> bool:
	return _by_id.has(id)


func get_fish(id: String) -> FishData:
	return _by_id.get(id)


## 표시용 확률(0~1). 실제 추첨은 서버가 한다.
func probability(id: String) -> float:
	var f := get_fish(id)
	if f == null or total_weight <= 0.0:
		return 0.0
	return f.weight / total_weight


## 오프라인 목업 전용 가중치 추첨. 백엔드 FishingEngine.draw() 와 같은 규칙(가중치 0 은 제외).
func draw_weighted(rng: RandomNumberGenerator) -> FishData:
	var ticket := rng.randf() * total_weight
	var acc := 0.0
	for f in fish_list:
		if f.weight <= 0.0:
			continue
		acc += f.weight
		if ticket < acc:
			return f
	for i in range(fish_list.size() - 1, -1, -1):
		if fish_list[i].weight > 0.0:
			return fish_list[i]
	return null


func rarity_name(rarity: String) -> String:
	return str(rarities.get(rarity, {}).get("name", rarity))


func rarity_color(rarity: String) -> Color:
	return Color.from_string(str(rarities.get(rarity, {}).get("color", "#ffffff")), Color.WHITE)


## 아이콘 텍스처. 에셋이 없으면(복사 전) null 을 돌려주고, 화면은 도형으로 대신 그린다.
func get_icon(f: FishData) -> Texture2D:
	if f == null:
		return null
	if _icon_cache.has(f.icon_key):
		return _icon_cache[f.icon_key]
	var tex: Texture2D = null
	var spec: Dictionary = _icon_specs.get(f.icon_key, {})
	var path := str(spec.get("path", ""))
	if path != "" and ResourceLoader.exists(path):
		tex = load(path)
		var region: Array = spec.get("region", [])
		if tex != null and region.size() == 4:
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(region[0], region[1], region[2], region[3])
			tex = atlas
	_icon_cache[f.icon_key] = tex
	return tex
