class_name MockPresence
extends Node
## 오프라인 프레즌스 서버 흉내. 봇 플레이어들이 같은 맵을 걸어 다니며 바닷가에서 낚시하고,
## 가끔 마을에 들렀다 오고, 가끔 들어오고 나간다.
## 실제 서버처럼 내 낚시 보상이 커밋되면(Backend.fish 성공) 방 전체에 catch 를 알리고,
## 희귀어(starlight_koi·golden_carp)면 rare_catch 를, 1분마다(설정) 목업 시세로 market 을 보낸다.
## 온라인 모드에서는 쓰지 않는다(봇이 나타나지 않는다).

const ADJECTIVES := ["졸린", "새벽", "느긋한", "재빠른", "운좋은", "조용한", "배고픈", "꼼꼼한", "수상한", "용감한"]
const NOUNS := ["강태공", "낚시꾼", "갈매기", "선장", "어부", "찌", "뜰채", "미끼", "릴", "구명조끼"]
const WALK_SPEED := 52.0
const MOVE_SEND_SEC := 0.15

var bot_count: int = 7
var world: WorldMap = null
var market_interval_sec: float = 60.0
var first_market_sec: float = 8.0
var _market_t: float = 0.0
var _local_name: String = ""
var _lobby: Node
var _local_id: String = ""
var _local_pos: Vector2 = Vector2.ZERO
## id -> {info, pos, mode, path, path_i, timer, phase, casts, spot, send_t}
##   mode: walk(길 따라 이동) · fish(낚시 중) · rest(마을에서 쉬는 중)
var _bots: Dictionary = {}
var _taken_spots: Dictionary = {}   # world.fishing_spots 번호 -> bot id
var _join_leave_cd: float = 25.0
var rng := RandomNumberGenerator.new()


func open(lobby: Node) -> void:
	_lobby = lobby
	_market_t = first_market_sec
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
			# 서버처럼: 같은 연결의 재입장은 같은 ID 로 이름·외형만 바꾸고 위치는 시작점으로 되돌린다
			if _local_id == "":
				_local_id = "p-%06x" % (rng.randi() & 0xffffff)
			_local_pos = world.spawn_px if world != null else Vector2(320, 180)
			_local_name = str(msg.get("name", "")).substr(0, Nickname.MAX_LEN)
			if _local_name == "":
				_local_name = "낚시꾼" + _local_id.right(4)
			var you := {"id": _local_id, "name": _local_name, "look": clampi(int(msg.get("look", 0)), 0, 7),
				"x": _local_pos.x, "y": _local_pos.y, "dir": 3, "state": "idle"}
			var others := []
			for id in _bots:
				others.append(_bots[id]["info"].duplicate())
			_deliver({"type": "welcome", "you": you, "players": others})
		"move":
			# 서버 쪽 검사 흉내: 숫자이고 맵 안이어야 한다. 보낸 사람에게는 되돌려 보내지 않는다.
			var x: Variant = msg.get("x")
			var y: Variant = msg.get("y")
			if typeof(x) not in [TYPE_INT, TYPE_FLOAT] or typeof(y) not in [TYPE_INT, TYPE_FLOAT]:
				_deliver({"type": "error", "code": "invalid_move"})
				return
			var p := Vector2(float(x), float(y))
			if world != null and not Rect2(Vector2.ZERO, world.size_px()).has_point(p):
				_deliver({"type": "error", "code": "invalid_move"})
				return
			_local_pos = p
		"state":
			_deliver({"type": "state", "id": _local_id, "state": str(msg.get("state", "idle"))})


## 테스트용: 서버가 알고 있는 내 위치
func local_position() -> Vector2:
	return _local_pos


func _deliver(msg: Dictionary) -> void:
	# 네트워크처럼 다음 프레임에 도착
	_lobby.receive.call_deferred(msg)


func _on_backend_finished(res: BackendResult) -> void:
	if res.operation == "fish" and res.ok and _local_id != "":
		var fish_id := res.get_str("fishId")
		_deliver({"type": "catch", "id": _local_id, "fishId": fish_id})
		if GameState.is_rare(fish_id):
			_deliver({"type": "rare_catch", "name": _local_name, "fishId": fish_id})


## 테스트용: 지금 바로 시세를 한 번 갱신해 보낸다
func push_market() -> void:
	if Backend.mock != null:
		_deliver({"type": "market", "prices": Backend.mock.tick_market()})


# --- 봇 -------------------------------------------------------------------

func _spawn_bot() -> String:
	var id := "bot-%06x" % (rng.randi() & 0xffffff)
	var bot_name := "%s %s" % [ADJECTIVES[rng.randi() % ADJECTIVES.size()], NOUNS[rng.randi() % NOUNS.size()]]
	var b := {"mode": "rest", "path": PackedVector2Array(), "path_i": 0, "timer": rng.randf_range(0.5, 3.0),
		"phase": "idle", "casts": 0, "spot": -1, "send_t": 0.0}
	var pos := Vector2(320, 180)
	var dir := 3
	if world != null:
		# 처음에는 대부분 바닷가 낚시 자리에서, 일부는 마을에서 시작
		var spot := _pick_free_spot(id) if rng.randf() < 0.7 else -1
		if spot >= 0:
			pos = world.fishing_spots[spot]["pos"]
			dir = world.fishing_spots[spot]["dir"]
			b["mode"] = "fish"
			b["spot"] = spot
			b["casts"] = rng.randi_range(2, 5)
		else:
			pos = world.random_walkable_in_zone("항구 마을", rng)
	b["info"] = {"id": id, "name": bot_name, "look": rng.randi() % 8, "x": pos.x, "y": pos.y, "dir": dir, "state": "idle"}
	b["pos"] = pos
	_bots[id] = b
	return id


func _pick_free_spot(bot_id: String) -> int:
	if world == null or world.fishing_spots.is_empty():
		return -1
	for i in 30:
		var s := rng.randi() % world.fishing_spots.size()
		if _taken_spots.has(s):
			continue
		# 다른 봇과 너무 붙지 않게
		var p: Vector2 = world.fishing_spots[s]["pos"]
		var crowded := false
		for t in _taken_spots:
			if (world.fishing_spots[t]["pos"] as Vector2).distance_to(p) < 28.0:
				crowded = true
				break
		if crowded:
			continue
		_taken_spots[s] = bot_id
		return s
	return -1


func _release_spot(b: Dictionary) -> void:
	if int(b["spot"]) >= 0:
		_taken_spots.erase(int(b["spot"]))
	b["spot"] = -1


func _process(delta: float) -> void:
	if _local_id == "":
		return
	if market_interval_sec > 0.0:
		_market_t -= delta
		if _market_t <= 0.0:
			_market_t = market_interval_sec
			push_market()
	for id in _bots.keys():
		_update_bot(id, _bots[id], delta)
	_join_leave_cd -= delta
	if _join_leave_cd <= 0.0:
		_join_leave_cd = rng.randf_range(20.0, 45.0)
		if _bots.size() > 2 and rng.randf() < 0.5:
			var leaving: String = _bots.keys()[rng.randi() % _bots.size()]
			_release_spot(_bots[leaving])
			_bots.erase(leaving)
			_deliver({"type": "left", "id": leaving})
		else:
			var new_id := _spawn_bot()
			_deliver({"type": "joined", "player": _bots[new_id]["info"].duplicate()})


func _update_bot(id: String, b: Dictionary, delta: float) -> void:
	match b["mode"]:
		"walk":
			_walk(id, b, delta)
		"rest":
			b["timer"] -= delta
			if b["timer"] <= 0.0:
				_go_fishing(id, b)
		"fish":
			b["timer"] -= delta
			if b["timer"] <= 0.0:
				_advance_fishing(id, b)


func _walk(id: String, b: Dictionary, delta: float) -> void:
	var path: PackedVector2Array = b["path"]
	var i: int = b["path_i"]
	var pos: Vector2 = b["pos"]
	if i >= path.size():
		_arrive(id, b)
		return
	var target := path[i]
	var step := WALK_SPEED * delta
	var v := target - pos
	if v.length() <= step:
		pos = target
		b["path_i"] = i + 1
	else:
		pos += v.normalized() * step
	if absf(v.x) > absf(v.y):
		b["info"]["dir"] = 0 if v.x > 0 else 2
	elif v.length() > 0.01:
		b["info"]["dir"] = 3 if v.y > 0 else 1
	b["pos"] = pos
	b["send_t"] -= delta
	if b["send_t"] <= 0.0:
		b["send_t"] = MOVE_SEND_SEC
		_send_bot_move(id, b, true)


func _send_bot_move(id: String, b: Dictionary, moving: bool) -> void:
	var pos: Vector2 = b["pos"]
	b["info"]["x"] = pos.x
	b["info"]["y"] = pos.y
	_deliver({"type": "moved", "id": id, "x": pos.x, "y": pos.y, "dir": b["info"]["dir"], "moving": moving})


func _arrive(id: String, b: Dictionary) -> void:
	if int(b["spot"]) >= 0:
		b["info"]["dir"] = world.fishing_spots[b["spot"]]["dir"]
		b["mode"] = "fish"
		b["phase"] = "idle"
		b["casts"] = rng.randi_range(2, 5)
		b["timer"] = rng.randf_range(0.5, 2.0)
	else:
		b["mode"] = "rest"
		b["timer"] = rng.randf_range(3.0, 8.0)   # 마을에서 팔고 구경하는 시간
	_send_bot_move(id, b, false)


func _go_fishing(id: String, b: Dictionary) -> void:
	if world == null:
		b["mode"] = "fish"
		b["timer"] = 1.0
		return
	var spot := _pick_free_spot(id)
	if spot < 0:
		b["timer"] = rng.randf_range(2.0, 5.0)
		return
	var path := world.find_path(b["pos"], world.fishing_spots[spot]["pos"])
	if path.is_empty():
		_taken_spots.erase(spot)
		b["timer"] = rng.randf_range(2.0, 5.0)
		return
	b["spot"] = spot
	_start_walk(b, path)


func _go_to_town(_id: String, b: Dictionary) -> void:
	_release_spot(b)
	if world == null:
		b["mode"] = "rest"
		b["timer"] = 3.0
		return
	var dest := world.random_walkable_in_zone("항구 마을", rng)
	var path := world.find_path(b["pos"], dest)
	if path.is_empty():
		b["mode"] = "rest"
		b["timer"] = 2.0
		return
	_start_walk(b, path)


func _start_walk(b: Dictionary, path: PackedVector2Array) -> void:
	b["mode"] = "walk"
	b["path"] = path
	b["path_i"] = 0
	b["send_t"] = 0.0


func _advance_fishing(id: String, b: Dictionary) -> void:
	var next := "idle"
	var wait := 1.0
	match b["phase"]:
		"idle":
			if int(b["casts"]) <= 0:
				# 다 낚았으면 마을에 팔러 가거나 다른 자리로
				if world != null and rng.randf() < 0.45:
					_go_to_town(id, b)
				elif world != null:
					_release_spot(b)
					b["mode"] = "rest"
					b["timer"] = 0.1
				else:
					b["casts"] = rng.randi_range(2, 5)
					b["timer"] = 1.0
				return
			next = "casting"; wait = 0.7
			b["casts"] = int(b["casts"]) - 1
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
					if GameState.is_rare(f.id):
						_deliver({"type": "rare_catch", "name": b["info"]["name"], "fishId": f.id})
			else:
				next = "idle"; wait = rng.randf_range(1.5, 4.0)
		"caught":
			next = "idle"; wait = rng.randf_range(1.0, 5.0)
	b["phase"] = next
	b["timer"] = wait
	if next == "casting":
		_send_bot_move(id, b, false)   # 낚시 방향을 확실히 알린다
	b["info"]["state"] = next
	_deliver({"type": "state", "id": id, "state": next})
