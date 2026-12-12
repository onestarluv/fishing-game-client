extends Node
## 클라이언트 쪽 게임 상태 (자동 로드 GameState).
##
## 잔액·인벤토리·낚싯대 단계는 서버가 원본이고, 여기 값은 응답으로 갱신하는 캐시다.
## 백엔드에 조회 API 가 생기면 sync_from_backend() 에서 그 응답으로 덮어쓴다.
## 도감(dex)은 백엔드에 없는 기능이라 지금은 클라이언트에만 저장한다 (user://save.json).
## 물고기를 처음 잡으면 "등록 대기"가 되고, 마을 도감 관리인에게 가져가야 도감에 등록된다.

signal changed

const SAVE_PATH := "user://save.json"
const ROD_TARGET := "rod"

var balance: int = 0
var inventory: Dictionary = {}     # fishId -> int
var rod_level: int = 0
var dex: Dictionary = {}           # fishId -> {"count": int, "first_caught": int(unix 초), "registered": bool}
var persist: bool = true


func _ready() -> void:
	persist = not OS.get_cmdline_user_args().has("--no-save")
	_load()
	sync_from_backend()


func sync_from_backend() -> void:
	var r: BackendResult = await Backend.fetch_profile()
	if r.ok:
		apply_profile(r.data)


## 조회 응답 후보 {balance, inventory{id: 수량}, upgrades{rod: 단계}} 반영. 정수는 문자열.
func apply_profile(data: Dictionary) -> void:
	var b: Variant = BackendResult.parse_decimal_int(data.get("balance"))
	if b != null:
		balance = b
	if typeof(data.get("inventory")) == TYPE_DICTIONARY:
		inventory.clear()
		for id in data["inventory"]:
			var q: Variant = BackendResult.parse_decimal_int(data["inventory"][id])
			if q != null and q > 0:
				inventory[id] = q
	if typeof(data.get("upgrades")) == TYPE_DICTIONARY:
		var s: Variant = BackendResult.parse_decimal_int(data["upgrades"].get(ROD_TARGET))
		if s != null:
			rod_level = s
	_save()
	changed.emit()


## 낚시 성공 응답 반영. 반환: {"fish": FishData, "quantity": int, "first_time": bool}, 응답이 이상하면 {}.
func apply_fish(res: BackendResult) -> Dictionary:
	if not res.ok:
		return {}
	var fish_id := res.get_str("fishId")
	var qty: Variant = res.get_int("quantity")
	var f := FishDB.get_fish(fish_id)
	if f == null or qty == null:
		push_warning("알 수 없는 낚시 결과: %s" % res)
		return {}
	inventory[fish_id] = int(inventory.get(fish_id, 0)) + qty
	var first := not dex.has(fish_id)
	var entry: Dictionary = dex.get(fish_id, {"count": 0, "first_caught": int(Time.get_unix_time_from_system()), "registered": false})
	entry["count"] = int(entry["count"]) + qty
	dex[fish_id] = entry
	_after_write()
	return {"fish": f, "quantity": qty, "first_time": first}


func apply_sale(res: BackendResult) -> void:
	if not res.ok:
		return
	var fish_id := res.get_str("fishId")
	var qty: Variant = res.get_int("quantity")
	var total: Variant = res.get_int("totalAmount")
	if qty == null or total == null:
		return
	inventory[fish_id] = maxi(0, int(inventory.get(fish_id, 0)) - qty)
	if inventory[fish_id] == 0:
		inventory.erase(fish_id)
	balance += total
	_after_write()


func apply_upgrade(res: BackendResult) -> void:
	if not res.ok or res.get_str("targetId") != ROD_TARGET:
		return
	var next_state: Variant = res.get_int("nextState")
	var cost: Variant = res.get_int("cost")
	if next_state == null or cost == null:
		return
	rod_level = next_state
	balance = maxi(0, balance - cost)
	_after_write()


func count_of(fish_id: String) -> int:
	return int(inventory.get(fish_id, 0))


## 한 번이라도 잡아 본 물고기
func is_caught(fish_id: String) -> bool:
	return dex.has(fish_id)


## 도감에 등록된 물고기
func is_discovered(fish_id: String) -> bool:
	return dex.has(fish_id) and bool(dex[fish_id].get("registered", false))


func discovered_count() -> int:
	var n := 0
	for id in dex:
		if bool(dex[id].get("registered", false)):
			n += 1
	return n


## 잡았지만 아직 도감 관리인에게 보여 주지 않은 물고기 (도감 순서)
func pending_registration() -> Array[String]:
	var out: Array[String] = []
	for f in FishDB.fish_list:
		if dex.has(f.id) and not bool(dex[f.id].get("registered", false)):
			out.append(f.id)
	return out


## 등록 대기 중인 물고기를 모두 도감에 올린다. 반환: 새로 등록한 fishId 목록.
## (백엔드에 도감 API 가 생기면 여기서 요청을 보내고 응답으로 확정한다 — README 참고)
func register_pending() -> Array[String]:
	var ids := pending_registration()
	for id in ids:
		dex[id]["registered"] = true
	if not ids.is_empty():
		_save()
		changed.emit()
	return ids


# --- 낚싯대 단계가 미니게임에 주는 효과 (클라이언트 쪽 임시 값) ---

## 릴링 미니게임의 잡기 구간 크기 (막대 길이 대비 비율)
func reel_zone_size() -> float:
	return 0.24 + 0.035 * rod_level


## 입질 때 반응해야 하는 시간(초)
func bite_window_sec() -> float:
	return 0.9 + 0.06 * rod_level


# --- 저장 ---

func _after_write() -> void:
	# 오프라인에서는 목업 서버 상태가 원본이므로 다시 맞춘다
	if Backend.is_offline():
		var r: BackendResult = Backend.fetch_profile()
		if r.ok:
			apply_profile(r.data)
			return
	_save()
	changed.emit()


func _save() -> void:
	if not persist:
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	var inv := {}
	for id in inventory:
		inv[id] = str(inventory[id])
	f.store_string(JSON.stringify({
		"version": 2,
		"cache": {"balance": str(balance), "inventory": inv, "upgrades": {ROD_TARGET: str(rod_level)}},
		"dex": dex,
	}, "\t"))


func _load() -> void:
	if not persist or not FileAccess.file_exists(SAVE_PATH):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(d) != TYPE_DICTIONARY:
		return
	if typeof(d.get("dex")) == TYPE_DICTIONARY:
		for id in d["dex"]:
			var e: Variant = d["dex"][id]
			if typeof(e) == TYPE_DICTIONARY and FishDB.has_fish(id):
				# 버전 1 저장에는 registered 가 없다 → 이미 도감에 있던 것으로 본다
				dex[id] = {"count": int(e.get("count", 0)), "first_caught": int(e.get("first_caught", 0)),
					"registered": bool(e.get("registered", true))}
	if typeof(d.get("cache")) == TYPE_DICTIONARY:
		apply_profile(d["cache"])


## 디버그: 저장·목업 서버 초기화
func reset_all() -> void:
	dex.clear()
	inventory.clear()
	balance = 0
	rod_level = 0
	Backend.mock.inventory.clear()
	Backend.mock.upgrades = {"rod": 0}
	Backend.mock.balance = 50
	Backend.mock.save()
	sync_from_backend()
