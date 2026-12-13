class_name CognitoClient
extends RefCounted
## AWS Cognito User Pool 를 SDK 없이 HTTPS 로 부른다 (fishing-game-server docs/client-guide.md 1절).
##
##   POST https://cognito-idp.<region>.amazonaws.com/
##   Content-Type: application/x-amz-json-1.1
##   X-Amz-Target: AWSCognitoIdentityProviderService.<동작>
##
## 결과는 언제나 {"ok": bool, "data": Dictionary, "error": String, "message": String}.
## error 는 Cognito 의 __type(예: NotAuthorizedException) 또는 network_error / timeout / invalid_response.
## 요청·응답 본문에는 비밀번호와 토큰이 들어 있으므로 절대 출력하지 않는다.

const TARGET_PREFIX := "AWSCognitoIdentityProviderService."

var endpoint: String = "https://cognito-idp.us-east-1.amazonaws.com/"
var timeout_sec: float = 10.0
## (url, headers, body, timeout) -> {"result", "code", "body"} 를 돌려주는(또는 await 되는) Callable
var sender: Callable


func _init(owner: Node = null) -> void:
	if owner != null:
		sender = func(url: String, headers: PackedStringArray, body: String, t: float) -> Dictionary:
			return await HttpSender.post(owner, url, headers, body, t)


func call_action(action: String, payload: Dictionary) -> Dictionary:
	if not sender.is_valid():
		return {"ok": false, "data": {}, "error": "network_error", "message": "no sender"}
	var headers := PackedStringArray([
		"Content-Type: application/x-amz-json-1.1",
		"X-Amz-Target: " + TARGET_PREFIX + action,
	])
	var r: Dictionary = await sender.call(endpoint, headers, JSON.stringify(payload), timeout_sec)
	return parse_response(r)


static func parse_response(r: Dictionary) -> Dictionary:
	var result := str(r.get("result", "network_error"))
	if result != "ok":
		return {"ok": false, "data": {}, "error": result, "message": ""}
	var code := int(r.get("code", 0))
	var parsed: Variant = JSON.parse_string(str(r.get("body", "")))
	if code >= 200 and code < 300:
		if typeof(parsed) == TYPE_DICTIONARY:
			return {"ok": true, "data": parsed, "error": "", "message": ""}
		return {"ok": false, "data": {}, "error": "invalid_response", "message": ""}
	var kind := ""
	var message := ""
	if typeof(parsed) == TYPE_DICTIONARY:
		kind = str(parsed.get("__type", parsed.get("code", "")))
		message = str(parsed.get("message", parsed.get("Message", "")))
	if kind.contains("#"):
		kind = kind.get_slice("#", kind.get_slice_count("#") - 1)
	if kind == "":
		kind = "ServiceUnavailable" if code >= 500 or code == 0 else "http_%d" % code
	return {"ok": false, "data": {}, "error": kind, "message": message}


## JWT 의 payload(가운데 부분)만 읽는다. 서명 검증은 서버(API Gateway·권한 부여자)가 한다.
static func jwt_claims(token: String) -> Dictionary:
	var parts := token.split(".")
	if parts.size() < 2:
		return {}
	var b64 := parts[1].replace("-", "+").replace("_", "/")
	while b64.length() % 4 != 0:
		b64 += "="
	var raw := Marshalls.base64_to_raw(b64)
	if raw.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


static func base64url(bytes: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(bytes).replace("+", "-").replace("/", "_").replace("=", "")
