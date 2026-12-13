extends Node
## 현재 로그인한 계정 (자동 로드 Account).
##
## 계정마다 user://accounts/<키>/ 폴더를 따로 쓴다. 로그아웃하면 메모리의 계정 데이터를 모두 비우고,
## 다른 계정으로 로그인하면 그 계정의 폴더만 읽는다. 키는 Cognito sub 의 해시라 이메일이 경로에 드러나지 않는다.
##
##   profile.cfg          닉네임·외형 (ProfileStore)
##   save.json            잔액·가방·낚싯대 캐시, 도감, 누적 기록 (GameState)
##   pending_ops.json     결과를 아직 확인하지 못한 요청(같은 멱등성 키로 다시 확인) (Backend)
##   mock_server.json     오프라인 목업 서버의 이 계정 상태 (오프라인만)

signal changed                 # 로그인·로그아웃으로 계정이 바뀜
signal profile_changed

const ROOT := "user://accounts/"
const LEGACY_MARK := "user://accounts/.legacy_migrated"

var key: String = ""
var email: String = ""
var sub: String = ""
var offline: bool = true
var profile: Dictionary = {}
var nickname_hint: String = ""
var store: ProfileStore = LocalProfileStore.new()
var persist: bool = true


func _ready() -> void:
	persist = not OS.get_cmdline_user_args().has("--no-save")


func is_active() -> bool:
	return key != ""


static func key_for(p_sub: String, p_offline: bool) -> String:
	return ("off-" if p_offline else "on-") + p_sub.sha256_text().substr(0, 20)


## 로그인 직후. 계정 폴더를 준비하고 프로필을 읽는다.
func begin(p_sub: String, p_email: String, p_offline: bool, p_nickname_hint: String = "") -> void:
	key = key_for(p_sub, p_offline)
	sub = p_sub
	email = p_email
	offline = p_offline
	nickname_hint = p_nickname_hint if Nickname.is_valid(p_nickname_hint) else ""
	if persist:
		DirAccess.make_dir_recursive_absolute(dir())
		if offline:
			_migrate_legacy()
	profile = store.load_profile(dir()) if persist else {}
	changed.emit()


## 로그아웃. 메모리에서 계정 데이터를 지운다(파일은 계정 폴더에 남아 다음 로그인 때 복원).
func end() -> void:
	key = ""
	sub = ""
	email = ""
	profile = {}
	nickname_hint = ""
	changed.emit()


func dir() -> String:
	return ROOT + key + "/" if key != "" else ""


## 계정 폴더 안 파일 경로. 저장하지 않는 실행(--no-save)이나 로그아웃 상태면 "".
func path(file_name: String) -> String:
	if not persist or key == "":
		return ""
	return dir() + file_name


func has_profile() -> bool:
	return not profile.is_empty()


func nickname() -> String:
	return str(profile.get("nickname", nickname_hint))


func look() -> int:
	return int(profile.get("look", 0))


## 닉네임·외형 저장. 오류 문구를 돌려주고, 성공하면 "".
func set_profile(p_nickname: String, p_look: int) -> String:
	var err := Nickname.error(p_nickname)
	if err != "":
		return err
	if p_look < 0 or p_look >= PlayerAvatar.LOOK_COUNT:
		return "캐릭터를 골라 주세요."
	profile = {"nickname": Nickname.clean(p_nickname), "look": p_look, "updated_at": int(Time.get_unix_time_from_system())}
	if persist and key != "" and not store.save_profile(dir(), profile):
		profile_changed.emit()
		return "save_failed"
	profile_changed.emit()
	return ""


## 계정 폴더를 쓰기 전(이전 버전)의 기기 저장 파일을 처음 로그인한 오프라인 계정으로 옮긴다. 한 번만.
func _migrate_legacy() -> void:
	if FileAccess.file_exists(LEGACY_MARK):
		return
	var moved := false
	for pair in [["user://save.json", "save.json"], ["user://mock_server.json", "mock_server.json"]]:
		if FileAccess.file_exists(pair[0]) and not FileAccess.file_exists(dir() + pair[1]):
			DirAccess.copy_absolute(pair[0], dir() + pair[1])
			moved = true
	var old_name := ConfigFile.new()
	if old_name.load("user://nickname.cfg") == OK and nickname_hint == "":
		var n := str(old_name.get_value("player", "nickname", ""))
		if Nickname.is_valid(n):
			nickname_hint = n
			moved = true
	var mark := FileAccess.open(LEGACY_MARK, FileAccess.WRITE)
	if mark != null:
		mark.store_string("migrated to %s\n" % key if moved else "nothing to migrate\n")
