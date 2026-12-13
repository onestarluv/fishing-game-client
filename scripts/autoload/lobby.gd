extends Node
## 같은 맵(방)에 있는 플레이어들의 실시간 상태 (자동 로드 Lobby).
##
## 낚시 판정·보상은 Backend(HTTP/Lambda)가, "누가 어디서 무엇을 하는지"는 Lobby(실시간 채널)가 맡는다.
## 전송 계층은 둘이고 메시지 형식은 같다:
##   - MockPresence      오프라인. 가짜 플레이어(봇)가 맵을 돌아다니며 낚시한다
##   - WebSocketPresence 온라인. [presence] url 로 접속 (서버 쪽 구현·형식은 팀 합의 대상 — README 참고)
##
## 메시지 (JSON 객체, 제안안)
##   클라 → 서버: {type:"join", room, name, look}
##               {type:"move", x, y, dir, moving}      (내 위치. 움직이는 동안 초당 최대 10번)
##               {type:"state", state}                  (idle / charging / casting / waiting / bite / reeling / caught)
##   서버 → 클라: {type:"welcome", you:{...}, players:[...]} · {type:"joined", player} · {type:"left", id}
##               {type:"moved", id, x, y, dir, moving} · {type:"state", id, state} · {type:"catch", id, fishId}
##               {type:"error", code}
##   player = {id, name, look, x, y, dir, state}      x, y = 발 위치(px), dir = 0 오른쪽 · 1 위 · 2 왼쪽 · 3 아래
## 내 위치는 클라이언트가 정하고(서버는 범위만 검사해 다른 사람에게 전달), 서버가 보낸 moved 중 내 것은 무시한다.
## catch 는 클라이언트가 보내지 않는다. 서버가 낚시 보상을 커밋한 뒤 방 전체에 알린다(조작 방지).

signal connection_changed(connected: bool, text: String)
signal player_joined(info: Dictionary)
signal local_name_changed(nickname: String)
signal player_left(id: String)
signal player_moved(id: String, pos: Vector2, dir: int, moving: bool)
signal player_state_changed(id: String, state: String)
signal catch_announced(id: String, fish_id: String)
signal server_error(code: String)

const CONFIG_PATH := "res://config/backend.cfg"
const LOCAL_CONFIG_PATH := "res://config/backend.local.cfg"
const NAME_PATH := "user://nickname.cfg"
const NAME_LIMIT := 10

var players: Dictionary = {}       # id -> {id, name, look, pos: Vector2, dir, moving, state}
var local_id: String = ""
var room: String = "harbor-1"
var ws_url: String = "ws://127.0.0.1:8081"
var player_name: String = ""
var has_nickname := false
var bot_count: int = 12
var connected: bool = false
var world: WorldMap = null         # 목업 봇이 길을 찾을 맵
var _transport: Node = null


func _ready() -> void:
	for path in [CONFIG_PATH, LOCAL_CONFIG_PATH]:
		var cfg := ConfigFile.new()
		if cfg.load(path) == OK:
			room = str(cfg.get_value("presence", "room", room))
			ws_url = str(cfg.get_value("presence", "url", ws_url))
			player_name = str(cfg.get_value("presence", "player_name", player_name))
			bot_count = int(cfg.get_value("mock", "bot_count", bot_count))
	if GameState.persist:
		var config := ConfigFile.new()
		if config.load(NAME_PATH) == OK:
			var saved: Variant = config.get_value("player", "nickname", "")
			if saved is String and valid_nickname(saved):
				player_name = saved.strip_edges()
				has_nickname = true


func valid_nickname(value: String) -> bool:
	var trimmed := value.strip_edges()
	return not trimmed.is_empty() and trimmed.length() <= NAME_LIMIT and trimmed == trimmed.strip_escapes()


func set_nickname(value: String) -> bool:
	if not valid_nickname(value):
		return false
	player_name = value.strip_edges()
	has_nickname = true
	if is_mock() and players.has(local_id):
		players[local_id]["name"] = player_name
		local_name_changed.emit(player_name)
	if GameState.persist:
		var config := ConfigFile.new()
		config.set_value("player", "nickname", player_name)
		if config.save(NAME_PATH) != OK:
			push_warning("닉네임을 저장하지 못했습니다.")
			return false
	return true


## 맵에 들어간다. 오프라인이면 목업, 온라인이면 WebSocket.
func join(p_world: WorldMap = null) -> void:
	leave()
	world = p_world
	if Backend.is_offline():
		var mock := MockPresence.new()
		mock.bot_count = bot_count
		mock.world = world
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


func transport() -> Node:
	return _transport


func send(msg: Dictionary) -> void:
	if _transport != null:
		_transport.send(msg)


## 내 위치 알리기. 보내는 빈도 조절은 부르는 쪽(world_scene)이 한다.
func send_move(pos: Vector2, dir: int, moving: bool) -> void:
	if players.has(local_id):
		players[local_id]["pos"] = pos
		players[local_id]["dir"] = dir
		players[local_id]["moving"] = moving
	send({"type": "move", "x": snappedf(pos.x, 0.1), "y": snappedf(pos.y, 0.1), "dir": dir, "moving": moving})


func set_local_state(state: String) -> void:
	if players.has(local_id):
		players[local_id]["state"] = state
	send({"type": "state", "state": state})


func local_info() -> Dictionary:
	return players.get(local_id, {})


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
			if players.has(id) and id != local_id:
				var p: Dictionary = players[id]
				p["pos"] = Vector2(float(msg.get("x", p["pos"].x)), float(msg.get("y", p["pos"].y)))
				p["dir"] = clampi(int(msg.get("dir", p["dir"])), 0, 3)
				p["moving"] = bool(msg.get("moving", false))
				player_moved.emit(id, p["pos"], p["dir"], p["moving"])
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
		"pos": Vector2(float(p.get("x", 0.0)), float(p.get("y", 0.0))),
		"dir": clampi(int(p.get("dir", 3)), 0, 3),
		"moving": false,
		"state": str(p.get("state", "idle")),
	}
	var is_new := not players.has(info["id"])
	players[info["id"]] = info
	if is_new:
		player_joined.emit(info)
