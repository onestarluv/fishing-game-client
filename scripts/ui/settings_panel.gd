extends PixelWindow
## 설정 (Esc): 계정(캐릭터·닉네임 변경, 로그아웃) · 화면(전체화면) · 소리(전체·배경음·효과음, 음소거).
## 소리 설정은 기기별로 user://audio.cfg 에 저장한다(Sfx).

signal character_requested
signal logout_requested

const CHANNELS := [
	["master", "전체", "speaker"],
	["music", "배경음", "music"],
	["effects", "효과음", "bell"],
]

var _who: Label
var _account_note: Label
var _logout: Button
var _logout_armed: float = 0.0
var _fullscreen: Button
var _sliders := {}
var _mute: Button


func _init() -> void:
	setup("설정", "gear", Vector2(330, 0))


func _ready() -> void:
	# 계정
	var account := HBoxContainer.new()
	account.add_theme_constant_override("separation", 6)
	body.add_child(account)
	var face := PanelContainer.new()
	face.add_theme_stylebox_override("panel", UiTheme.frame(UiTheme.DEEP, 2, 2))
	account.add_child(face)
	var portrait := AvatarPreview.new()
	portrait.name = "Portrait"
	portrait.portrait = true
	portrait.animate = false
	portrait.custom_minimum_size = Vector2(32, 34)
	face.add_child(portrait)
	var who_col := VBoxContainer.new()
	who_col.add_theme_constant_override("separation", 0)
	who_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	account.add_child(who_col)
	_who = UiTheme.label("", UiTheme.PAPER)
	_who.clip_text = true
	who_col.add_child(_who)
	_account_note = UiTheme.label("", UiTheme.MUTED)
	_account_note.clip_text = true
	who_col.add_child(_account_note)
	var account_buttons := HBoxContainer.new()
	account_buttons.add_theme_constant_override("separation", 5)
	body.add_child(account_buttons)
	var change := UiTheme.icon_button("캐릭터·닉네임 변경", "user")
	change.pressed.connect(func():
		close()
		character_requested.emit())
	account_buttons.add_child(change)
	account_buttons.add_spacer(false)
	_logout = UiTheme.icon_button("로그아웃", "logout")
	_logout.pressed.connect(_on_logout)
	account_buttons.add_child(_logout)

	body.add_child(HSeparator.new())
	var screen := HBoxContainer.new()
	screen.add_theme_constant_override("separation", 6)
	body.add_child(screen)
	screen.add_child(UiTheme.label("화면", UiTheme.MUTED))
	screen.add_spacer(false)
	_fullscreen = UiTheme.icon_button("", "fullscreen", "전체화면 [F11]")
	_fullscreen.pressed.connect(func():
		toggle_fullscreen()
		_sync_fullscreen())
	screen.add_child(_fullscreen)

	body.add_child(HSeparator.new())
	var audio := VBoxContainer.new()
	audio.add_theme_constant_override("separation", 6)
	body.add_child(audio)
	for spec in CHANNELS:
		_add_row(audio, spec[0], spec[1], spec[2])
	var footer := HBoxContainer.new()
	audio.add_child(footer)
	_mute = Button.new()
	_mute.toggle_mode = true
	_mute.toggled.connect(_toggle_mute)
	footer.add_child(_mute)
	footer.add_spacer(false)
	var reset := Button.new()
	reset.text = "소리 기본값"
	reset.pressed.connect(_reset)
	footer.add_child(reset)


## 브라우저에서는 사용자 입력(클릭·키) 처리 중에만 전체화면이 허용된다
static func toggle_fullscreen() -> void:
	var full := DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)


func _sync_fullscreen() -> void:
	var full := DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	_fullscreen.text = "창 모드로" if full else "전체화면"


func _add_row(column: VBoxContainer, channel: String, caption: String, icon: String) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 20
	row.add_theme_constant_override("separation", 6)
	column.add_child(row)
	var symbol := TextureRect.new()
	symbol.texture = UiTheme.Icons.get_icon(icon)
	symbol.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	row.add_child(symbol)
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size.x = 43
	row.add_child(label)
	var slider := HSlider.new()
	slider.accessibility_name = caption
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.max_value = 100
	slider.step = 1
	row.add_child(slider)
	_sliders[channel] = slider
	var readout := Label.new()
	readout.custom_minimum_size.x = 38
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout.add_theme_color_override("font_color", UiTheme.PAPER)
	row.add_child(readout)
	slider.value_changed.connect(func(value: float):
		readout.text = "%d%%" % int(value)
		Sfx.set_level(channel, int(value)))
	if channel == "effects":
		slider.drag_ended.connect(func(changed: bool):
			if changed:
				Sfx.play("click"))
	slider.set_value_no_signal(Sfx.levels[channel])
	readout.text = "%d%%" % Sfx.levels[channel]


func open() -> void:
	_who.text = "%s  ·  %s" % [Account.nickname(), PlayerAvatar.look_name(Account.look())]
	var mode := "오프라인 테스트 계정" if Backend.is_offline() else "온라인"
	_account_note.text = "%s  %s" % [mode, _mask(Account.email)]
	var portrait: AvatarPreview = body.find_child("Portrait", true, false)
	portrait.look = Account.look()
	_logout_armed = 0.0
	_logout.text = "로그아웃"
	for channel in _sliders:
		_sliders[channel].set_value_no_signal(Sfx.levels[channel])
	_mute.set_pressed_no_signal(Sfx.muted)
	_update_mute_label()
	_sync_fullscreen()
	open_window()
	_sliders.master.grab_focus()


func close() -> void:
	close_window()


func close_window() -> void:
	if not is_open():
		return
	super.close_window()
	Sfx.flush_settings()


static func _mask(email: String) -> String:
	var at := email.find("@")
	if at <= 1:
		return email
	return email.substr(0, 2) + "***" + email.substr(at)


func _on_logout() -> void:
	if _logout_armed <= 0.0:
		_logout_armed = 3.0
		_logout.text = "한 번 더 누르면 로그아웃"
		Sfx.play("click")
		return
	close()
	logout_requested.emit()


func _process(delta: float) -> void:
	if _logout_armed > 0.0:
		_logout_armed -= delta
		if _logout_armed <= 0.0:
			_logout.text = "로그아웃"


func _toggle_mute(enabled: bool) -> void:
	Sfx.set_muted(enabled)
	_update_mute_label()
	Sfx.play("click")


func _update_mute_label() -> void:
	_mute.text = "음소거 해제" if Sfx.muted else "전체 음소거"


func _reset() -> void:
	for channel in _sliders:
		_sliders[channel].value = Sfx.DEFAULTS[channel]
	_mute.button_pressed = false
	Sfx.play("click")
