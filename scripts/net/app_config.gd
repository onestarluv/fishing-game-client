class_name AppConfig
extends RefCounted
## 설정 파일 세 개를 순서대로 겹쳐 읽는다. 뒤 파일의 값이 앞 파일을 덮는다.
##
##   1. res://config/backend.cfg        기본값 (Git 포함, 오프라인)
##   2. res://config/deploy.cfg         배포 출력값: RestApiUrl·WebSocketUrl·UserPoolClientId (Git 제외, 웹 빌드에 포함)
##   3. res://config/backend.local.cfg  개인 개발용 덮어쓰기 (Git 제외, 웹 빌드에서도 제외)
##
## 배포 출력값은 공개 클라이언트가 브라우저에서 그대로 쓰는 값이라 비밀이 아니다.
## 토큰·비밀번호는 어떤 설정 파일에도 넣지 않는다(로그인하면 user:// 의 세션 파일에만 저장).

const PATHS: Array[String] = [
	"res://config/backend.cfg",
	"res://config/deploy.cfg",
	"res://config/backend.local.cfg",
]

static var _merged: ConfigFile = null
static var loaded_paths: Array[String] = []


static func data() -> ConfigFile:
	if _merged == null:
		reload()
	return _merged


static func reload() -> void:
	_merged = ConfigFile.new()
	loaded_paths.clear()
	for path in PATHS:
		if not FileAccess.file_exists(path):
			continue
		var cfg := ConfigFile.new()
		if cfg.load(path) != OK:
			push_warning("설정 파일을 읽지 못했습니다: %s" % path)
			continue
		loaded_paths.append(path)
		for section in cfg.get_sections():
			for key in cfg.get_section_keys(section):
				_merged.set_value(section, key, cfg.get_value(section, key))


static func value(section: String, key: String, default: Variant = null) -> Variant:
	return data().get_value(section, key, default)


## 테스트용: 값을 바꿔 끼운다
static func override(section: String, key: String, v: Variant) -> void:
	data().set_value(section, key, v)
