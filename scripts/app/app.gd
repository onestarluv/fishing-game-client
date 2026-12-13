extends Node
## 게임의 뿌리 장면 (scenes/app.tscn, 실행 시작 장면).
##
##   시작 → LoginScreen (저장된 세션이면 자동 로그인) → Auth.signed_in
##        → Account.begin(계정별 저장 폴더) → 결과 모르는 요청 회수 → 항구 장면(main.tscn)
##   로그아웃 / 로그인 만료 → 항구 장면 제거 → Account.end() (메모리의 계정 데이터 비움) → 로그인 화면
##
## F11 은 어디서든 전체화면 전환. 브라우저에서는 사용자 입력이 있어야 전체화면·소리가 허용되므로
## 키·클릭 이벤트 안에서 바로 처리한다.

const WORLD_SCENE := preload("res://scenes/main.tscn")
const SettingsPanel := preload("res://scripts/ui/settings_panel.gd")

var world: Node = null
var login: LoginScreen
var _ui: CanvasLayer


func _ready() -> void:
	get_window().oversampling_override = 3.0
	_ui = CanvasLayer.new()
	_ui.layer = 10
	add_child(_ui)
	login = LoginScreen.new()
	_ui.add_child(login)
	login.authenticated.connect(_enter_game)
	Auth.signed_out.connect(_on_signed_out)
	login.start()


func _enter_game() -> void:
	if world != null:
		return
	Account.begin(Auth.sub, Auth.email, Auth.offline, Auth.nickname_hint)
	login.hide()
	world = WORLD_SCENE.instantiate()
	world.logout_requested.connect(_logout)
	add_child(world)
	if Backend.pending_count() > 0:
		Backend.resolve_pending()


func _logout() -> void:
	await Auth.sign_out()   # signed_out("logout") → _on_signed_out


func _on_signed_out(reason: String) -> void:
	_leave_world()
	login.start("로그아웃했습니다." if reason == "logout" else Auth.error_text("expired"))


func _leave_world() -> void:
	if world != null:
		remove_child(world)   # _exit_tree 에서 Lobby.leave()
		world.queue_free()
		world = null
	Account.end()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		SettingsPanel.toggle_fullscreen()
		get_viewport().set_input_as_handled()
