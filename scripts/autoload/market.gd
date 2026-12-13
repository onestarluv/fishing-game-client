extends Node
## 실시간 물고기 시세 (자동 로드 Market).
##
## 서버는 1분마다 WebSocket 으로 {"type":"market","prices":{"branch":"1","catfish":"28",…}} 를 모든 접속자에게 보낸다
## (fishing-game-server src/entry/market.py). 값은 10진 문자열이다.
## 첫 시세를 받기 전에는 data/fish.json 의 기준가(base_price)를 보여 주고 "기준가"임을 표시한다.
## 실제 판매 단가는 언제나 판매 응답의 unitPrice 다. 여기 값은 표시·예상 금액용이다.

signal updated

var prices: Dictionary = {}          # fishId -> 현재 시세 (int)
var previous: Dictionary = {}        # fishId -> 직전 시세 (직전 갱신과 비교한 등락)
var live: bool = false               # 서버 시세를 한 번이라도 받았는지
var updated_at: int = 0              # 마지막 갱신 시각 (unix 초, 이 기기 시계)
var update_count: int = 0


func _ready() -> void:
	Account.changed.connect(reset)


## 계정을 바꾸거나 방을 나가면 다시 기준가부터
func reset() -> void:
	prices.clear()
	previous.clear()
	live = false
	updated_at = 0
	update_count = 0
	updated.emit()


## market 메시지의 prices 를 반영한다. 반환: 반영한 물고기 수 (모르는 ID·잘못된 숫자는 건너뜀)
func apply_prices(raw: Variant) -> int:
	if typeof(raw) != TYPE_DICTIONARY:
		return 0
	var n := 0
	for id in raw:
		if not FishDB.has_fish(str(id)):
			continue
		var p: Variant = BackendResult.parse_decimal_int(raw[id])
		if p == null:
			continue
		previous[id] = int(prices.get(id, FishDB.get_fish(id).base_price))
		prices[id] = p
		n += 1
	if n > 0:
		live = true
		updated_at = int(Time.get_unix_time_from_system())
		update_count += 1
		updated.emit()
	return n


## 지금 보여 줄 가격. 시세를 받기 전이면 기준가.
func price_of(fish_id: String) -> int:
	if prices.has(fish_id):
		return int(prices[fish_id])
	var f := FishDB.get_fish(fish_id)
	return f.base_price if f != null else 0


func has_live_price(fish_id: String) -> bool:
	return prices.has(fish_id)


## 기준가 대비 등락률(%)
func change_vs_base(fish_id: String) -> float:
	var f := FishDB.get_fish(fish_id)
	if f == null or f.base_price <= 0:
		return 0.0
	return 100.0 * (price_of(fish_id) - f.base_price) / float(f.base_price)


## 직전 갱신 대비 차이 (처음 받은 시세면 기준가 대비)
func delta_prev(fish_id: String) -> int:
	if not prices.has(fish_id):
		return 0
	return int(prices[fish_id]) - int(previous.get(fish_id, prices[fish_id]))


## 판매 예상 금액 (int64 넘침 방지)
func expected_total(fish_id: String, quantity: int) -> int:
	var unit := price_of(fish_id)
	if unit > 0 and quantity > 9223372036854775807 / unit:
		return 9223372036854775807
	return unit * quantity


func age_text() -> String:
	if not live:
		return "시세 수신 전 · 기준가 표시 중"
	var sec := int(Time.get_unix_time_from_system()) - updated_at
	var clock := Time.get_time_string_from_unix_time(updated_at + _tz_offset()).substr(0, 5)
	if sec < 10:
		return "%s 갱신 · 방금" % clock
	if sec < 60:
		return "%s 갱신 · %d초 전" % [clock, sec]
	return "%s 갱신 · %d분 전" % [clock, sec / 60]


static func _tz_offset() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0)) * 60
