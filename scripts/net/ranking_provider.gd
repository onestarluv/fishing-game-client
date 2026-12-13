class_name RankingProvider
extends RefCounted
## 전체 랭킹 데이터 공급자 인터페이스. Ranking 자동 로드가 모드에 따라 하나를 고른다.
##   - ServerRankingProvider  온라인. 서버 랭킹 API 가 생기면 연결 (지금은 "준비 중")
##   - MockRankingProvider    오프라인 테스트 데이터 (화면에 "테스트 데이터"로 표시)
##
## fetch() 결과 모양 (모든 공급자 공통):
##   {"status": "ok" | "not_available" | "error",
##    "entries": [{"rank": int, "name": String, "look": int, "value": int, "is_me": bool}],
##    "total": int,                    # 전체 인원 (페이지 계산)
##    "me": {"rank": int(-1 = 순위 밖), "value": int},
##    "source": String,                # 화면 아래 출처 표시
##    "test_data": bool,               # 실제 순위가 아님을 표시해야 하는지
##    "error_text": String}


func fetch(_kind: String, _page: int, _page_size: int) -> Dictionary:
	return result("not_available", [], 0, {"rank": -1, "value": 0}, "")


func source_label() -> String:
	return ""


static func result(status: String, entries: Array, total: int, me: Dictionary, source: String,
		test_data := false, error_text := "") -> Dictionary:
	return {"status": status, "entries": entries, "total": total, "me": me, "source": source,
		"test_data": test_data, "error_text": error_text}


## 값이 큰 순, 같으면 이름 순으로 순위를 매긴다. 같은 값은 같은 순위(1, 2, 2, 4).
static func rank_sorted(rows: Array) -> Array:
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["value"]) != int(b["value"]):
			return int(a["value"]) > int(b["value"])
		return str(a["name"]) < str(b["name"]))
	var prev := -1
	var rank := 0
	for i in rows.size():
		if int(rows[i]["value"]) != prev:
			rank = i + 1
			prev = int(rows[i]["value"])
		rows[i]["rank"] = rank
	return rows


## 정렬된 전체 목록에서 한 페이지와 내 순위를 꺼낸다
static func paginate(rows: Array, page: int, page_size: int, source: String, test_data := false) -> Dictionary:
	var me := {"rank": -1, "value": 0}
	for r in rows:
		if r.get("is_me", false):
			me = {"rank": int(r["rank"]), "value": int(r["value"])}
			break
	var start := clampi(page * page_size, 0, rows.size())
	return result("ok", rows.slice(start, start + page_size), rows.size(), me, source, test_data)
