class_name HttpSender
extends RefCounted
## HTTPRequest 한 번을 await 하기 쉽게 감싼다. Backend·Cognito 가 같이 쓴다.
## 테스트는 같은 모양의 Callable(fake)을 끼워 서버 없이 온라인 흐름을 검사한다.
##
##   var r: Dictionary = await HttpSender.post(owner, url, headers, body, timeout)
##   r = {"result": "ok" | "timeout" | "network_error", "code": HTTP 상태, "body": 응답 문자열}
##
## 응답 본문·헤더는 그대로 돌려줄 뿐 로그에 남기지 않는다(토큰이 들어 있을 수 있다).


static func post(owner: Node, url: String, headers: PackedStringArray, body: String, timeout_sec: float) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = timeout_sec
	http.accept_gzip = true
	owner.add_child(http)
	var err := http.request(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		http.queue_free()
		return {"result": "network_error", "code": 0, "body": ""}
	var r: Array = await http.request_completed
	http.queue_free()
	var result: int = r[0]
	var code: int = r[1]
	var bytes: PackedByteArray = r[3]
	if result == HTTPRequest.RESULT_TIMEOUT:
		return {"result": "timeout", "code": code, "body": ""}
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"result": "network_error", "code": code, "body": ""}
	return {"result": "ok", "code": code, "body": bytes.get_string_from_utf8()}
