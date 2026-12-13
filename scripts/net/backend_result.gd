class_name BackendResult
extends RefCounted
## 백엔드 응답 한 건.
##
## 백엔드 임시 계약(docs/api-contract.md Step 9.1~9.3)의 공통 응답 봉투:
##   {"request_id": "<UUID>", "ok": true,  "data": {...}, "error_code": null}
##   {"request_id": "<UUID>", "ok": false, "data": null, "error_code": "commit_outcome_unknown", "retry": "same_idempotency_key"}
## 수량·금액·단계 같은 정수는 10진 문자열로 온다. get_int() 로 범위를 확인하며 꺼낸다.

## 같은 멱등성 키로 다시 보내야 하는 오류. 새 키를 만들면 보상이 두 번 지급될 수 있다.
const RETRY_SAME_KEY_CODES: Array[String] = [
	"commit_outcome_unknown",        # 커밋 여부 불명
	"committed_response_unavailable",  # 커밋은 됐지만 응답 생성 실패
	"temporarily_unavailable",       # 일시적 제한
	"network_error",                 # (클라이언트) 연결 실패 — 서버 도달 여부 불명
	"timeout",                       # (클라이언트) 응답 시간 초과 — 커밋 여부 불명
]

## 사람이 읽을 오류 문구
const ERROR_TEXT := {
	"authentication_required": "로그인이 필요합니다",
	"invalid_input": "잘못된 요청입니다",
	"resource_not_found": "대상을 찾을 수 없습니다",
	"insufficient_balance": "골드가 부족합니다",
	"insufficient_inventory": "가방에 그만큼 없습니다",
	"data_conflict": "다른 요청과 충돌했습니다",
	"temporarily_unavailable": "서버가 잠시 바쁩니다",
	"commit_outcome_unknown": "처리 결과를 확인하지 못했습니다",
	"committed_response_unavailable": "처리는 됐지만 결과를 받지 못했습니다",
	"internal_error": "서버 오류",
	"network_error": "서버에 연결하지 못했습니다",
	"timeout": "응답 시간이 초과되었습니다",
	"invalid_response": "서버 응답 형식이 올바르지 않습니다",
	"not_implemented": "백엔드에 아직 없는 기능입니다",
	"not_configured": "서버 주소(config/deploy.cfg)가 설정되지 않았습니다",
	"forbidden": "요청이 거부되었습니다",
	"busy": "이전 요청을 처리하는 중입니다",
	"pending_unresolved": "이전 요청의 결과를 확인하는 중입니다. 잠시 뒤 다시 시도하세요",
}

const _INT64_MAX_STR := "9223372036854775807"

var operation: String = ""
var idempotency_key: String = ""
var ok: bool = false
var data: Dictionary = {}
var error_code: String = ""
var request_id: String = ""
var retry: String = ""
var http_status: int = 0
var attempts: int = 1
## 이전에 결과를 몰랐던 요청을 같은 키로 다시 보내 회수한 결과인지
var recovered: bool = false


static func failure(code: String, op: String = "", key: String = "") -> BackendResult:
	var r := BackendResult.new()
	r.ok = false
	r.error_code = code
	r.operation = op
	r.idempotency_key = key
	return r


## 응답 봉투(파싱된 JSON)를 검사해 BackendResult 로 만든다. 형식이 틀리면 invalid_response.
static func from_envelope(env: Variant, op: String = "", key: String = "") -> BackendResult:
	if typeof(env) != TYPE_DICTIONARY or typeof(env.get("ok")) != TYPE_BOOL:
		return failure("invalid_response", op, key)
	var r := BackendResult.new()
	r.operation = op
	r.idempotency_key = key
	r.ok = env["ok"]
	r.request_id = str(env.get("request_id", "")) if env.get("request_id") != null else ""
	if r.ok:
		if typeof(env.get("data")) != TYPE_DICTIONARY:
			return failure("invalid_response", op, key)
		r.data = env["data"]
	else:
		var code: Variant = env.get("error_code")
		if typeof(code) != TYPE_STRING or code == "":
			return failure("invalid_response", op, key)
		r.error_code = code
		if typeof(env.get("retry")) == TYPE_STRING:
			r.retry = env["retry"]
	return r


func should_retry_same_key() -> bool:
	return not ok and (error_code in RETRY_SAME_KEY_CODES or retry == "same_idempotency_key")


## 처리됐는지 알 수 없는 실패 (같은 키로 나중에 다시 확인해야 함)
func is_uncertain() -> bool:
	return not ok and error_code in ["commit_outcome_unknown", "committed_response_unavailable", "network_error", "timeout"]


func error_text() -> String:
	return str(ERROR_TEXT.get(error_code, error_code))


func get_str(field: String) -> String:
	var v: Variant = data.get(field)
	return v if typeof(v) == TYPE_STRING else ""


## data[field] 의 10진 문자열 정수를 int 로. 형식이 틀리거나 64비트 범위를 넘으면 null.
func get_int(field: String) -> Variant:
	return parse_decimal_int(data.get(field))


## "0", "42" 같은 정규 10진 문자열만 받는다 (부호·앞자리 0·소수·float 거부).
## JSON 숫자(float)로 왕복시키지 않고 문자열에서 바로 변환해 정밀도를 잃지 않는다.
static func parse_decimal_int(v: Variant) -> Variant:
	if typeof(v) != TYPE_STRING:
		return null
	var s: String = v
	if s.is_empty() or s.length() > _INT64_MAX_STR.length():
		return null
	if s.length() > 1 and s[0] == "0":
		return null
	for i in s.length():
		var c := s.unicode_at(i)
		if c < 48 or c > 57:
			return null
	if s.length() == _INT64_MAX_STR.length() and s > _INT64_MAX_STR:
		return null
	return s.to_int()


func _to_string() -> String:
	if ok:
		return "[%s ok key=%s req=%s data=%s]" % [operation, idempotency_key, request_id, data]
	return "[%s FAIL %s key=%s req=%s]" % [operation, error_code, idempotency_key, request_id]
