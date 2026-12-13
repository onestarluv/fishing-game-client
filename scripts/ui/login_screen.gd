class_name LoginScreen
extends Control
## 게임 시작 화면: 자동 로그인 → 로그인 / 회원가입 → 이메일 인증번호 입력.
## 실제 인증은 Auth(Cognito) 가 하고, 이 화면은 입력 검증·중복 클릭 방지·오류 표시만 맡는다.
## 비밀번호는 입력란과 회원가입 직후 자동 로그인을 위한 지역 변수에만 잠깐 있고, 저장·출력하지 않는다.

signal authenticated

enum Page { AUTO, LOGIN, SIGNUP, CONFIRM }

const RESEND_COOLDOWN_SEC := 30.0

var page: Page = Page.LOGIN
var _card: PanelContainer
var _pages: Dictionary = {}
var _status: Label
var _mode_label: Label
var _time: float = 0.0
# 로그인
var _login_email: LineEdit
var _login_pw: LineEdit
var _remember: Button
var _login_button: Button
# 가입
var _su_email: LineEdit
var _su_name: LineEdit
var _su_pw: LineEdit
var _su_pw2: LineEdit
var _su_button: Button
# 인증
var _cf_info: Label
var _cf_code: LineEdit
var _cf_button: Button
var _cf_resend: Button
var _cf_test_code: Label
var _cf_email: String = ""
var _resend_left: float = 0.0
# 자동 로그인
var _auto_label: Label
var _auto_retry: Button
# 가입 → 인증 → 바로 로그인할 때만 쓰는 비밀번호 (메모리, 화면을 떠나면 지움)
var _pending_password: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UiTheme.make()
	var center := VBoxContainer.new()
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_theme_constant_override("separation", 6)
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var title := UiTheme.label("물빛 항구", UiTheme.GOLD, 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_outline_color", UiTheme.INK)
	title.add_theme_constant_override("outline_size", 4)
	center.add_child(title)
	var sub := UiTheme.label("함께 낚시하는 항구 마을", UiTheme.FOAM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(sub)

	var holder := CenterContainer.new()
	center.add_child(holder)
	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(300, 0)
	_card.add_theme_stylebox_override("panel", UiTheme.frame(UiTheme.SEA, 14, 10))
	holder.add_child(_card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	_card.add_child(col)
	_pages[Page.AUTO] = _build_auto(col)
	_pages[Page.LOGIN] = _build_login(col)
	_pages[Page.SIGNUP] = _build_signup(col)
	_pages[Page.CONFIRM] = _build_confirm(col)
	_status = UiTheme.label("", UiTheme.CORAL)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.custom_minimum_size.x = 270
	col.add_child(_status)

	_mode_label = UiTheme.label("", UiTheme.MUTED)
	_mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(_mode_label)
	Auth.busy_changed.connect(func(_b: bool): _sync_busy())
	_update_mode_label()


func _update_mode_label() -> void:
	if Backend.is_offline():
		_mode_label.text = "오프라인 테스트 모드 · 계정은 이 기기에만 저장됩니다"
	elif not Auth.is_configured():
		_mode_label.text = "온라인 설정이 없습니다 (config/deploy.cfg)"
	else:
		_mode_label.text = "온라인 · 이메일 계정으로 로그인"


## 시작: 저장된 세션이 있으면 자동 로그인, 없으면 로그인 화면
func start(message := "") -> void:
	show()
	_pending_password = ""
	if message == "" and Auth.has_saved_session():
		_auto_login()
		return
	_show(Page.LOGIN)
	_set_status(message, UiTheme.CORAL)


func _auto_login() -> void:
	_show(Page.AUTO)
	_auto_label.text = "자동 로그인 중…"
	_auto_retry.visible = false
	var r: Dictionary = await Auth.try_auto_login()
	if r["ok"]:
		_done()
		return
	if r["code"] in ["expired", "no_session"]:
		_show(Page.LOGIN)
		_set_status(Auth.error_text("expired") if r["code"] == "expired" else "", UiTheme.CORAL)
		return
	# 네트워크 오류 등: 세션은 남겨 두고 다시 시도하거나 다른 계정으로
	_auto_label.text = "자동 로그인 실패\n%s" % r["text"]
	_auto_retry.visible = true


# --- 페이지 만들기 ------------------------------------------------------------

func _page_box(parent: VBoxContainer, heading: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	parent.add_child(box)
	if heading != "":
		var h := UiTheme.label(heading, UiTheme.GOLD, 16)
		h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(h)
	return box


func _field(parent: VBoxContainer, caption: String, placeholder: String, secret := false) -> LineEdit:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	var l := UiTheme.label(caption, UiTheme.MUTED)
	l.custom_minimum_size.x = 64
	row.add_child(l)
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.secret = secret
	e.secret_character = "*"   # 물마루 글꼴에는 기본 가림 문자(•)가 없다
	e.accessibility_name = caption
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_PASSWORD if secret else LineEdit.KEYBOARD_TYPE_DEFAULT
	row.add_child(e)
	return e


func _build_auto(parent: VBoxContainer) -> VBoxContainer:
	var box := _page_box(parent, "")
	_auto_label = UiTheme.label("", UiTheme.PAPER)
	_auto_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_auto_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_auto_label)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	_auto_retry = Button.new()
	_auto_retry.text = "다시 시도"
	_auto_retry.pressed.connect(_auto_login)
	row.add_child(_auto_retry)
	var other := Button.new()
	other.text = "다른 계정으로 로그인"
	other.pressed.connect(func():
		if Auth.busy:
			return
		_show(Page.LOGIN))
	row.add_child(other)
	return box


func _build_login(parent: VBoxContainer) -> VBoxContainer:
	var box := _page_box(parent, "로그인")
	_login_email = _field(box, "이메일", "you@example.com")
	_login_email.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	_login_pw = _field(box, "비밀번호", "8자 이상", true)
	_login_email.text_submitted.connect(func(_t: String): _login_pw.grab_focus())
	_login_pw.text_submitted.connect(func(_t: String): _submit_login())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	_remember = Button.new()
	_remember.toggle_mode = true
	_remember.button_pressed = true
	_remember.flat = true
	_remember.focus_mode = Control.FOCUS_NONE
	_remember.add_theme_color_override("font_color", UiTheme.PAPER)
	_remember.add_theme_color_override("font_pressed_color", UiTheme.PAPER)
	_remember.add_theme_color_override("font_hover_color", Color.WHITE)
	_remember.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	_remember.toggled.connect(func(_on: bool): _sync_remember())
	row.add_child(_remember)
	_sync_remember()
	row.add_spacer(false)
	_login_button = Button.new()
	_login_button.text = "로그인"
	_login_button.custom_minimum_size.x = 86
	UiTheme.tint_button(_login_button, UiTheme.GOLD)
	_login_button.pressed.connect(_submit_login)
	row.add_child(_login_button)
	box.add_child(HSeparator.new())
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 6)
	box.add_child(foot)
	foot.add_child(UiTheme.label("처음이신가요?", UiTheme.MUTED))
	var to_signup := Button.new()
	to_signup.text = "회원가입"
	to_signup.pressed.connect(func(): _show(Page.SIGNUP))
	foot.add_child(to_signup)
	var to_confirm := Button.new()
	to_confirm.text = "인증번호 입력"
	to_confirm.tooltip_text = "가입 후 이메일 인증을 마치지 못했다면"
	to_confirm.pressed.connect(func():
		_cf_email = _login_email.text.strip_edges().to_lower()
		_show(Page.CONFIRM))
	foot.add_child(to_confirm)
	return box


func _sync_remember() -> void:
	_remember.text = ("[v] " if _remember.button_pressed else "[  ] ") + "로그인 유지"
	Auth.remember = _remember.button_pressed


func _build_signup(parent: VBoxContainer) -> VBoxContainer:
	var box := _page_box(parent, "회원가입")
	_su_email = _field(box, "이메일", "인증번호를 받을 이메일")
	_su_email.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	_su_name = _field(box, "닉네임", "%d~%d자" % [Nickname.MIN_LEN, Nickname.MAX_LEN])
	_su_name.max_length = Nickname.MAX_LEN + 4
	_su_pw = _field(box, "비밀번호", "8자 이상, 소문자·숫자 포함", true)
	_su_pw2 = _field(box, "확인", "비밀번호 한 번 더", true)
	for e in [_su_email, _su_name, _su_pw]:
		e.text_changed.connect(func(_t: String): _hint_signup())
	_su_pw2.text_submitted.connect(func(_t: String): _submit_signup())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	var back := Button.new()
	back.text = "로그인으로"
	back.pressed.connect(func(): _show(Page.LOGIN))
	row.add_child(back)
	row.add_spacer(false)
	_su_button = Button.new()
	_su_button.text = "가입하기"
	_su_button.custom_minimum_size.x = 86
	UiTheme.tint_button(_su_button, UiTheme.GOLD)
	_su_button.pressed.connect(_submit_signup)
	row.add_child(_su_button)
	return box


func _build_confirm(parent: VBoxContainer) -> VBoxContainer:
	var box := _page_box(parent, "이메일 인증")
	_cf_info = UiTheme.label("", UiTheme.PAPER)
	_cf_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cf_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cf_info.custom_minimum_size.x = 270
	box.add_child(_cf_info)
	_cf_code = _field(box, "인증번호", "6자리 숫자")
	_cf_code.max_length = 6
	_cf_code.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_cf_code.text_submitted.connect(func(_t: String): _submit_confirm())
	_cf_test_code = UiTheme.label("", UiTheme.FOAM)
	_cf_test_code.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_cf_test_code)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	var back := Button.new()
	back.text = "로그인으로"
	back.pressed.connect(func(): _show(Page.LOGIN))
	row.add_child(back)
	_cf_resend = Button.new()
	_cf_resend.text = "다시 받기"
	_cf_resend.pressed.connect(_resend)
	row.add_child(_cf_resend)
	row.add_spacer(false)
	_cf_button = Button.new()
	_cf_button.text = "인증하기"
	UiTheme.tint_button(_cf_button, UiTheme.GOLD)
	_cf_button.pressed.connect(_submit_confirm)
	row.add_child(_cf_button)
	return box


# --- 동작 ---------------------------------------------------------------------

func _show(p: Page) -> void:
	page = p
	for k in _pages:
		_pages[k].visible = k == p
	if p != Page.CONFIRM and p != Page.SIGNUP:
		_pending_password = ""
	_set_status("", UiTheme.CORAL)
	match p:
		Page.LOGIN:
			_login_pw.text = ""
			(_login_email if _login_email.text == "" else _login_pw).grab_focus.call_deferred()
		Page.SIGNUP:
			_su_pw.text = ""
			_su_pw2.text = ""
			_su_email.grab_focus.call_deferred()
			_hint_signup()
		Page.CONFIRM:
			_cf_code.text = ""
			_cf_info.text = "%s 로 보낸 6자리 인증번호를 입력하세요." % (_cf_email if _cf_email != "" else "가입한 이메일")
			_cf_test_code.text = ("오프라인 테스트 코드: %s" % Auth.mock.last_code) if Backend.is_offline() and Auth.mock != null and Auth.mock.last_code != "" else ""
			_cf_code.grab_focus.call_deferred()
	_card.reset_size()
	UiTheme.pop_in(_card)
	_sync_busy()


func _set_status(text: String, color: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", color)
	_status.visible = text != ""


func _sync_busy() -> void:
	var b := Auth.busy
	for button in [_login_button, _su_button, _cf_button]:
		if button != null:
			button.disabled = b
	if _cf_resend != null:
		_cf_resend.disabled = b or _resend_left > 0.0
	if _login_button != null:
		_login_button.text = "로그인 중…" if b and page == Page.LOGIN else "로그인"
		_su_button.text = "가입 중…" if b and page == Page.SIGNUP else "가입하기"
		_cf_button.text = "확인 중…" if b and page == Page.CONFIRM else "인증하기"


func _hint_signup() -> void:
	var problems := PackedStringArray()
	if _su_email.text != "" and not Auth.valid_email(_su_email.text.strip_edges().to_lower()):
		problems.append("이메일 형식을 확인하세요.")
	if _su_name.text != "" and Nickname.error(_su_name.text) != "":
		problems.append(Nickname.error(_su_name.text))
	if _su_pw.text != "" and not Auth.valid_password(_su_pw.text):
		problems.append("비밀번호: 8자 이상, 영문 소문자와 숫자 포함")
	_set_status("\n".join(problems), UiTheme.CORAL)


func _submit_login() -> void:
	if Auth.busy:
		return
	var r: Dictionary = await Auth.sign_in(_login_email.text, _login_pw.text)
	if r["ok"]:
		_login_pw.text = ""
		_done()
		return
	if r["code"] == "UserNotConfirmedException":
		_cf_email = _login_email.text.strip_edges().to_lower()
		_pending_password = _login_pw.text
		_show(Page.CONFIRM)
		_set_status(r["text"], UiTheme.GOLD)
		return
	Sfx.play("wrong")
	_set_status(r["text"], UiTheme.CORAL)
	_login_pw.text = ""
	_login_pw.grab_focus()


func _submit_signup() -> void:
	if Auth.busy:
		return
	if _su_pw.text != _su_pw2.text:
		_set_status(Auth.error_text("password_mismatch"), UiTheme.CORAL)
		Sfx.play("wrong")
		return
	if Nickname.error(_su_name.text) != "":
		_set_status(Nickname.error(_su_name.text), UiTheme.CORAL)
		Sfx.play("wrong")
		return
	var r: Dictionary = await Auth.sign_up(_su_email.text, _su_pw.text, _su_name.text)
	if not r["ok"]:
		Sfx.play("wrong")
		_set_status(r["text"], UiTheme.CORAL)
		return
	_cf_email = _su_email.text.strip_edges().to_lower()
	_login_email.text = _cf_email
	_pending_password = _su_pw.text
	_su_pw.text = ""
	_su_pw2.text = ""
	_resend_left = RESEND_COOLDOWN_SEC
	_show(Page.CONFIRM)
	_set_status("인증번호를 보냈습니다. 메일함(스팸함 포함)을 확인하세요.", UiTheme.OK)


func _submit_confirm() -> void:
	if Auth.busy:
		return
	var r: Dictionary = await Auth.confirm_sign_up(_cf_email, _cf_code.text)
	if not r["ok"]:
		Sfx.play("wrong")
		_set_status(r["text"], UiTheme.CORAL)
		_cf_code.grab_focus()
		return
	Sfx.play("coin")
	if _pending_password != "":
		var pw := _pending_password
		_pending_password = ""
		var login: Dictionary = await Auth.sign_in(_cf_email, pw)
		if login["ok"]:
			_done()
			return
	_show(Page.LOGIN)
	_login_email.text = _cf_email
	_set_status("인증이 끝났습니다. 로그인해 주세요.", UiTheme.OK)


func _resend() -> void:
	if Auth.busy or _resend_left > 0.0:
		return
	if _cf_email == "":
		_set_status("로그인 화면에 이메일을 먼저 입력하세요.", UiTheme.CORAL)
		return
	var r: Dictionary = await Auth.resend_code(_cf_email)
	if r["ok"]:
		_resend_left = RESEND_COOLDOWN_SEC
		_set_status("인증번호를 다시 보냈습니다.", UiTheme.OK)
		_cf_test_code.text = ("오프라인 테스트 코드: %s" % Auth.mock.last_code) if Backend.is_offline() and Auth.mock != null else ""
	else:
		_set_status(r["text"], UiTheme.CORAL)
	_sync_busy()


func _done() -> void:
	_pending_password = ""
	_login_pw.text = ""
	Sfx.play("open")
	hide()
	authenticated.emit()


func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	if _resend_left > 0.0:
		_resend_left -= delta
		_cf_resend.text = "다시 받기 (%d)" % ceili(_resend_left) if _resend_left > 0.0 else "다시 받기"
		_cf_resend.disabled = Auth.busy or _resend_left > 0.0
	queue_redraw()


## 배경: 밤바다 띠와 반짝이는 물결 (도트, 그라데이션 없음)
func _draw() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(0, 0, w, h), Color("10283a"))
	draw_rect(Rect2(0, h * 0.62, w, h * 0.38), Color("143447"))
	draw_rect(Rect2(0, h * 0.8, w, h * 0.2), Color("183d52"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 60:
		var x := rng.randf() * w
		var y := rng.randf() * h * 0.55
		var tw := 0.5 + 0.5 * sin(_time * (1.5 + rng.randf() * 2.0) + i)
		draw_rect(Rect2(floorf(x), floorf(y), 1, 1), Color(1, 1, 0.85, 0.25 + 0.6 * tw))
	for i in 40:
		var y := h * 0.64 + rng.randf() * h * 0.34
		var x := fposmod(rng.randf() * w + _time * (6.0 + rng.randf() * 10.0), w + 20.0) - 10.0
		draw_rect(Rect2(floorf(x), floorf(y), 6, 1), Color(UiTheme.FOAM, 0.35))
