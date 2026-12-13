extends Node
## 같은 맵(방)에 있는 플레이어들의 실시간 상태 (자동 로드 Lobby).
##
## 낚시 판정·보상은 Backend(HTTP/Lambda)가, "누가 어디서 무엇을 하는지"는 Lobby(실시간 채널)가 맡는다.
## 전송 계층은 둘이고 메시지 형식은 같다:
##   - MockPresence      오프라인. 가짜 플레이어(봇)가 맵을 돌아다니며 낚시한다 (온라인에서는 봇이 없다)
##   - WebSocketPresence 온라인. [presence] url 에 ?token=<AccessToken> 을 붙여 접속
##
## 메시지 (fishing-game-server docs/client-guide.md 3절 · src/realtime/protocol.py)
##   클라 → 서버: {type:"join", room, name, look}            (다시 보내면 이름·외형 갱신)
##               {type:"move", x, y, dir, moving}           (내 위치. 움직이는 동안 초당 최대 10번)
##               {type:"state", state}                       (idle / charging / casting / waiting / bite / reeling / caught)
##               {type:"ping"}                               (5분마다. 응답 없음)
##   서버 → 클라: {type:"welcome", you, players} · {type:"joined", player} · {type:"left", id}
##               {type:"moved", id, x, y, dir, moving} · {type:"state", id, state}
##               {type:"catch", id, fishId}                  (같은 방, 보상 커밋 뒤, 본인 포함)
##               {type:"rare_catch", name, fishId}           (희귀어, 모든 접속자)
##               {type:"market", prices:{fishId:"10진 문자열"}} (1분마다, 모든 접속자)
##               {type:"error", code}
##   player = {id, name, look, x, y, dir, state}      x, y = 발 위치(px), dir = 0 오른쪽 · 1 위 · 2 왼쪽 · 3 아래
## 내 위치는 클라이언트가 정하고(서버는 범위만 검사해 다른 사람에게 전달), 서버가 보낸 moved 중 내 것은 무시한다.
## catch 는 클라이언트가 보내지 않는다. 서버가 낚시 보상을 커밋한 뒤 방 전체에 알린다(조작 방지).

signal connection_changed(connected: bool, text: String)
signal status_changed(status: String, text: String)
signal player_joined(info: Dictionary)
signal player_updated(info: Dictionary)
signal local_name_changed(nickname: String)
signal player_left(id: String)
signal player_moved(id: String, pos: Vector2, dir: int, moving: bool)
signal player_state_changed(id: String, state: String)
signal catch_announced(id: String, fish_id: String)
signal rare_catch_announced(player_name: String, fish_id: String)
signal room_joined
signal server_error(code: String)

const NAME_LIMIT := Nickname.MAX_LEN
const STATES: Array[String] = ["idle", "charging", "casting", "waiting", "bite", "reeling", "caught"]
const CATCH_DEDUPE_SEC := 3.0
const RARE_DEDUPE_SEC := 6.0

var players: Dictionary = {}       # id -> {id, name, look, pos: Vector2, dir, moving, state}
var local_id: String = ""
var room: String = "harbor-1"
var ws_url: String = "ws://127.0.0.1:8081"
var ping_interval_sec: float = 300.0
var bot_count: int = 12
var market_interval_sec: float = 60.0
var first_market_sec: float = 8.0
var connected: bool = false
## offline(목업) · connecting · connected · reconnecting · auth_failed · closed
var status: String = "closed"
var status_text: String = ""
var world: WorldMap = null         # 목업 봇이 길을 찾을 맵
var _transport: Node = null
var _stale_ids: Dictionary = {}    # 끊기기 전 내 ID들 (재접속 직후 남아 있는 내 잔상을 숨긴다)
var _recent_events: Dictionary = {} # 중복 알림 방지: 키 -> 받은 시각(초)


func _ready() -> void:
	room = str(AppConfig.value("presence", "room", room))
	ws_url = str(AppConfig.value("presence", "url", ws_url))
	ping_interval_sec = float(AppConfig.value("presence", "ping_interval_sec", ping_interval_sec))
	bot_count = int(AppConfig.value("mock", "bot_count", bot_count))
	market_interval_sec = float(AppConfig.value("mock", "market_interval_sec", market_interval_sec))
	first_market_sec = float(AppConfig.value("mock", "first_market_sec", first_market_sec))
	Account.profile_changed.connect(_on_profile_changed)


## 지금 내 표시 이름 (계정 프로필)
var player_name: String:
	get:
		return Account.nickname()

var has_nickname: bool:
	get:
		return Account.has_profile()


func valid_nickname(value: String) -> bool:
	return Nickname.is_valid(value)


## 닉네임만 바꾼다 (외형은 그대로). 성공하면 true.
func set_nickname(value: String) -> bool:
	return Account.set_profile(value, Account.look()) in ["", "save_failed"]


## 맵에 들어간다. 오프라인이면 목업, 온라인이면 WebSocket.
func join(p_world: WorldMap = null) -> void:
	leave()
	world = p_world
	_stale_ids.clear()
	_recent_events.clear()
	if Backend.is_offline():
		var mock := MockPresence.new()
		mock.bot_count = bot_count
		mock.world = world
		mock.market_interval_sec = market_interval_sec
		mock.first_market_sec = first_market_sec
		_transport = mock
		_set_status("offline", "오프라인 목업")
	else:
		var ws := WebSocketPresence.new()
		ws.url = ws_url
		ws.ping_interval_sec = ping_interval_sec
		_transport = ws
		_set_status("connecting", "접속 중")
	add_child(_transport)
	room_joined.emit()
	_transport.open(self)
	send(join_message())


func join_message() -> Dictionary:
	return {"type": "join", "room": room, "name": Account.nickname(), "look": Account.look()}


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
	_set_status("closed", "")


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
	if not state in STATES:
		return
	if players.has(local_id):
		players[local_id]["state"] = state
	send({"type": "state", "state": state})


func local_info() -> Dictionary:
	return players.get(local_id, {})


func display_name_of(id: String) -> String:
	return str(players.get(id, {}).get("name", "???"))


## 프로필(닉네임·외형)이 바뀌면 같은 방에 join 을 다시 보내 다른 사람에게도 바로 보이게 한다.
## 서버는 같은 방 재입장을 이름·외형 갱신으로 처리하고(welcome + joined), 위치를 시작점으로 되돌리므로
## world_scene 이 welcome 을 받은 뒤 현재 위치를 다시 보낸다.
func _on_profile_changed() -> void:
	if players.has(local_id):
		players[local_id]["name"] = Account.nickname()
		players[local_id]["look"] = Account.look()
		local_name_changed.emit(Account.nickname())
		player_updated.emit(players[local_id])
	if _transport != null and (connected or is_mock()):
		send(join_message())


## 전송 계층이 서버 메시지를 넘겨주는 곳
func receive(msg: Variant) -> void:
	if typeof(msg) != TYPE_DICTIONARY:
		return
	match str(msg.get("type", "")):
		"welcome":
			_on_welcome(msg)
		"joined":
			_add_player(msg.get("player"))
		"left":
			var id := str(msg.get("id", ""))
			if id != local_id and players.erase(id):
				player_left.emit(id)
		"moved":
			var id := str(msg.get("id", ""))
			if players.has(id) and id != local_id:
				var p: Dictionary = players[id]
				p["pos"] = Vector2(_num(msg.get("x"), p["pos"].x), _num(msg.get("y"), p["pos"].y))
				p["dir"] = clampi(int(_num(msg.get("dir"), p["dir"])), 0, 3)
				p["moving"] = msg.get("moving") == true
				player_moved.emit(id, p["pos"], p["dir"], p["moving"])
		"state":
			var id := str(msg.get("id", ""))
			var s := str(msg.get("state", "idle"))
			if players.has(id) and s in STATES:
				players[id]["state"] = s
				player_state_changed.emit(id, s)
		"catch":
			var id := str(msg.get("id", ""))
			var fish_id := str(msg.get("fishId", ""))
			if players.has(id) and FishDB.has_fish(fish_id) and _first_time("c|%s|%s" % [id, fish_id], CATCH_DEDUPE_SEC):
				catch_announced.emit(id, fish_id)
		"rare_catch":
			var who := str(msg.get("name", "")).strip_edges()
			var fish_id := str(msg.get("fishId", ""))
			if FishDB.has_fish(fish_id) and _first_time("r|%s|%s" % [who, fish_id], RARE_DEDUPE_SEC):
				rare_catch_announced.emit(who if who != "" else "누군가", fish_id)
		"market":
			Market.apply_prices(msg.get("prices"))
		"error":
			var code := str(msg.get("code", "unknown"))
			if code == "not_joined" and _transport != null:
				send(join_message())   # 재접속 직후 순서가 꼬였으면 다시 들어간다
			server_error.emit(code)


func _on_welcome(msg: Dictionary) -> void:
	var you: Variant = msg.get("you")
	if typeof(you) != TYPE_DICTIONARY or str(you.get("id", "")) == "":
		return
	var new_local := str(you["id"])
	var listed := {new_local: true}
	for p in msg.get("players", []):
		if typeof(p) == TYPE_DICTIONARY:
			listed[str(p.get("id", ""))] = true
	# 목록 전체 재동기화: 목록에 없는 사람(끊긴 동안 나간 사람)과 바뀐 내 ID 를 지운다
	for id in players.keys():
		if not listed.has(id) or (id == local_id and id != new_local):
			players.erase(id)
			player_left.emit(id)
	var reconnect := local_id != "" and local_id != new_local
	local_id = new_local
	connected = true
	for p in msg.get("players", []):
		if typeof(p) == TYPE_DICTIONARY and not _stale_ids.has(str(p.get("id", ""))):
			_add_player(p)
	_add_player(you)
	_set_status("offline" if is_mock() else "connected", "오프라인 목업" if is_mock() else "접속됨")
	connection_changed.emit(true, "다시 접속됨" if reconnect else "접속됨")


func transport_closed(text: String, reconnecting := true) -> void:
	# 다시 연결되면 welcome 으로 전체 목록을 다시 받는다. 그 사이 서버에 남아 있을 내 잔상 ID 는 숨긴다.
	if local_id != "":
		_stale_ids[local_id] = true
	for id in players.keys():
		player_left.emit(id)
	players.clear()
	local_id = ""
	connected = false
	_set_status("reconnecting" if reconnecting else "auth_failed", text)
	connection_changed.emit(false, text)


func set_transport_status(s: String, text: String) -> void:
	_set_status(s, text)


func _set_status(s: String, text: String) -> void:
	if s == status and text == status_text:
		return
	status = s
	status_text = text
	status_changed.emit(s, text)


func _first_time(key: String, window: float) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	for k in _recent_events.keys():
		if now - float(_recent_events[k]) > 30.0:
			_recent_events.erase(k)
	if _recent_events.has(key) and now - float(_recent_events[key]) < window:
		return false
	_recent_events[key] = now
	return true


static func _num(v: Variant, fallback: float) -> float:
	return float(v) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else fallback


func _add_player(p: Variant) -> void:
	if typeof(p) != TYPE_DICTIONARY or str(p.get("id", "")) == "":
		return
	var id := str(p["id"])
	if _stale_ids.has(id):
		return
	var look_v := int(_num(p.get("look"), 0))
	var state := str(p.get("state", "idle"))
	var info := {
		"id": id,
		"name": str(p.get("name", "???")).substr(0, NAME_LIMIT),
		"look": look_v if look_v >= 0 and look_v < PlayerAvatar.LOOK_COUNT else 0,
		"pos": Vector2(_num(p.get("x"), 0.0), _num(p.get("y"), 0.0)),
		"dir": clampi(int(_num(p.get("dir"), 3)), 0, 3),
		"moving": false,
		"state": state if state in STATES else "idle",
	}
	var existing: Variant = players.get(id)
	players[id] = info
	if existing == null:
		player_joined.emit(info)
	else:
		player_updated.emit(info)
