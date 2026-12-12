class_name FishData
extends Resource
## 물고기 한 종. data/fish.json 한 줄에 대응한다.
##
## 백엔드와 맞춘 필드: id(fishId), weight(BalanceSettings 가중치), base_price(시세 기준가).
## 나머지는 클라이언트 표시·미니게임용.

@export var id: String = ""
@export var display_name: String = ""
@export var rarity: String = "common"
@export var weight: float = 0.0
@export var base_price: int = 0
@export_range(0.0, 1.0) var difficulty: float = 0.3
@export var icon_key: String = ""
@export var tint: Color = Color.WHITE
@export_multiline var description: String = ""


static func from_dict(d: Dictionary) -> FishData:
	var f := FishData.new()
	f.id = str(d.get("id", ""))
	f.display_name = str(d.get("name", f.id))
	f.rarity = str(d.get("rarity", "common"))
	f.weight = float(d.get("weight", 0.0))
	f.base_price = int(d.get("base_price", 0))
	f.difficulty = clampf(float(d.get("difficulty", 0.3)), 0.0, 1.0)
	f.icon_key = str(d.get("icon", ""))
	f.tint = Color.from_string(str(d.get("tint", "#ffffff")), Color.WHITE)
	f.description = str(d.get("description", ""))
	return f


## 백엔드 require_identifier 와 같은 규칙: 비어 있지 않고, 공백·출력 불가 문자가 없다.
static func is_valid_id(value: String) -> bool:
	if value.is_empty():
		return false
	for i in value.length():
		var c := value.unicode_at(i)
		if c <= 32 or c == 127:
			return false
	return true
