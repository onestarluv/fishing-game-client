class_name MockPresence
extends Node
## 오프라인 프레즌스 서버 흉내. 봇 플레이어들이 같은 선착장에서 낚시하고, 가끔 들어오고 나간다.
## 실제 서버처럼 내 낚시 보상이 커밋되면(Backend.fish 성공) 방 전체에 catch 를 알린다.

const ADJECTIVES := ["졸린", "새벽", "느긋한", "재빠른", "운좋은", "조용한", "배고픈", "꼼꼼한", "수상한", "용감한"]
const NOUNS := ["강태공", "낚시꾼", "갈매기", "선장", "어부", "찌", "뜰채", "미끼", "릴", "구명조끼"]

var bot_count: int = 7
var _lobby: Node
var _local_id: String = ""
var _bots: Dictionary = {}      # id -> {info, timer, phase}
var _join_leave_cd: float = 25.0
var rng := RandomNumberGenerator.new()


func open(lobby: Node) -> void:
	_lobby = lobby
	rng.randomize()
	for i in bot_count:
		_spawn_bot()
	Backend.request_finished.connect(_on_backend_finished)


func close() -> void:
	if Backend.request_finished.is_connected(_on_backend_finished):
		Backend.request_finished.disconnect(_on_backend_finished)


func send(msg: Dictionary) -> void:
	match str(msg.get("type", "")):
		"join":
			_local_id = "p-%06x" % (rng.randi() & 0xffffff)
			var you := {"id": _local_id, "name": str(msg.get("name", "나")), "look": int(msg.get("look", 0)),
				"spot": _free_spot_near(Lobby.SPOTS_PER_ROW / 2), "state": "idle"}
			var others := []
			for id in _bots:
				others.append(_bots[id]["info"].duplicate())
			_deliver({"type": "welcome", "you": you, "players": others})
		"move":
			var spot := int(msg.get("spot", -1))
			if spot < 0 or spot >= Lobby.SPOT_COUNT or _owner(spot) != "":
				_deliver({"type": "error", "code": "spot_taken"})
			else:
				_deliver({"type": "moved", "id": _local_id, "spot": spot})
		"state":
			_deliver({"type": "state", "id": _local_id, "state": str(msg.get("state", "idle"))})


func _deliver(msg: Dictionary) -> void:
	# 네트워크처럼 다음 프레임에 도착
	_lobby.receive.call_deferred(msg)


func _on_backend_finished(res: BackendResult) -> void:
	if res.operation == "fish" and res.ok and _local_id != "":
		_deliver({"type": "catch", "id": _local_id, "fishId": res.get_str("fishId")})


# --- 봇 -------------------------------------------------------------------

func _spawn_bot() -> String:
	var spot := _free_spot_near(rng.randi_range(0, Lobby.SPOT_COUNT - 1))
	if spot < 0:
		return ""
	var id := "bot-%06x" % (rng.randi() & 0xffffff)
	var bot_name := "%s %s" % [ADJECTIVES[rng.randi() % ADJECTIVES.size()], NOUNS[rng.randi() % NOUNS.size()]]
	var info := {"id": id, "name": bot_name, "look": rng.randi() % 8, "spot": spot, "state": "idle"}
	_bots[id] = {"info": info, "timer": rng.randf_range(0.5, 4.0), "phase": "idle"}
	return id


func _process(delta: float) -> void:
	if _local_id == "":
		return
	for id in _bots.keys():
		var b: Dictionary = _bots[id]
		b["timer"] -= delta
		if b["timer"] <= 0.0:
			_advance_bot(id, b)
	_join_leave_cd -= delta
	if _join_leave_cd <= 0.0:
		_join_leave_cd = rng.randf_range(20.0, 45.0)
		if _bots.size() > 2 and rng.randf() < 0.5:
			var leaving: String = _bots.keys()[rng.randi() % _bots.size()]
			_bots.erase(leaving)
			_deliver({"type": "left", "id": leaving})
		else:
			var new_id := _spawn_bot()
			if new_id != "":
				_deliver({"type": "joined", "player": _bots[new_id]["info"].duplicate()})


func _advance_bot(id: String, b: Dictionary) -> void:
	var next := "idle"
	var wait := 1.0
	match b["phase"]:
		"idle":
			next = "casting"; wait = 0.7
		"casting":
			next = "waiting"; wait = rng.randf_range(2.0, 7.0)
		"waiting":
			next = "bite"; wait = 0.6
		"bite":
			next = "reeling" if rng.randf() < 0.8 else "idle"
			wait = rng.randf_range(2.0, 5.0) if next == "reeling" else rng.randf_range(1.5, 4.0)
		"reeling":
			if rng.randf() < 0.7:
				next = "caught"; wait = 1.5
				var f := FishDB.draw_weighted(rng)
				if f != null:
					_deliver({"type": "catch", "id": id, "fishId": f.id})
			else:
				next = "idle"; wait = rng.randf_range(1.5, 4.0)
		"caught":
			next = "idle"; wait = rng.randf_range(1.0, 5.0)
	b["phase"] = next
	b["timer"] = wait
	b["info"]["state"] = next
	_deliver({"type": "state", "id": id, "state": next})


func _owner(spot: int) -> String:
	for id in _bots:
		if int(_bots[id]["info"]["spot"]) == spot:
			return id
	if _local_id != "" and _lobby.players.has(_local_id) and int(_lobby.players[_local_id].get("spot", -1)) == spot:
		return _local_id
	return ""


func _free_spot_near(center: int) -> int:
	for d in Lobby.SPOT_COUNT:
		for s in [center + d, center - d]:
			if s >= 0 and s < Lobby.SPOT_COUNT and _owner(s) == "":
				return s
	return -1
