class_name ProfileStore
extends RefCounted
## 캐릭터 프로필(닉네임·외형) 저장소 인터페이스.
##
## 지금 서버에는 외형을 저장하는 API 가 없다(Cognito 에는 닉네임 preferred_username 만 있다).
## 그래서 LocalProfileStore 가 계정별 폴더(user://accounts/<계정>/profile.cfg)에 저장하고,
## 서버 API 가 생기면 같은 load_profile/save_profile 을 구현한 ServerProfileStore 로 바꿔 끼우면 된다
## (Account.store 한 곳). 프로필 모양: {"nickname": String, "look": int(0~7), "updated_at": int}


## 저장된 프로필. 없으면 {}.
func load_profile(_account_dir: String) -> Dictionary:
	return {}


## 저장 성공 여부
func save_profile(_account_dir: String, _profile: Dictionary) -> bool:
	return false


## 프로필 사전의 값이 올바른지 확인하고 정리한다. 틀리면 {}.
static func sanitize(raw: Variant, look_count: int) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var nickname := str(raw.get("nickname", ""))
	var look: Variant = raw.get("look", -1)
	if not Nickname.is_valid(nickname) or typeof(look) not in [TYPE_INT, TYPE_FLOAT]:
		return {}
	var l := int(look)
	if l < 0 or l >= look_count:
		return {}
	return {"nickname": Nickname.clean(nickname), "look": l, "updated_at": int(raw.get("updated_at", 0))}
