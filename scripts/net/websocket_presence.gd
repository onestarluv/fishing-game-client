class_name WebSocketPresence
extends Node
## 온라인 프레즌스: WebSocket 으로 Lobby 메시지(JSON 텍스트 프레임)를 주고받는다.
## 서버 구현과 메시지 형식은 아직 팀 합의 전이다. 형식은 lobby.gd 맨 위 주석의 제안안을 따른다.
## (API Gateway WebSocket 을 쓰면 연결 ID ↔ 사용자 매핑, 방 브로드캐스트는 서버 쪽 Lambda 몫)

const RECONNECT_SEC := 3.0

var url: String = "ws://127.0.0.1:8081"
var _lobby: Node
var _peer := WebSocketPeer.new()
var _queue: Array[String] = []
var _was_open := false
var _reconnect_in := -1.0
var _join_msg: Dictionary = {}


func open(lobby: Node) -> void:
	_lobby = lobby
	_connect()


func close() -> void:
	_peer.close()
	_reconnect_in = -1.0


func send(msg: Dictionary) -> void:
	if str(msg.get("type", "")) == "join":
		_join_msg = msg            # 다시 연결되면 자동으로 다시 들어간다
		if not _was_open:
			return
	var text := JSON.stringify(msg)
	if _peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_peer.send_text(text)
	else:
		_queue.append(text)


func _connect() -> void:
	_peer = WebSocketPeer.new()
	var err := _peer.connect_to_url(url)
	if err != OK:
		_lobby.transport_closed("접속 실패 (%s)" % url)
		_reconnect_in = RECONNECT_SEC


func _process(delta: float) -> void:
	if _reconnect_in > 0.0:
		_reconnect_in -= delta
		if _reconnect_in <= 0.0:
			_connect()
		return
	_peer.poll()
	match _peer.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _was_open:
				_was_open = true
				if not _join_msg.is_empty():
					_join_msg["name"] = _lobby.player_name
					_queue.push_front(JSON.stringify(_join_msg))
				for text in _queue:
					_peer.send_text(text)
				_queue.clear()
			while _peer.get_available_packet_count() > 0:
				_lobby.receive(JSON.parse_string(_peer.get_packet().get_string_from_utf8()))
		WebSocketPeer.STATE_CLOSED:
			if _was_open or _reconnect_in < 0.0:
				_was_open = false
				_lobby.transport_closed("연결 끊김 — %d초 뒤 다시 시도 (%s)" % [int(RECONNECT_SEC), url])
				_reconnect_in = RECONNECT_SEC
