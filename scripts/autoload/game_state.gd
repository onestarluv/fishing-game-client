extends Node
## 클라이언트 쪽 게임 상태 (자동 로드 GameState). 로그인한 계정 하나의 데이터만 들고 있다.
##
## 잔액·인벤토리·낚싯대 단계는 서버가 원본이고, 여기 값은 응답으로 갱신하는 캐시다.
##   - 오프라인: 목업 서버 상태(MockBackend.snapshot)로 매번 다시 맞춘다.
##   - 온라인: 조회 API(GET /me 등)가 아직 없어 낚시·판매·강화 응답으로만 갱신한다.
##     처음 값은 서버의 신규 계정 초기값(잔액 50)을 가정하고 balance_estimated 로 표시한다.
##     조회 API 가 생기면 Backend.fetch_profile() → apply_profile() 로 덮어쓴다.
## 도감(dex)과 누적 기록(records)은 백엔드에 없는 기능이라 계정별로 클라이언트에 저장한다.
## 저장 위치: user://accounts/<계정>/save.json (Account.path)

signal changed

const SAVE_FILE := "save.json"
const ROD_TARGET := "rod"
## 서버가 전체 알림(rare_catch)을 보내는 희귀어 (fishing-game-server config/game.json "rare": true)
const RARE_IDS: Array[String] = ["starlight_koi", "golden_carp"]
const RARE_LOG_MAX := 30

var balance: int = 0
var inventory: Dictionary = {}     # fishId -> int
var rod_level: int = 0
var dex: Dictionary = {}           # fishId -> {"count": int, "first_caught": int(unix 초), "registered": bool}
var records: Dictionary = {}       # 누적 기록 (default_records 참고)
## 온라인에서 잔액을 서버 조회로 확인하지 못하고 기기에서 계산한 값인지
var balance_estimated: bool = false
var persist: bool = true


func _ready() -> void:
	persist = not OS.get_cmdline_user_args().has("--no-save")
	records = default_records()
	Account.changed.connect(_on_account_changed)
	Backend.pending_resolved.connect(_on_pending_resolved)
	if Account.is_active():
		_on_account_changed()


static func default_records() -> Dictionary:
	return {
		"total_catches": 0,        # 누적 물고기 획득 수
		"rare_catches": 0,         # 누적 희귀어 획득 수
		"sales_income": 0,         # 누적 판매 수익
		"sold_count": 0,           # 누적 판매 마리 수
		"best_rod": 0,             # 최고 낚싯대 단계
		"rare_log": [],            # [{fishId, at}] 최근 희귀어
		"first_play": int(Time.get_unix_time_from_system()),
	}


func _on_account_changed() -> void:
	clear()
	if not Account.is_active():
		return
	_load()
	if Backend.is_offline():
		sync_from_backend()
	changed.emit()


## 결과를 몰랐던 요청을 같은 키로 다시 보내 회수했을 때 반영한다 (보상은 서버에서 한 번만 지급됨)
func _on_pending_resolved(res: BackendResult) -> void:
	if not res.ok:
		return
	match res.operation:
		"fish":
			apply_fish(res)
		"sell":
			apply_sale(res)
		"upgrade":
			apply_upgrade(res)


## 메모리의 계정 데이터를 모두 비운다(로그아웃·계정 전환)
func clear() -> void:
	balance = 0
	inventory.clear()
	rod_level = 0
	dex.clear()
	records = default_records()
	balance_estimated = false
	changed.emit()


func sync_from_backend() -> void:
	var r: BackendResult = await Backend.fetch_profile()
	if r.ok:
		apply_profile(r.data)


## 조회 응답 후보 {balance, inventory{id: 수량}, upgrades{rod: 단계}} 반영. 정수는 문자열.
func apply_profile(data: Dictionary, from_server := true) -> void:
	var b: Variant = BackendResult.parse_decimal_int(data.get("balance"))
	if b != null:
		balance = b
		if from_server:
			balance_estimated = false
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
			records["best_rod"] = maxi(int(records.get("best_rod", 0)), rod_level)
	_save()
	changed.emit()


## 낚시 성공 응답 반영. 반환: {"fish": FishData, "quantity": int, "first_time": bool}, 응답이 이상하면 {}.
func apply_fish(res: BackendResult) -> Dictionary:
	if not res.ok:
		return {}
	var fish_id := res.get_str("fishId")
	var qty: Variant = res.get_int("quantity")
	var f := FishDB.get_fish(fish_id)
	if f == null or qty == null or qty <= 0:
		push_warning("알 수 없는 낚시 결과: fishId=%s" % fish_id)
		return {}
	inventory[fish_id] = _add(int(inventory.get(fish_id, 0)), qty)
	var first := not dex.has(fish_id)
	var entry: Dictionary = dex.get(fish_id, {"count": 0, "first_caught": int(Time.get_unix_time_from_system()), "registered": false})
	entry["count"] = _add(int(entry["count"]), qty)
	dex[fish_id] = entry
	records["total_catches"] = _add(int(records.get("total_catches", 0)), qty)
	if is_rare(fish_id):
		records["rare_catches"] = _add(int(records.get("rare_catches", 0)), qty)
		var rare_log: Array = records.get("rare_log", [])
		rare_log.push_front({"fishId": fish_id, "at": int(Time.get_unix_time_from_system())})
		records["rare_log"] = rare_log.slice(0, RARE_LOG_MAX)
	_after_write()
	return {"fish": f, "quantity": qty, "first_time": first}


## 판매 응답 반영. 실제 수량·금액은 언제나 서버 응답 값이다(시세 표시와 달라도).
func apply_sale(res: BackendResult) -> void:
	if not res.ok:
		return
	var fish_id := res.get_str("fishId")
	var qty: Variant = res.get_int("quantity")
	var total: Variant = res.get_int("totalAmount")
	if qty == null or total == null:
		push_warning("판매 응답의 숫자를 읽지 못했습니다 (fishId=%s)" % fish_id)
		return
	inventory[fish_id] = maxi(0, int(inventory.get(fish_id, 0)) - qty)
	if inventory[fish_id] == 0:
		inventory.erase(fish_id)
	balance = _add(balance, total)
	records["sales_income"] = _add(int(records.get("sales_income", 0)), total)
	records["sold_count"] = _add(int(records.get("sold_count", 0)), qty)
	_after_write()


func apply_upgrade(res: BackendResult) -> void:
	if not res.ok or res.get_str("targetId") != ROD_TARGET:
		return
	var next_state: Variant = res.get_int("nextState")
	var cost: Variant = res.get_int("cost")
	if next_state == null or cost == null:
		push_warning("강화 응답의 숫자를 읽지 못했습니다")
		return
	rod_level = next_state
	records["best_rod"] = maxi(int(records.get("best_rod", 0)), rod_level)
	balance = maxi(0, balance - cost)
	_after_write()


## 서버 응답이 잔액 부족이라고 하면 기기에서 계산한 잔액이 틀렸다는 뜻이다(표시만 바꾼다).
func note_insufficient_balance() -> void:
	if not Backend.is_offline():
		balance_estimated = true
		changed.emit()


func count_of(fish_id: String) -> int:
	return int(inventory.get(fish_id, 0))


func total_items() -> int:
	var n := 0
	for id in inventory:
		n += int(inventory[id])
	return n


static func is_rare(fish_id: String) -> bool:
	return fish_id in RARE_IDS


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


## 도감 달성률 0~100
func dex_percent() -> float:
	return 100.0 * discovered_count() / maxf(1.0, FishDB.fish_list.size())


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


## 랭킹의 "내 기록" 값
func record_value(kind: String) -> int:
	match kind:
		"catches":
			return int(records.get("total_catches", 0))
		"rare":
			return int(records.get("rare_catches", 0))
		"earnings":
			return int(records.get("sales_income", 0))
		"rod":
			return rod_level
		"dex":
			return discovered_count()
	return 0


# --- 낚싯대 단계가 미니게임에 주는 효과 (클라이언트 쪽 임시 값) ---

## 릴링 미니게임의 잡기 구간 크기 (막대 길이 대비 비율)
func reel_zone_size() -> float:
	return 0.24 + 0.035 * rod_level


## 입질 때 반응해야 하는 시간(초)
func bite_window_sec() -> float:
	return 0.9 + 0.06 * rod_level


# --- 저장 ---

## int64 를 넘지 않게 더한다
static func _add(a: int, b: int) -> int:
	if b > 0 and a > 9223372036854775807 - b:
		return 9223372036854775807
	return a + b


func _after_write() -> void:
	# 오프라인에서는 목업 서버 상태가 원본이므로 다시 맞춘다
	if Backend.is_offline():
		var r: BackendResult = Backend.fetch_profile()
		if r.ok:
			apply_profile(r.data)
			return
	_save()
	changed.emit()


func _save_path() -> String:
	return Account.path(SAVE_FILE) if persist else ""


func _save() -> void:
	var path := _save_path()
	if path == "":
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("게임 데이터를 저장하지 못했습니다.")
		return
	var inv := {}
	for id in inventory:
		inv[id] = str(inventory[id])
	var rec := records.duplicate(true)
	for k in ["total_catches", "rare_catches", "sales_income", "sold_count", "best_rod", "first_play"]:
		rec[k] = str(records.get(k, 0))   # 큰 값도 정밀도를 잃지 않게 10진 문자열로 저장
	f.store_string(JSON.stringify({
		"version": 3,
		"cache": {"balance": str(balance), "inventory": inv, "upgrades": {ROD_TARGET: str(rod_level)},
			"balance_estimated": balance_estimated},
		"dex": dex,
		"records": rec,
	}, "\t"))


func _load() -> void:
	var path := _save_path()
	if path == "" or not FileAccess.file_exists(path):
		_init_new_account()
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		push_warning("저장 파일이 손상되어 새로 시작합니다.")
		_init_new_account()
		return
	if typeof(d.get("dex")) == TYPE_DICTIONARY:
		for id in d["dex"]:
			var e: Variant = d["dex"][id]
			if typeof(e) == TYPE_DICTIONARY and FishDB.has_fish(id):
				# 버전 1 저장에는 registered 가 없다 → 이미 도감에 있던 것으로 본다
				dex[id] = {"count": int(e.get("count", 0)), "first_caught": int(e.get("first_caught", 0)),
					"registered": bool(e.get("registered", true))}
	if typeof(d.get("records")) == TYPE_DICTIONARY:
		var rec: Dictionary = d["records"]
		for k in ["total_catches", "rare_catches", "sales_income", "sold_count", "best_rod", "first_play"]:
			var v: Variant = BackendResult.parse_decimal_int(str(rec.get(k, "0")))
			if v != null:
				records[k] = v
		if typeof(rec.get("rare_log")) == TYPE_ARRAY:
			records["rare_log"] = rec["rare_log"].slice(0, RARE_LOG_MAX)
	else:
		# 버전 2 이하: 도감 수로 누적 획득 수를 대신 채운다
		var n := 0
		for id in dex:
			n += int(dex[id]["count"])
			if is_rare(id):
				records["rare_catches"] = int(records["rare_catches"]) + int(dex[id]["count"])
		records["total_catches"] = n
	if typeof(d.get("cache")) == TYPE_DICTIONARY:
		apply_profile(d["cache"], false)
		balance_estimated = bool(d["cache"].get("balance_estimated", not Backend.is_offline()))


## 저장 파일이 없는 계정: 온라인은 서버의 신규 계정 초기값을 가정한다(조회 API 가 생기면 그 값으로 바뀜).
func _init_new_account() -> void:
	if Backend.is_offline():
		return
	balance = int(AppConfig.value("account", "initial_balance", 50))
	rod_level = 0
	balance_estimated = true


## 디버그: 이 계정의 저장·목업 서버 초기화
func reset_all() -> void:
	dex.clear()
	inventory.clear()
	balance = 0
	rod_level = 0
	records = default_records()
	if Backend.mock != null:
		Backend.mock.inventory.clear()
		Backend.mock.upgrades = {"rod": 0}
		Backend.mock.balance = 50
		Backend.mock.save()
	sync_from_backend()
