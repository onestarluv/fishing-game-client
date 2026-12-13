class_name WebSocketPresence
extends Node
## 온라인 프레즌스: WebSocket 으로 Lobby 메시지(JSON 텍스트 프레임)를 주고받는다.
##
## 서버: API Gateway WebSocket (fishing-game-server src/realtime/)
##   - 접속 주소 뒤에 ?token=<Cognito AccessToken>. 토큰이 없거나 틀리면 접속 단계에서 403 으로 끊긴다.
##   - 10분 동안 메시지가 없으면 끊기므로 5분마다 {"type":"ping"} (응답 없음).
## 끊기면 1·2·4·8·15·30초 간격(+지터)으로 다시 접속하고, 접속할 때마다 토큰을 확인·갱신한다.
## 접속이 열리면 join 을 다시 보내고, 서버의 welcome 으로 플레이어 목록 전체를 다시 맞춘다(Lobby._on_welcome).
## 토큰이 든 주소는 화면·로그에 쓰지 않는다(redacted_url).

const BACKOFF: Array[float] = [1.0, 2.0, 4.0, 8.0, 15.0, 30.0]
const HANDSHAKE_TIMEOUT_SEC := 12.0
const MAX_QUEUE := 64

var url: String = "ws://127.0.0.1:8081"
var ping_interval_sec: float = 300.0
var _lobby: Node
var _peer := WebSocketPeer.new()
var _queue: Array[String] = []
var _was_open := false
var _connecting := false
var _connect_t := 0.0
var _reconnect_in := -1.0
var _failures := 0
var _ping_t := 0.0
var _closed_by_us := false
var _halted := false          # 다시 시도해도 소용없는 실패(주소 없음·로그인 만료): 다시 join 할 때까지 멈춘다
var _force_refresh := false


func open(lobby: Node) -> void:
	_lobby = lobby
	_closed_by_us = false
	_halted = false
	_connect()


func close() -> void:
	_closed_by_us = true
	_reconnect_in = -1.0
	_queue.clear()
	if _peer.get_ready_state() in [WebSocketPeer.STATE_OPEN, WebSocketPeer.STATE_CONNECTING]:
		_peer.close(1000, "bye")


func send(msg: Dictionary) -> void:
	if str(msg.get("type", "")) == "join" and not _was_open:
		return   # 열리면 Lobby.join_message() 로 새로 만들어 보낸다
	var text := JSON.stringify(msg)
	if _peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_peer.send_text(text)
		_ping_t = 0.0
	elif str(msg.get("type", "")) != "move":   # 끊긴 동안의 위치는 쌓지 않는다(다시 열리면 새 위치를 보냄)
		_queue.append(text)
		while _queue.size() > MAX_QUEUE:
			_queue.pop_front()


## 토큰을 뺀 주소 (표시용)
func redacted_url() -> String:
	return url.get_slice("?", 0)


## 접속 주소 = 설정 주소 + ?token=<AccessToken>
static func url_with_token(base: String, token: String) -> String:
	var sep := "&" if base.contains("?") else "?"
	return base + sep + "token=" + token.uri_encode()


func next_backoff() -> float:
	var base: float = BACKOFF[mini(_failures, BACKOFF.size() - 1)]
	return base + randf() * minf(1.0, base * 0.25)


func _connect() -> void:
	if _closed_by_us:
		return
	if url.strip_edges() == "" or url.contains("<"):
		_halted = true
		_lobby.transport_closed("실시간 서버 주소가 설정되지 않았습니다 (config/deploy.cfg [presence] url)", false)
		return
	_connecting = true
	_lobby.set_transport_status("connecting" if _failures == 0 else "reconnecting", "접속 중…")
	var ok := false
	if _force_refresh:
		ok = await Auth.refresh()
	else:
		ok = await Auth.ensure_token()
	_force_refresh = false
	if _closed_by_us:
		return
	if not ok:
		_connecting = false
		if not Auth.is_signed_in():
			_halted = true
			_lobby.transport_closed("로그인이 만료되어 실시간 서버에 접속하지 못했습니다", false)
			return
		_schedule_reconnect("인증 서버에 연결하지 못했습니다")
		return
	_peer = WebSocketPeer.new()
	_peer.inbound_buffer_size = 256 * 1024
	var err := _peer.connect_to_url(url_with_token(url, Auth.access_token()))
	_connect_t = 0.0
	_was_open = false
	_connecting = false
	if err != OK:
		_schedule_reconnect("접속 실패 (%s)" % redacted_url())


func _schedule_reconnect(text: String) -> void:
	if _closed_by_us:
		return
	_reconnect_in = next_backoff()
	_failures += 1
	_lobby.transport_closed("%s — %d초 뒤 다시 시도" % [text, ceili(_reconnect_in)], true)


func _process(delta: float) -> void:
	if _closed_by_us or _connecting or _halted:
		return
	if _reconnect_in > 0.0:
		_reconnect_in -= delta
		if _reconnect_in <= 0.0:
			_reconnect_in = -1.0
			_connect()
		return
	_peer.poll()
	match _peer.get_ready_state():
		WebSocketPeer.STATE_CONNECTING:
			_connect_t += delta
			if _connect_t > HANDSHAKE_TIMEOUT_SEC:
				_peer.close()
				_schedule_reconnect("응답이 없습니다")
		WebSocketPeer.STATE_OPEN:
			if not _was_open:
				_was_open = true
				_failures = 0
				_ping_t = 0.0
				_peer.send_text(JSON.stringify(_lobby.join_message()))
				for text in _queue:
					_peer.send_text(text)
				_queue.clear()
			while _peer.get_available_packet_count() > 0:
				var pkt := _peer.get_packet()
				if _peer.was_string_packet():
					_lobby.receive(JSON.parse_string(pkt.get_string_from_utf8()))
			_ping_t += delta
			if _ping_t >= ping_interval_sec:
				_ping_t = 0.0
				_peer.send_text("{\"type\":\"ping\"}")
		WebSocketPeer.STATE_CLOSED:
			var code := _peer.get_close_code()
			if not _was_open:
				# 열리기 전에 닫힘: 토큰 거부(403)일 수 있으니 다음에는 토큰을 새로 받는다
				_force_refresh = true
				_schedule_reconnect("실시간 서버 접속이 거부되었습니다")
			else:
				_was_open = false
				_schedule_reconnect("연결이 끊겼습니다 (코드 %d)" % code)
