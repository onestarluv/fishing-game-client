class_name MockCognito
extends RefCounted
## 오프라인 모드용 Cognito 흉내. CognitoClient 와 같은 call_action() 결과 모양을 돌려준다.
## 서버 없이 회원가입 → 인증번호 → 로그인 → 토큰 갱신 → 로그아웃 흐름을 끝까지 시험하기 위한 것이다.
##
## - 비밀번호는 저장하지 않는다. 계정마다 임의 솔트 + SHA-256 해시만 둔다.
## - 인증번호는 메일 대신 last_code 에 남긴다(로그인 화면이 "오프라인 테스트 코드"로 보여 준다).
## - 토큰은 서명이 없는 가짜 JWT 다. 실제 서버로 보내지 않는다.

const CODE_TTL_SEC := 24 * 3600
const MAX_CODE_ATTEMPTS := 5

var users: Dictionary = {}            # email -> {sub, salt, hash, confirmed, code, code_at, attempts, nickname}
var refresh_tokens: Dictionary = {}   # token -> email
var save_path: String = ""
var access_ttl_sec: int = 3600
var last_code: String = ""
var clock_offset_sec: int = 0         # 테스트: 시계를 앞으로 돌려 만료를 흉내 낸다
var rng := RandomNumberGenerator.new()


func _init() -> void:
	rng.randomize()


func now() -> int:
	return int(Time.get_unix_time_from_system()) + clock_offset_sec


func call_action(action: String, p: Dictionary) -> Dictionary:
	match action:
		"SignUp":
			return _sign_up(p)
		"ConfirmSignUp":
			return _confirm(p)
		"ResendConfirmationCode":
			return _resend(p)
		"InitiateAuth":
			return _initiate(p)
		"GetUser":
			return _get_user(p)
		"UpdateUserAttributes":
			return _update_attributes(p)
		"RevokeToken":
			refresh_tokens.erase(str(p.get("Token", "")))
			save()
			return _ok({})
	return _err("InvalidParameterException", "Unknown action")


func _sign_up(p: Dictionary) -> Dictionary:
	var email := str(p.get("Username", "")).to_lower()
	var pw := str(p.get("Password", ""))
	if not email.contains("@"):
		return _err("InvalidParameterException", "Invalid email address format.")
	if pw.length() < 8 or pw.to_upper() == pw or not _has_digit(pw):
		return _err("InvalidPasswordException", "Password did not conform with policy")
	if users.has(email):
		return _err("UsernameExistsException", "An account with the given email already exists.")
	var nickname := ""
	for attr in p.get("UserAttributes", []):
		if typeof(attr) == TYPE_DICTIONARY and attr.get("Name") == "preferred_username":
			nickname = str(attr.get("Value", ""))
	var salt := Crypto.new().generate_random_bytes(16).hex_encode()
	users[email] = {"sub": _uuid4(), "salt": salt, "hash": _hash(salt, pw), "confirmed": false,
		"code": "", "code_at": 0, "attempts": 0, "nickname": nickname}
	_new_code(email)
	save()
	return _ok({"UserConfirmed": false, "UserSub": users[email]["sub"],
		"CodeDeliveryDetails": {"DeliveryMedium": "EMAIL", "Destination": _mask(email), "AttributeName": "email"}})


func _confirm(p: Dictionary) -> Dictionary:
	var email := str(p.get("Username", "")).to_lower()
	var code := str(p.get("ConfirmationCode", ""))
	if not users.has(email):
		return _err("CodeMismatchException", "Invalid verification code provided, please try again.")
	var u: Dictionary = users[email]
	if u["confirmed"]:
		return _err("NotAuthorizedException", "User cannot be confirmed. Current status is CONFIRMED")
	if int(u["attempts"]) >= MAX_CODE_ATTEMPTS:
		return _err("LimitExceededException", "Attempt limit exceeded, please try after some time.")
	if now() - int(u["code_at"]) > CODE_TTL_SEC:
		return _err("ExpiredCodeException", "Invalid code provided, please request a code again.")
	if code != u["code"]:
		u["attempts"] = int(u["attempts"]) + 1
		save()
		return _err("CodeMismatchException", "Invalid verification code provided, please try again.")
	u["confirmed"] = true
	u["code"] = ""
	save()
	return _ok({})


func _resend(p: Dictionary) -> Dictionary:
	var email := str(p.get("Username", "")).to_lower()
	if not users.has(email):
		# PreventUserExistenceErrors 와 같이 존재 여부를 드러내지 않는다
		return _ok({"CodeDeliveryDetails": {"DeliveryMedium": "EMAIL", "Destination": _mask(email)}})
	if users[email]["confirmed"]:
		return _err("InvalidParameterException", "User is already confirmed.")
	_new_code(email)
	users[email]["attempts"] = 0
	save()
	return _ok({"CodeDeliveryDetails": {"DeliveryMedium": "EMAIL", "Destination": _mask(email)}})


func _initiate(p: Dictionary) -> Dictionary:
	var params: Dictionary = p.get("AuthParameters", {})
	match str(p.get("AuthFlow", "")):
		"USER_PASSWORD_AUTH":
			var email := str(params.get("USERNAME", "")).to_lower()
			var pw := str(params.get("PASSWORD", ""))
			if not users.has(email) or users[email]["hash"] != _hash(users[email]["salt"], pw):
				return _err("NotAuthorizedException", "Incorrect username or password.")
			if not users[email]["confirmed"]:
				return _err("UserNotConfirmedException", "User is not confirmed.")
			var refresh := "mockrt-" + Crypto.new().generate_random_bytes(24).hex_encode()
			refresh_tokens[refresh] = email
			save()
			return _ok({"AuthenticationResult": _tokens(email, refresh)})
		"REFRESH_TOKEN_AUTH":
			var token := str(params.get("REFRESH_TOKEN", ""))
			if not refresh_tokens.has(token) or not users.has(refresh_tokens[token]):
				return _err("NotAuthorizedException", "Invalid Refresh Token")
			return _ok({"AuthenticationResult": _tokens(refresh_tokens[token], "")})
	return _err("InvalidParameterException", "Unsupported AuthFlow")


func _get_user(p: Dictionary) -> Dictionary:
	var email := _email_of_access(str(p.get("AccessToken", "")))
	if email == "":
		return _err("NotAuthorizedException", "Access Token has expired")
	var u: Dictionary = users[email]
	return _ok({"Username": u["sub"], "UserAttributes": [
		{"Name": "sub", "Value": u["sub"]},
		{"Name": "email", "Value": email},
		{"Name": "email_verified", "Value": "true"},
		{"Name": "preferred_username", "Value": u["nickname"]},
	]})


func _update_attributes(p: Dictionary) -> Dictionary:
	var email := _email_of_access(str(p.get("AccessToken", "")))
	if email == "":
		return _err("NotAuthorizedException", "Access Token has expired")
	for attr in p.get("UserAttributes", []):
		if typeof(attr) == TYPE_DICTIONARY and attr.get("Name") == "preferred_username":
			users[email]["nickname"] = str(attr.get("Value", ""))
	save()
	return _ok({})


func _email_of_access(token: String) -> String:
	var claims := CognitoClient.jwt_claims(token)
	if claims.is_empty() or not token.ends_with(".mock") or int(claims.get("exp", 0)) <= now():
		return ""
	for email in users:
		if users[email]["sub"] == claims.get("sub"):
			return email
	return ""


func _tokens(email: String, refresh: String) -> Dictionary:
	var u: Dictionary = users[email]
	var head := CognitoClient.base64url(JSON.stringify({"alg": "none", "kid": "mock"}).to_utf8_buffer())
	var body := CognitoClient.base64url(JSON.stringify({
		"sub": u["sub"], "username": u["sub"], "token_use": "access", "client_id": "mock",
		"iat": now(), "exp": now() + access_ttl_sec,
		"jti": Crypto.new().generate_random_bytes(8).hex_encode(),
	}).to_utf8_buffer())
	var out := {"AccessToken": "%s.%s.mock" % [head, body], "ExpiresIn": access_ttl_sec, "TokenType": "Bearer"}
	if refresh != "":
		out["RefreshToken"] = refresh
	return out


func _new_code(email: String) -> void:
	last_code = "%06d" % rng.randi_range(0, 999999)
	users[email]["code"] = last_code
	users[email]["code_at"] = now()


static func _hash(salt: String, pw: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update((salt + ":" + pw).to_utf8_buffer())
	return ctx.finish().hex_encode()


static func _has_digit(s: String) -> bool:
	for i in s.length():
		if s.unicode_at(i) >= 48 and s.unicode_at(i) <= 57:
			return true
	return false


static func _mask(email: String) -> String:
	var at := email.find("@")
	return (email.substr(0, 1) + "***" + email.substr(at)) if at > 0 else "***"


func _ok(data: Dictionary) -> Dictionary:
	return {"ok": true, "data": data, "error": "", "message": ""}


func _err(kind: String, message: String) -> Dictionary:
	return {"ok": false, "data": {}, "error": kind, "message": message}


func _uuid4() -> String:
	var b := Crypto.new().generate_random_bytes(16)
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	var h := b.hex_encode()
	return "%s-%s-%s-%s-%s" % [h.substr(0, 8), h.substr(8, 4), h.substr(12, 4), h.substr(16, 4), h.substr(20, 12)]


func save() -> void:
	if save_path == "":
		return
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"version": 1, "users": users, "refresh_tokens": refresh_tokens}))


func load_saved() -> void:
	if save_path == "" or not FileAccess.file_exists(save_path):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if typeof(d) != TYPE_DICTIONARY:
		return
	if typeof(d.get("users")) == TYPE_DICTIONARY:
		users = d["users"]
	if typeof(d.get("refresh_tokens")) == TYPE_DICTIONARY:
		refresh_tokens = d["refresh_tokens"]
