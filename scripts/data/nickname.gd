class_name Nickname
extends RefCounted
## 닉네임 규칙. 서버(realtime/protocol.clean_name)는 16자로 자르고 출력 불가 문자를 지운다.
## 클라이언트는 잘리기 전에 미리 막아서, 내가 보는 이름과 남이 보는 이름이 같게 한다.
##
## - 앞뒤 공백 제거 후 2~16자
## - 한글(완성형)·영문·숫자·밑줄(_)·하이픈(-)·마침표(.)·공백
## - 공백은 단어 사이에 하나만 (연속 공백 금지)
## - 같은 글자 반복으로만 된 이름이나 숫자로만 된 이름 금지

const MIN_LEN := 2
const MAX_LEN := 16


## 앞뒤 공백을 지운 이름
static func clean(text: String) -> String:
	return text.strip_edges()


## 오류 문구. 문제가 없으면 "".
static func error(text: String) -> String:
	var s := clean(text)
	if s.is_empty():
		return "닉네임을 입력해 주세요."
	if s.length() < MIN_LEN:
		return "닉네임은 %d자 이상이어야 해요." % MIN_LEN
	if s.length() > MAX_LEN:
		return "닉네임은 %d자까지 쓸 수 있어요. (지금 %d자)" % [MAX_LEN, s.length()]
	if s.contains("  "):
		return "공백은 한 칸씩만 쓸 수 있어요."
	var only_digits := true
	for i in s.length():
		var c := s.unicode_at(i)
		if not _allowed(c):
			return "한글·영문·숫자와 _ - . 공백만 쓸 수 있어요."
		if c < 48 or c > 57:
			only_digits = false
	if only_digits:
		return "숫자로만 된 닉네임은 쓸 수 없어요."
	if s.length() >= 3 and s == s[0].repeat(s.length()):
		return "같은 글자만 반복한 닉네임은 쓸 수 없어요."
	return ""


static func is_valid(text: String) -> bool:
	return error(text) == ""


static func _allowed(c: int) -> bool:
	return (c >= 0xAC00 and c <= 0xD7A3) \
		or (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) \
		or c == 95 or c == 45 or c == 46 or c == 32
