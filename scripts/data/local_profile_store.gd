class_name LocalProfileStore
extends ProfileStore
## 계정별 로컬 프로필: user://accounts/<계정>/profile.cfg

const FILE := "profile.cfg"


func load_profile(account_dir: String) -> Dictionary:
	if account_dir == "":
		return {}
	var cfg := ConfigFile.new()
	if cfg.load(account_dir.path_join(FILE)) != OK:
		return {}
	return ProfileStore.sanitize({
		"nickname": cfg.get_value("profile", "nickname", ""),
		"look": cfg.get_value("profile", "look", -1),
		"updated_at": cfg.get_value("profile", "updated_at", 0),
	}, PlayerAvatar.LOOK_COUNT)


func save_profile(account_dir: String, profile: Dictionary) -> bool:
	if account_dir == "":
		return false
	var cfg := ConfigFile.new()
	cfg.set_value("profile", "nickname", profile.get("nickname", ""))
	cfg.set_value("profile", "look", int(profile.get("look", 0)))
	cfg.set_value("profile", "updated_at", int(profile.get("updated_at", 0)))
	return cfg.save(account_dir.path_join(FILE)) == OK
