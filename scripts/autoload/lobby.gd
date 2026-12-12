extends Node
## 같은 선착장(방)에 있는 플레이어들의 실시간 상태 (자동 로드 Lobby).
##
## 낚시 판정·보상은 Backend(HTTP/Lambda)가, "누가 어디서 무엇을 하는지"는 Lobby(실시간 채널)가 맡는다.
## 전송 계층은 둘이고 메시지 형식은 같다:
##   - MockPresence      오프라인. 가짜 플레이어(봇)가 함께 낚시한다
##   - WebSocketPresence 온라인. [presence] url 로 접속 (서버 쪽 구현·형식은 팀 합의 대상 — README 참고)
##
## 메시지 (JSON 객체, 제안안)
##   클라 → 서버: {type:"join", room, name, look} · {type:"move", spot} · {type:"state", state}
##   서버 → 클라: {type:"welcome", you:{...}, players:[...]} · {type:"joined", player} · {type:"left", id}
##               {type:"moved", id, spot} · {type:"state", id, state} · {type:"catch", id, fishId}
##               {type:"error", code}
##   player = {id, name, look, spot, state}
## catch 는 클라이언트가 보내지 않는다. 서버가 낚시 보상을 커밋한 뒤 방 전체에 알린다(조작 방지).

signal connection_changed(connected: bool, text: String)
signal player_joined(info: Dictionary)
signal player_left(id: String)
signal player_moved(id: String, spot: int)
signal player_state_changed(id: String, state: String)
signal catch_announced(id: String, fish_id: String)
signal server_error(code: String)

const CONFIG_PATH := "res://config/backend.cfg"
const LOCAL_CONFIG_PATH := "res://config/backend.local.cfg"
const SPOTS_PER_ROW := 16
const ROWS := 2                    # 선착장 줄 수 (위·아래)
const SPOT_COUNT := SPOTS_PER_ROW * ROWS

var players: Dictionary = {}       # id -> {id, name, look, spot, state}
var local_id: String = ""
var room: String = "pier-1"
var ws_url: String = "ws://127.0.0.1:8081"
var player_name: String = ""
var bot_count: int = 12
var connected: bool = false
var _transport: Node = null


func _ready() -> void:
	for path in [CONFIG_PATH, LOCAL_CONFIG_PATH]:
		var cfg := ConfigFile.new()
		if cfg.load(path) == OK:
			room = str(cfg.get_value("presence", "room", room))
			ws_url = str(cfg.get_value("presence", "url", ws_url))
			player_name = str(cfg.get_value("presence", "player_name", player_name))
			bot_count = int(cfg.get_value("mock", "bot_count", bot_count))
	if player_name.strip_edges() == "":
		player_name = "낚시꾼%04d" % (randi() % 10000)


## 선착장에 들어간다. 오프라인이면 목업, 온라인이면 WebSocket.
func join() -> void:
	leave()
	if Backend.is_offline():
		var mock := MockPresence.new()
		mock.bot_count = bot_count
		_transport = mock
	else:
		var ws := WebSocketPresence.new()
		ws.url = ws_url
		_transport = ws
	add_child(_transport)
	_transport.open(self)
	send({"type": "join", "room": room, "name": player_name, "look": randi() % 8})


func leave() -> void:
	if _transport != null:
		_transport.close()
		_transport.queue_free()
		_transport = null
	for id in players.keys():
		player_left.emit(id)
	players.clear()
	local_id = ""
	connected = false


func is_mock() -> bool:
	return _transport is MockPresence


func send(msg: Dictionary) -> void:
	if _transport != null:
		_transport.send(msg)


func request_move(spot: int) -> void:
	send({"type": "move", "spot": spot})


func set_local_state(state: String) -> void:
	if players.has(local_id):
		players[local_id]["state"] = state
	send({"type": "state", "state": state})


func local_info() -> Dictionary:
	return players.get(local_id, {})


func spot_owner(spot: int) -> String:
	for id in players:
		if int(players[id].get("spot", -1)) == spot:
			return id
	return ""


## 같은 줄에서 from 의 dir(+1/-1) 방향으로 가장 가까운 빈자리. 없으면 -1.
func next_free_spot(from: int, dir: int) -> int:
	var row := from / SPOTS_PER_ROW
	var s := from + dir
	while s >= row * SPOTS_PER_ROW and s < (row + 1) * SPOTS_PER_ROW:
		if spot_owner(s) == "":
			return s
		s += dir
	return -1


## 다른 줄(dir_row = +1 아래 / -1 위)에서 같은 칸에 가장 가까운 빈자리. 없으면 -1.
func free_spot_other_row(from: int, dir_row: int) -> int:
	var row := from / SPOTS_PER_ROW + dir_row
	if row < 0 or row >= ROWS:
		return -1
	var col := from % SPOTS_PER_ROW
	for d in SPOTS_PER_ROW:
		for c in [col + d, col - d]:
			if c >= 0 and c < SPOTS_PER_ROW and spot_owner(row * SPOTS_PER_ROW + c) == "":
				return row * SPOTS_PER_ROW + c
	return -1


func display_name_of(id: String) -> String:
	return str(players.get(id, {}).get("name", "???"))


## 전송 계층이 서버 메시지를 넘겨주는 곳
func receive(msg: Variant) -> void:
	if typeof(msg) != TYPE_DICTIONARY:
		return
	match str(msg.get("type", "")):
		"welcome":
			var you: Variant = msg.get("you")
			if typeof(you) != TYPE_DICTIONARY:
				return
			local_id = str(you.get("id", ""))
			connected = true
			connection_changed.emit(true, "접속됨")
			for p in msg.get("players", []):
				_add_player(p)
			_add_player(you)
		"joined":
			_add_player(msg.get("player"))
		"left":
			var id := str(msg.get("id", ""))
			if players.erase(id):
				player_left.emit(id)
		"moved":
			var id := str(msg.get("id", ""))
			if players.has(id):
				players[id]["spot"] = int(msg.get("spot", -1))
				player_moved.emit(id, players[id]["spot"])
		"state":
			var id := str(msg.get("id", ""))
			if players.has(id):
				players[id]["state"] = str(msg.get("state", "idle"))
				player_state_changed.emit(id, players[id]["state"])
		"catch":
			var id := str(msg.get("id", ""))
			var fish_id := str(msg.get("fishId", ""))
			if players.has(id) and FishDB.has_fish(fish_id):
				catch_announced.emit(id, fish_id)
		"error":
			server_error.emit(str(msg.get("code", "unknown")))


func transport_closed(text: String) -> void:
	# 다시 연결되면 welcome 으로 전체 목록을 다시 받는다
	for id in players.keys():
		player_left.emit(id)
	players.clear()
	local_id = ""
	connected = false
	connection_changed.emit(false, text)


func _add_player(p: Variant) -> void:
	if typeof(p) != TYPE_DICTIONARY or str(p.get("id", "")) == "":
		return
	var info := {
		"id": str(p["id"]),
		"name": str(p.get("name", "???")),
		"look": int(p.get("look", 0)),
		"spot": int(p.get("spot", -1)),
		"state": str(p.get("state", "idle")),
	}
	var is_new := not players.has(info["id"])
	players[info["id"]] = info
	if is_new:
		player_joined.emit(info)
