class_name ServerRankingProvider
extends RankingProvider
## 온라인 전체 랭킹. 지금 서버(B·C)에는 랭킹 API 가 없어서 요청을 보내지 않고 "준비 중"을 돌려준다.
## (없는 API 를 임의로 부르지 않는다.)
##
## 서버에 요청할 API 후보 (README "B 담당자에게 요청할 API"):
##   GET {base_url}/rankings/{kind}?page=<0부터>&size=<개수>      Authorization: Bearer <AccessToken>
##   kind = catches | rare | earnings | rod | dex
##   응답 봉투: {"ok": true, "data": {"entries": [{"rank":"1","name":"…","look":"3","value":"120"}],
##              "total":"57", "me": {"rank":"12","value":"40"}}, "error_code": null}
##   숫자는 모두 10진 문자열.
## 서버가 생기면 config [ranking] api_path 를 채우고 fetch() 에서 HttpSender 로 GET 을 보내면 된다.
## 응답 해석은 parse_response() 에 미리 구현해 두었다(smoke_test 가 검사).


func fetch(_kind: String, _page: int, _page_size: int) -> Dictionary:
	return RankingProvider.result("not_available", [], 0, {"rank": -1, "value": GameState.record_value(_kind)},
		"서버 전체 랭킹 API 준비 중")


func source_label() -> String:
	return "서버 전체 랭킹"


## 서버 응답 봉투 → 공통 결과. 형식이 틀리면 status "error".
static func parse_response(env: Variant) -> Dictionary:
	var res := BackendResult.from_envelope(env, "ranking")
	if not res.ok:
		return RankingProvider.result("error", [], 0, {"rank": -1, "value": 0}, "서버 전체 랭킹", false, res.error_text())
	var entries: Array = []
	for e in res.data.get("entries", []):
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var rank: Variant = BackendResult.parse_decimal_int(e.get("rank"))
		var value: Variant = BackendResult.parse_decimal_int(e.get("value"))
		var look: Variant = BackendResult.parse_decimal_int(e.get("look", "0"))
		if rank == null or value == null:
			continue
		entries.append({"rank": rank, "name": str(e.get("name", "?")).substr(0, Nickname.MAX_LEN),
			"look": clampi(look if look != null else 0, 0, PlayerAvatar.LOOK_COUNT - 1), "value": value,
			"is_me": bool(e.get("me", false))})
	var total: Variant = BackendResult.parse_decimal_int(res.data.get("total", str(entries.size())))
	var me_raw: Dictionary = res.data.get("me", {}) if typeof(res.data.get("me")) == TYPE_DICTIONARY else {}
	var me_rank: Variant = BackendResult.parse_decimal_int(me_raw.get("rank"))
	var me_value: Variant = BackendResult.parse_decimal_int(me_raw.get("value"))
	return RankingProvider.result("ok", entries, total if total != null else entries.size(),
		{"rank": me_rank if me_rank != null else -1, "value": me_value if me_value != null else 0}, "서버 전체 랭킹")
