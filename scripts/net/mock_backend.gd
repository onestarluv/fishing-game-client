class_name MockBackend
extends RefCounted
## 서버 없이 도는 오프라인 목업. 백엔드 Lambda 와 같은 입력 검증·응답 봉투·멱등성 규칙을 흉내 낸다.
##
## - 낚시:      body {}                          -> data {fishId, quantity}
## - 판매:      body {fishId, quantity(정수)}    -> data {fishId, quantity, unitPrice, totalAmount}
## - 업그레이드: body {targetId}                 -> data {targetId, previousState, nextState, cost}
## 정수는 모두 10진 문자열로 돌려준다. 같은 작업·키·입력은 처음 결과를 그대로, 입력이 다르면 data_conflict.
## 판정(어종·가격·비용)은 전부 이 "서버" 쪽에서 정한다. 클라이언트는 결과만 받는다.

## 업그레이드 정책 후보: 대상 -> {현재 상태: [다음 상태, 비용]}. 실제 단계·비용은 서버 정책이 정한다.
const UPGRADE_POLICY := {
	"rod": {0: [1, 50], 1: [2, 150], 2: [3, 400], 3: [4, 1000], 4: [5, 2500]},
}
const BODY_FIELDS := {
	"fish": [],
	"sell": ["fishId", "quantity"],
	"upgrade": ["targetId"],
}
const MAX_STORAGE_INT := 9223372036854775807

var balance: int = 0
var inventory: Dictionary = {}       # fishId -> int
var upgrades: Dictionary = {"rod": 0}
var fail_rate: float = 0.0           # 일부러 commit_outcome_unknown 을 섞는 비율 (재시도 경로 확인용)
var fail_next: int = 0               # 다음 N번의 성공 응답을 commit_outcome_unknown 으로 바꾼다 (테스트용)
var save_path: String = ""           # 비우면 저장하지 않는다
var rng := RandomNumberGenerator.new()
var _results: Dictionary = {}        # "op#key" -> {"fingerprint": String, "data": Dictionary}
## 시세 (서버 B 의 MarketQuote 흉내): fishId -> 현재 단가. 판매는 이 값으로 계산한다.
var market: Dictionary = {}
var _sold_since_tick: Dictionary = {}  # fishId -> 지난 갱신 뒤 팔린 수


func _init(starting_balance: int = 50) -> void:
	balance = starting_balance
	rng.randomize()
	for f in FishDB.fish_list:
		market[f.id] = f.base_price


## 시세 갱신 한 번 (서버는 EventBridge 1분 주기). 서버 config/game.json 의 정책을 흉내 낸다:
## 판매 1마리당 목표가가 기준가의 2% 내려가고, 현재가는 목표가 쪽으로 10%씩 회복, 기준가의 0.5~2배.
## 목업에서는 움직임을 보여 주려고 작은 무작위 흔들림을 더한다. 반환: {fishId: "가격"(10진 문자열)}
func tick_market() -> Dictionary:
	var out := {}
	for f in FishDB.fish_list:
		var base: int = maxi(1, f.base_price)
		var sold: int = int(_sold_since_tick.get(f.id, 0))
		var target := float(base) * (1.0 - 0.02 * sold) + float(base) * rng.randf_range(-0.12, 0.14)
		var price: float = float(market.get(f.id, base))
		price += (target - price) * 0.35
		var next := clampi(roundi(price), maxi(1, roundi(base * 0.5)), roundi(base * 2.0))
		market[f.id] = next
		out[f.id] = str(next)
	_sold_since_tick.clear()
	save()
	return out


func market_prices() -> Dictionary:
	var out := {}
	for id in market:
		out[id] = str(market[id])
	return out


## 요청 하나를 처리하고 응답 봉투(Dictionary)를 돌려준다.
func handle(op: String, body: Variant, key: String) -> Dictionary:
	if not BODY_FIELDS.has(op):
		return _err("resource_not_found")
	if not is_valid_idempotency_key(key):
		return _err("invalid_input")
	if typeof(body) != TYPE_DICTIONARY:
		return _err("invalid_input")
	# 백엔드처럼 userId 나 여분 필드는 거부한다
	var allowed: Array = BODY_FIELDS[op]
	for k in body.keys():
		if not (k in allowed):
			return _err("invalid_input")
	for k in allowed:
		if not body.has(k):
			return _err("invalid_input")

	var slot := "%s#%s" % [op, key]
	var fingerprint := JSON.stringify(body, "", true)
	if _results.has(slot):
		var saved: Dictionary = _results[slot]
		if saved["fingerprint"] != fingerprint:
			return _err("data_conflict")
		return _ok(saved["data"].duplicate(true))

	var env: Dictionary
	match op:
		"fish":
			env = _fish()
		"sell":
			env = _sell(body)
		"upgrade":
			env = _upgrade(body)
	if env["ok"]:
		_results[slot] = {"fingerprint": fingerprint, "data": env["data"].duplicate(true)}
		save()
		# 커밋은 됐는데 응답이 유실된 상황 흉내. 같은 키로 다시 보내면 저장된 결과가 나온다.
		if fail_next > 0 or (fail_rate > 0.0 and rng.randf() < fail_rate):
			fail_next = maxi(0, fail_next - 1)
			return _err("commit_outcome_unknown", "same_idempotency_key")
	return env


## 조회 API 후보(백엔드 미구현)의 목업: 잔액·인벤토리·업그레이드 상태. 정수는 문자열.
func snapshot() -> Dictionary:
	var inv := {}
	for id in inventory:
		if inventory[id] > 0:
			inv[id] = str(inventory[id])
	var upg := {}
	for t in upgrades:
		upg[t] = str(upgrades[t])
	return {"balance": str(balance), "inventory": inv, "upgrades": upg}


static func is_valid_idempotency_key(key: String) -> bool:
	if key.length() < 1 or key.length() > 128:
		return false
	for i in key.length():
		var c := key.unicode_at(i)
		var ok := (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) \
			or c == 46 or c == 95 or c == 45
		if not ok:
			return false
	return true


func _fish() -> Dictionary:
	var f := FishDB.draw_weighted(rng)
	if f == null:
		return _err("internal_error")
	var reward := 1
	var have: int = inventory.get(f.id, 0)
	if have > MAX_STORAGE_INT - reward:
		return _err("data_conflict")
	inventory[f.id] = have + reward
	return _ok({"fishId": f.id, "quantity": str(reward)})


func _sell(body: Dictionary) -> Dictionary:
	var fish_id: Variant = body["fishId"]
	var qty: Variant = body["quantity"]
	if typeof(fish_id) != TYPE_STRING or not FishData.is_valid_id(fish_id):
		return _err("invalid_input")
	if typeof(qty) != TYPE_INT or qty <= 0:   # bool·소수·문자열 거부
		return _err("invalid_input")
	var f := FishDB.get_fish(fish_id)
	if f == null:
		return _err("resource_not_found")   # 서버 단가 없음
	if not inventory.has(fish_id):
		return _err("resource_not_found")   # 보유 항목 없음
	if inventory[fish_id] < qty:
		return _err("insufficient_inventory")
	var unit: int = int(market.get(fish_id, f.base_price))   # 서버처럼 현재 시세로 단가를 정한다
	if unit > 0 and qty > MAX_STORAGE_INT / unit:
		return _err("invalid_input")
	var total: int = unit * qty
	if balance > MAX_STORAGE_INT - total:
		return _err("data_conflict")
	inventory[fish_id] -= qty
	balance += total
	_sold_since_tick[fish_id] = int(_sold_since_tick.get(fish_id, 0)) + qty
	return _ok({"fishId": fish_id, "quantity": str(qty), "unitPrice": str(unit), "totalAmount": str(total)})


func _upgrade(body: Dictionary) -> Dictionary:
	var target: Variant = body["targetId"]
	if typeof(target) != TYPE_STRING or not FishData.is_valid_id(target):
		return _err("invalid_input")
	if not UPGRADE_POLICY.has(target) or not upgrades.has(target):
		return _err("resource_not_found")
	var state: int = upgrades[target]
	var policy: Dictionary = UPGRADE_POLICY[target]
	if not policy.has(state):
		return _err("invalid_input")          # 허용 전이 없음 (최대 단계)
	var next_state: int = policy[state][0]
	var cost: int = policy[state][1]
	if balance < cost:
		return _err("insufficient_balance")
	balance -= cost
	upgrades[target] = next_state
	return _ok({"targetId": target, "previousState": str(state), "nextState": str(next_state), "cost": str(cost)})


## 다음 업그레이드 비용 (표시용). 최대 단계면 -1.
func next_upgrade_cost(target: String) -> int:
	var policy: Dictionary = UPGRADE_POLICY.get(target, {})
	var state: int = upgrades.get(target, 0)
	return policy[state][1] if policy.has(state) else -1


func _ok(data: Dictionary) -> Dictionary:
	return {"request_id": _uuid4(), "ok": true, "data": data, "error_code": null}


func _err(code: String, retry: String = "") -> Dictionary:
	var env := {"request_id": _uuid4(), "ok": false, "data": null, "error_code": code}
	if retry != "":
		env["retry"] = retry
	return env


func _uuid4() -> String:
	var b := Crypto.new().generate_random_bytes(16)
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	var h := b.hex_encode()
	return "%s-%s-%s-%s-%s" % [h.substr(0, 8), h.substr(8, 4), h.substr(12, 4), h.substr(16, 4), h.substr(20, 12)]


# --- 저장 (user://mock_server.json) ---

func save() -> void:
	if save_path == "":
		return
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		return
	var inv := {}
	for id in inventory:
		inv[id] = str(inventory[id])
	var upg := {}
	for t in upgrades:
		upg[t] = str(upgrades[t])
	# 멱등성 결과는 최근 200건만 보관 (실제 서버의 보존 기간·TTL 은 미정)
	var keys := _results.keys()
	while keys.size() > 200:
		_results.erase(keys.pop_front())
	f.store_string(JSON.stringify({"balance": str(balance), "inventory": inv, "upgrades": upg, "results": _results,
		"market": market_prices()}))


func load_saved() -> void:
	if save_path == "" or not FileAccess.file_exists(save_path):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if typeof(d) != TYPE_DICTIONARY:
		return
	var b: Variant = BackendResult.parse_decimal_int(d.get("balance"))
	if b != null:
		balance = b
	inventory.clear()
	for id in d.get("inventory", {}):
		var q: Variant = BackendResult.parse_decimal_int(d["inventory"][id])
		if q != null:
			inventory[id] = q
	for t in d.get("upgrades", {}):
		var s: Variant = BackendResult.parse_decimal_int(d["upgrades"][t])
		if s != null:
			upgrades[t] = s
	var saved_market: Variant = d.get("market", {})
	if typeof(saved_market) == TYPE_DICTIONARY:
		for id in saved_market:
			var p: Variant = BackendResult.parse_decimal_int(saved_market[id])
			if p != null and market.has(id):
				market[id] = p
	var res: Variant = d.get("results", {})
	_results = res if typeof(res) == TYPE_DICTIONARY else {}
