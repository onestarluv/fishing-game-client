class_name MockRankingProvider
extends RankingProvider
## 오프라인 테스트용 전체 랭킹. 고정된 가짜 낚시꾼 40명 + 나(이 기기의 누적 기록).
## 화면에는 반드시 "오프라인 테스트 데이터"로 표시한다(test_data = true). 실제 온라인 순위가 아니다.

const ADJECTIVES := ["졸린", "새벽", "느긋한", "재빠른", "운좋은", "조용한", "배고픈", "꼼꼼한", "수상한", "용감한"]
const NOUNS := ["강태공", "낚시꾼", "갈매기", "선장", "어부", "찌", "뜰채", "미끼", "릴", "구명조끼"]
const PLAYERS := 40

var fail_next: int = 0         # 테스트: 다음 N번은 오류
var latency_sec: float = 0.25
var _rows_cache: Dictionary = {}


func fetch(kind: String, page: int, page_size: int) -> Dictionary:
	if latency_sec > 0.0 and Engine.get_main_loop() != null:
		await (Engine.get_main_loop() as SceneTree).create_timer(latency_sec).timeout
	if fail_next > 0:
		fail_next -= 1
		return RankingProvider.result("error", [], 0, {"rank": -1, "value": 0}, source_label(), true, "테스트 오류: 랭킹을 불러오지 못했습니다")
	var rows: Array = []
	for r in _fake_rows(kind):
		rows.append(r.duplicate())
	rows.append({"name": Account.nickname() if Account.nickname() != "" else "나", "look": Account.look(),
		"value": GameState.record_value(kind), "is_me": true})
	return RankingProvider.paginate(RankingProvider.rank_sorted(rows), page, page_size, source_label(), true)


func source_label() -> String:
	return "오프라인 테스트 데이터 (실제 순위 아님)"


func _fake_rows(kind: String) -> Array:
	if _rows_cache.has(kind):
		return _rows_cache[kind]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("ranking-" + kind)
	var rows: Array = []
	for i in PLAYERS:
		# 10명 묶음마다 명사 순서를 밀어 40명 이름이 모두 다르게 한다
		var nick := "%s %s" % [ADJECTIVES[i % ADJECTIVES.size()], NOUNS[(i * 7 + (i / 10) * 3 + 3) % NOUNS.size()]]
		var skill := pow(rng.randf(), 1.8)
		var value := 0
		match kind:
			"catches":
				value = int(skill * 900)
			"rare":
				value = int(skill * skill * 14)
			"earnings":
				value = int(skill * 42000)
			"rod":
				value = int(round(skill * 5))
			"dex":
				value = int(round(2 + skill * 8))
		rows.append({"name": nick, "look": i % PlayerAvatar.LOOK_COUNT, "value": value, "is_me": false})
	_rows_cache[kind] = rows
	return rows
