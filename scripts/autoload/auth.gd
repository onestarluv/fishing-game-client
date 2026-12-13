extends Node
## 로그인 상태 (자동 로드 Auth). AWS Cognito User Pool 을 HTTPS 로 직접 부른다.
##
## 온라인: CognitoClient → cognito-idp.<region>.amazonaws.com (서버 docs/client-guide.md 1절)
## 오프라인: MockCognito (같은 요청·응답 모양, 인증번호는 화면에 표시)
##
## 저장: user://session.cfg 에 갱신 토큰(RefreshToken)과 이메일만 둔다. 비밀번호는 어디에도 저장하지 않고,
## 액세스 토큰은 메모리에만 둔다(시작할 때 갱신 토큰으로 새로 받는다). 토큰은 로그에 찍지 않는다.
##
## 액세스 토큰은 60분, 갱신 토큰은 7일. ensure_token() 이 만료 2분 전에 미리 갱신하고,
## 서버가 401 을 주면 Backend·Lobby 가 refresh() 를 부른 뒤 다시 보낸다. 갱신이 거부되면 signed_out("expired").

signal signed_in
signal signed_out(reason: String)        # "logout" | "expired"
signal busy_changed(busy: bool)
signal _refresh_done(ok: bool)

const SESSION_PATH := "user://session.cfg"
const REFRESH_MARGIN_SEC := 120
const PASSWORD_MIN := 8

const ERROR_TEXT := {
	"NotAuthorizedException": "이메일 또는 비밀번호가 올바르지 않습니다.",
	"UserNotConfirmedException": "이메일 인증이 아직 끝나지 않았습니다. 인증번호를 입력해 주세요.",
	"UsernameExistsException": "이미 가입된 이메일입니다. 로그인하거나 인증을 마쳐 주세요.",
	"UserNotFoundException": "이메일 또는 비밀번호가 올바르지 않습니다.",
	"CodeMismatchException": "인증번호가 맞지 않습니다.",
	"ExpiredCodeException": "인증번호가 만료되었습니다. 다시 받아 주세요.",
	"InvalidPasswordException": "비밀번호는 8자 이상, 영문 소문자와 숫자를 포함해야 합니다.",
	"InvalidParameterException": "입력값을 확인해 주세요.",
	"LimitExceededException": "시도 횟수를 넘었습니다. 잠시 뒤 다시 시도해 주세요.",
	"TooManyRequestsException": "요청이 너무 많습니다. 잠시 뒤 다시 시도해 주세요.",
	"TooManyFailedAttemptsException": "실패가 너무 많습니다. 잠시 뒤 다시 시도해 주세요.",
	"CodeDeliveryFailureException": "인증 메일을 보내지 못했습니다. 잠시 뒤 다시 받아 주세요.",
	"ResourceNotFoundException": "로그인 설정(UserPoolClientId)이 올바르지 않습니다.",
	"ServiceUnavailable": "인증 서버가 응답하지 않습니다. 잠시 뒤 다시 시도해 주세요.",
	"network_error": "인증 서버에 연결하지 못했습니다. 네트워크를 확인해 주세요.",
	"timeout": "인증 서버 응답 시간이 초과되었습니다.",
	"invalid_response": "인증 서버 응답을 이해하지 못했습니다.",
	"not_configured": "온라인 로그인 설정이 없습니다. config/deploy.cfg 의 [auth] client_id 를 확인하세요.",
	"busy": "처리 중입니다. 잠시만 기다려 주세요.",
	"invalid_email": "이메일 주소 형식이 올바르지 않습니다.",
	"invalid_password": "비밀번호는 8자 이상, 영문 소문자와 숫자를 포함해야 합니다.",
	"password_mismatch": "비밀번호 확인이 일치하지 않습니다.",
	"invalid_code": "인증번호 6자리를 입력해 주세요.",
	"invalid_nickname": "닉네임을 확인해 주세요.",
	"no_session": "저장된 로그인 정보가 없습니다.",
	"expired": "로그인이 만료되었습니다. 다시 로그인해 주세요.",
}

var offline: bool = true
var client_id: String = ""
var region: String = "us-east-1"
var endpoint: String = ""
var timeout_sec: float = 10.0
var mock: MockCognito
var mock_latency_sec: float = 0.2
var persist: bool = true
## "로그인 유지": 끄면 갱신 토큰을 기기에 저장하지 않는다(이번 실행에서만 로그인)
var remember: bool = true
var busy: bool = false
var last_error: String = ""

var email: String = ""
var sub: String = ""
var nickname_hint: String = ""          # Cognito preferred_username (가입할 때 정한 닉네임)
var _client                             # CognitoClient 또는 MockCognito (call_action)
var _access: String = ""
var _access_exp: int = 0
var _refresh: String = ""
var _signed_in: bool = false
var _refreshing: bool = false


func _ready() -> void:
	persist = not OS.get_cmdline_user_args().has("--no-save")
	setup()


## 설정을 읽어 전송 계층을 고른다. 모드를 바꾼 뒤(테스트)에도 다시 부른다.
func setup() -> void:
	offline = Backend.is_offline()
	region = str(AppConfig.value("auth", "region", region))
	client_id = str(AppConfig.value("auth", "client_id", ""))
	endpoint = str(AppConfig.value("auth", "endpoint", ""))
	if endpoint == "":
		endpoint = "https://cognito-idp.%s.amazonaws.com/" % region
	timeout_sec = float(AppConfig.value("auth", "timeout_sec", timeout_sec))
	if offline:
		if mock == null:
			mock = MockCognito.new()
			if persist:
				mock.save_path = "user://mock_cognito.json"
				mock.load_saved()
		_client = mock
	else:
		var c := CognitoClient.new(self)
		c.endpoint = endpoint
		c.timeout_sec = timeout_sec
		_client = c


func is_configured() -> bool:
	return offline or client_id != ""


func is_signed_in() -> bool:
	return _signed_in


## 이 기기에 저장된 세션이 있는지 (자동 로그인 후보)
func has_saved_session() -> bool:
	if not persist:
		return false
	var cfg := ConfigFile.new()
	return cfg.load(SESSION_PATH) == OK and str(cfg.get_value("session", "refresh_token", "")) != "" \
		and str(cfg.get_value("session", "mode", "")) == _mode_name()


func access_token() -> String:
	return _access


func token_expires_in() -> int:
	return _access_exp - _now()


func error_text(code: String) -> String:
	return str(ERROR_TEXT.get(code, "알 수 없는 오류가 발생했습니다 (%s)." % code))


# --- 화면이 부르는 동작 -----------------------------------------------------

## 회원가입. 성공하면 메일(오프라인은 화면)로 6자리 인증번호가 간다.
func sign_up(p_email: String, password: String, nickname: String) -> Dictionary:
	var e := p_email.strip_edges().to_lower()
	if not valid_email(e):
		return _fail("invalid_email")
	if not valid_password(password):
		return _fail("invalid_password")
	if not Nickname.is_valid(nickname):
		return _fail("invalid_nickname")
	return await _guarded("SignUp", {
		"ClientId": client_id, "Username": e, "Password": password,
		"UserAttributes": [
			{"Name": "email", "Value": e},
			{"Name": "preferred_username", "Value": Nickname.clean(nickname)},
		],
	})


func confirm_sign_up(p_email: String, code: String) -> Dictionary:
	var c := code.strip_edges()
	if c.length() != 6 or not c.is_valid_int():
		return _fail("invalid_code")
	return await _guarded("ConfirmSignUp", {"ClientId": client_id, "Username": p_email.strip_edges().to_lower(), "ConfirmationCode": c})


func resend_code(p_email: String) -> Dictionary:
	if not valid_email(p_email.strip_edges().to_lower()):
		return _fail("invalid_email")
	return await _guarded("ResendConfirmationCode", {"ClientId": client_id, "Username": p_email.strip_edges().to_lower()})


## 이메일·비밀번호 로그인. 비밀번호는 이 함수 안에서만 쓰고 보관하지 않는다.
func sign_in(p_email: String, password: String) -> Dictionary:
	var e := p_email.strip_edges().to_lower()
	if not valid_email(e):
		return _fail("invalid_email")
	if password.is_empty():
		return _fail("invalid_password")
	var r := await _guarded("InitiateAuth", {
		"AuthFlow": "USER_PASSWORD_AUTH", "ClientId": client_id,
		"AuthParameters": {"USERNAME": e, "PASSWORD": password},
	})
	if not r["ok"]:
		return r
	if not _apply_tokens(r["data"].get("AuthenticationResult", {})):
		return _fail("invalid_response")
	email = e
	await _load_user_attributes()
	_save_session()
	_signed_in = true
	signed_in.emit()
	return r


## 저장된 갱신 토큰으로 자동 로그인. 네트워크 오류면 세션을 지우지 않는다(다시 시도 가능).
func try_auto_login() -> Dictionary:
	if busy:
		return _fail("busy")
	if not is_configured():
		return _fail("not_configured")
	var cfg := ConfigFile.new()
	if not persist or cfg.load(SESSION_PATH) != OK:
		return _fail("no_session")
	if str(cfg.get_value("session", "mode", "")) != _mode_name() \
			or (not offline and str(cfg.get_value("session", "client_id", "")) != client_id):
		return _fail("no_session")
	_refresh = str(cfg.get_value("session", "refresh_token", ""))
	email = str(cfg.get_value("session", "email", ""))
	sub = str(cfg.get_value("session", "sub", ""))
	nickname_hint = str(cfg.get_value("session", "nickname", ""))
	if _refresh == "":
		return _fail("no_session")
	_set_busy(true)
	var ok := await refresh()
	_set_busy(false)
	if not ok:
		if _refresh == "":
			return _fail("expired")
		var code := last_error if last_error != "" else "network_error"
		_access = ""
		return _fail(code)
	await _load_user_attributes()
	_save_session()
	_signed_in = true
	signed_in.emit()
	return {"ok": true, "code": "", "text": ""}


## 유효한 액세스 토큰을 보장한다. 곧 만료되면 갱신한다.
func ensure_token() -> bool:
	if _refresh == "" and _access == "":
		return false
	if _access != "" and _access_exp - _now() > REFRESH_MARGIN_SEC:
		return true
	return await refresh()


## 갱신 토큰으로 새 액세스 토큰. 동시에 여러 곳에서 불러도 요청은 한 번만 나간다.
func refresh() -> bool:
	if _refresh == "":
		return false
	if _refreshing:
		return await _refresh_done
	_refreshing = true
	var r: Dictionary = await _call("InitiateAuth", {
		"AuthFlow": "REFRESH_TOKEN_AUTH", "ClientId": client_id,
		"AuthParameters": {"REFRESH_TOKEN": _refresh},
	})
	var ok := false
	last_error = ""
	if r["ok"] and _apply_tokens(r["data"].get("AuthenticationResult", {})):
		ok = true
		if persist and _signed_in:
			_save_session()
	elif not r["ok"] and r["error"] in ["NotAuthorizedException", "UserNotFoundException", "ResourceNotFoundException"]:
		last_error = "expired"
		_expire()
	else:
		last_error = r["error"] if not r["ok"] else "invalid_response"
	_refreshing = false
	_refresh_done.emit(ok)
	return ok


## 로그아웃: 갱신 토큰을 서버에서 폐기(실패해도 진행)하고 이 기기의 세션을 지운다.
func sign_out() -> void:
	var token := _refresh
	_clear_session()
	if token != "":
		# 응답을 기다리지 않아도 되지만, 웹에서 탭을 닫기 전에 보내지도록 짧게 기다린다
		await _call("RevokeToken", {"ClientId": client_id, "Token": token})
	if _signed_in:
		_signed_in = false
		signed_out.emit("logout")


## 닉네임(preferred_username) 변경. 다음 로그인·접속부터 서버 기본 이름으로 쓰인다.
func update_nickname(nickname: String) -> Dictionary:
	if not Nickname.is_valid(nickname):
		return _fail("invalid_nickname")
	if not await ensure_token():
		return _fail("expired")
	var r := await _guarded("UpdateUserAttributes", {
		"AccessToken": _access,
		"UserAttributes": [{"Name": "preferred_username", "Value": Nickname.clean(nickname)}],
	})
	if r["ok"]:
		nickname_hint = Nickname.clean(nickname)
		_save_session()
	return r


# --- 검증 -------------------------------------------------------------------

static func valid_email(e: String) -> bool:
	var re := RegEx.create_from_string("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")
	return e.length() <= 254 and re.search(e) != null


static func valid_password(pw: String) -> bool:
	if pw.length() < PASSWORD_MIN or pw.length() > 256:
		return false
	var lower := false
	var digit := false
	for i in pw.length():
		var c := pw.unicode_at(i)
		lower = lower or (c >= 97 and c <= 122)
		digit = digit or (c >= 48 and c <= 57)
	return lower and digit


# --- 내부 -------------------------------------------------------------------

func _guarded(action: String, payload: Dictionary) -> Dictionary:
	if busy:
		return _fail("busy")
	if not is_configured():
		return _fail("not_configured")
	_set_busy(true)
	var r: Dictionary = await _call(action, payload)
	_set_busy(false)
	if r["ok"]:
		return {"ok": true, "code": "", "text": "", "data": r["data"]}
	return _fail(str(r["error"]))


func _call(action: String, payload: Dictionary) -> Dictionary:
	if offline and mock_latency_sec > 0.0 and is_inside_tree():
		await get_tree().create_timer(mock_latency_sec).timeout
	return await _client.call_action(action, payload)


func _apply_tokens(result: Variant) -> bool:
	if typeof(result) != TYPE_DICTIONARY:
		return false
	var access := str(result.get("AccessToken", ""))
	if access == "":
		return false
	var claims := CognitoClient.jwt_claims(access)
	_access = access
	_access_exp = int(claims.get("exp", _now() + int(result.get("ExpiresIn", 3600))))
	if str(result.get("RefreshToken", "")) != "":
		_refresh = str(result["RefreshToken"])   # 갱신 토큰 회전을 켠 경우에만 새로 온다
	if str(claims.get("sub", "")) != "":
		sub = str(claims["sub"])
	return true


func _load_user_attributes() -> void:
	var r: Dictionary = await _call("GetUser", {"AccessToken": _access})
	if not r["ok"]:
		return
	for attr in r["data"].get("UserAttributes", []):
		if typeof(attr) != TYPE_DICTIONARY:
			continue
		match str(attr.get("Name", "")):
			"email":
				email = str(attr.get("Value", email))
			"preferred_username":
				nickname_hint = str(attr.get("Value", ""))
			"sub":
				sub = str(attr.get("Value", sub))


func _expire() -> void:
	var was_in := _signed_in
	_clear_session()
	if was_in:
		_signed_in = false
		signed_out.emit("expired")


func _clear_session() -> void:
	_access = ""
	_access_exp = 0
	_refresh = ""
	if persist and FileAccess.file_exists(SESSION_PATH):
		DirAccess.remove_absolute(SESSION_PATH)


func _save_session() -> void:
	if not persist or _refresh == "":
		return
	if not remember:
		if FileAccess.file_exists(SESSION_PATH):
			DirAccess.remove_absolute(SESSION_PATH)
		return
	var cfg := ConfigFile.new()
	cfg.set_value("session", "mode", _mode_name())
	cfg.set_value("session", "client_id", client_id)
	cfg.set_value("session", "email", email)
	cfg.set_value("session", "sub", sub)
	cfg.set_value("session", "nickname", nickname_hint)
	cfg.set_value("session", "refresh_token", _refresh)
	cfg.set_value("session", "saved_at", _now())
	if cfg.save(SESSION_PATH) != OK:
		push_warning("로그인 상태를 저장하지 못했습니다. 다음 실행 때 다시 로그인해야 합니다.")


func _mode_name() -> String:
	return "offline" if offline else "online"


func _set_busy(v: bool) -> void:
	if busy != v:
		busy = v
		busy_changed.emit(v)


func _fail(code: String) -> Dictionary:
	return {"ok": false, "code": code, "text": error_text(code), "data": {}}


func _now() -> int:
	var t := int(Time.get_unix_time_from_system())
	return t + (mock.clock_offset_sec if offline and mock != null else 0)


## 테스트용: 오프라인 계정 하나로 바로 로그인한 상태를 만든다 (화면 없이 맵 장면을 시험할 때)
func dev_sign_in(dev_email: String = "dev@local.test") -> void:
	offline = true
	email = dev_email
	sub = "dev-" + dev_email.sha256_text().substr(0, 12)
	_access = "dev"
	_access_exp = _now() + 3600
	_signed_in = true
