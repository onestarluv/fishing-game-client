extends Node
## 랭킹 (자동 로드 Ranking).
##
## 두 범위를 따로 다룬다.
##   room   지금 이 방(harbor-1)에 접속한 뒤 WebSocket catch 이벤트로 센 순위. 낚은 수·희귀어 수만 가능.
##          서버가 알려 주는 것은 catch(id, fishId) 뿐이라 판매·강화·도감은 방 순위가 없다.
##   global 전체 누적 순위. 서버 랭킹 API 가 없어서 온라인은 "준비 중", 오프라인은 테스트 데이터(표시함).
## 내 기록(누적)은 GameState.records 로 계정별로 기기에 저장한다.

signal room_updated

const KINDS: Array[String] = ["catches", "rare", "earnings", "rod", "dex"]
const KIND_INFO := {
	"catches": {"title": "물고기", "long": "누적 물고기 획득 수", "room": true},
	"rare": {"title": "희귀어", "long": "희귀 물고기 획득 수", "room": true},
	"earnings": {"title": "판매 수익", "long": "누적 판매 수익", "room": false},
	"rod": {"title": "낚싯대", "long": "낚싯대 강화 단계", "room": false},
	"dex": {"title": "도감", "long": "도감 달성률", "room": false},
}

var room_stats: Dictionary = {}     # player id -> {name, look, catches, rare, here, is_me}
var room_since: int = 0
var global_provider: RankingProvider


func _ready() -> void:
	Lobby.room_joined.connect(reset_room)
	Lobby.catch_announced.connect(_on_catch)
	Lobby.player_joined.connect(_on_player_seen)
	Lobby.player_updated.connect(_on_player_seen)
	Lobby.player_left.connect(_on_player_left)
	Account.changed.connect(func():
		reset_room()
		setup_provider())
	setup_provider()


func setup_provider() -> void:
	global_provider = MockRankingProvider.new() if Backend.is_offline() else ServerRankingProvider.new()


func reset_room() -> void:
	room_stats.clear()
	room_since = int(Time.get_unix_time_from_system())
	room_updated.emit()


static func supports_room(kind: String) -> bool:
	return bool(KIND_INFO.get(kind, {}).get("room", false))


## 값 표시 (단위 포함)
static func format_value(kind: String, value: int) -> String:
	match kind:
		"catches", "rare":
			return "%d마리" % value
		"earnings":
			return "%sG" % _group(value)
		"rod":
			return "Lv.%d" % value
		"dex":
			var total := FishDB.fish_list.size()
			return "%d/%d (%d%%)" % [value, total, roundi(100.0 * value / maxf(1.0, total))]
	return str(value)


static func _group(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if v < 0 else "") + s + out


## 한 페이지 가져오기. scope = "room" | "global"
func fetch(kind: String, scope: String, page: int, page_size: int) -> Dictionary:
	if scope == "room":
		if not supports_room(kind):
			return RankingProvider.result("not_available", [], 0, {"rank": -1, "value": GameState.record_value(kind)},
				"이 방 순위는 낚시 기록만 셀 수 있어요")
		return _room_page(kind, page, page_size)
	if global_provider == null:
		setup_provider()
	return await global_provider.fetch(kind, page, page_size)


func _room_page(kind: String, page: int, page_size: int) -> Dictionary:
	var field := "catches" if kind == "catches" else "rare"
	var rows: Array = []
	var me_listed := false
	for id in room_stats:
		var s: Dictionary = room_stats[id]
		var is_me: bool = id == Lobby.local_id
		if int(s[field]) <= 0 and not is_me:
			continue
		me_listed = me_listed or is_me
		rows.append({"name": s["name"] + ("" if s["here"] else " (퇴장)"), "look": s["look"], "value": int(s[field]), "is_me": is_me})
	if not me_listed and Lobby.local_id != "":
		rows.append({"name": Account.nickname(), "look": Account.look(), "value": 0, "is_me": true})
	var clock := Time.get_time_string_from_unix_time(room_since + Market._tz_offset()).substr(0, 5)
	return RankingProvider.paginate(RankingProvider.rank_sorted(rows), page, page_size,
		"%s 방 · %s 접속 이후 실시간 집계" % [Lobby.room, clock])


func _on_catch(id: String, fish_id: String) -> void:
	var s := _stat(id)
	s["catches"] = int(s["catches"]) + 1
	if GameState.is_rare(fish_id):
		s["rare"] = int(s["rare"]) + 1
	room_updated.emit()


func _on_player_seen(info: Dictionary) -> void:
	if room_stats.has(info["id"]):
		room_stats[info["id"]]["name"] = info["name"]
		room_stats[info["id"]]["look"] = info["look"]
		room_stats[info["id"]]["here"] = true


func _on_player_left(id: String) -> void:
	if room_stats.has(id):
		room_stats[id]["here"] = false


func _stat(id: String) -> Dictionary:
	if not room_stats.has(id):
		var p: Dictionary = Lobby.players.get(id, {})
		room_stats[id] = {"name": str(p.get("name", "???")), "look": int(p.get("look", 0)), "catches": 0, "rare": 0, "here": true}
	return room_stats[id]
