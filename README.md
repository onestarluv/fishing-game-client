# 낚시 온라인 (가제) — Godot 클라이언트 기본 틀

여러 플레이어가 한 선착장에 모여 함께 낚시하는 **온라인 낚시 게임**의 Godot 4 클라이언트 기본 틀입니다.
낚시 판정·보상은 팀 백엔드 [yohan-Park0713/fishing-game-backend](https://github.com/yohan-Park0713/fishing-game-backend)
(Python·Lambda·DynamoDB)의 데이터 구조와 응답 형식에 맞췄습니다.
서버가 없어도 **오프라인 목업 모드**로 돌아갑니다. 이때 가짜 플레이어(봇)가 같은 선착장에서 함께 낚시합니다.

- 엔진: Godot **4.7** (4.7.2-stable에서 확인)
- 화면: 640×360 픽셀 아트, 창 1280×720(2배)
- 월드: 폭 1280. 선착장 2줄 × 16자리 = 32명. 카메라가 내 캐릭터를 따라가며, 한 화면에 자리 16개가 보입니다

## 실행

**처음 한 번:** 그래픽·BGM·폰트는 재배포가 금지됐거나 라이선스 파일을 함께 넣어야 해서 Git에 올리지 않습니다.
아래 스크립트로 원본에서 사본을 만듭니다(원본은 읽기만 합니다).

```bash
bash tools/copy_assets.sh
# 원본 위치가 다르면: HANSEUL_DIR="D:/hanseul" LIMEZU_DIR="D:/2d assets" bash tools/copy_assets.sh
```

그다음 Godot 4.7에서 `project.godot`을 열고 F5를 누릅니다. 명령줄에서 실행하려면:

```bash
"D:/Godot/Godot_v4.7.2-stable_win64.exe" --path .
```

에셋 없이도 실행은 됩니다. 이때 캐릭터와 물고기는 도형으로 대신 그려지고, 소리가 나지 않으며, 기본 폰트가 쓰입니다.

| 키 | 동작 |
|---|---|
| Space / 마우스 왼쪽 (누르고 있다가 떼기) | 던지기. 힘을 많이 모을수록 입질이 빨리 옵니다 |
| Space (`!`가 떴을 때) | 챔질 |
| Space 누르고 있기 (릴링) | 초록 잡기 구간이 올라갑니다. 떼면 내려갑니다 |
| ← → / A D | 같은 줄의 빈자리로 옮기기 (대기 중일 때) |
| ↑ ↓ / W S | 다른 줄 선착장으로 옮기기 |
| Tab / I · B · U | 가방 · 도감 · 상점 (Tab이나 Esc로 닫기) |

## 테스트

```bash
# 헤드리스 흐름 테스트 (실패 개수가 종료 코드)
"D:/Godot/Godot_v4.7.2-stable_win64.exe" --headless --path . res://tests/smoke_test.tscn -- --no-save
# 주요 화면 PNG 저장
"D:/Godot/Godot_v4.7.2-stable_win64.exe" --path . res://tests/screenshot.tscn -- --no-save --out=shots
```

`smoke_test`가 검사하는 항목:

- 물고기 데이터 (ID 규칙, 확률 합, 가중치 추첨)
- 10진 문자열 정수 파싱
- 응답 봉투 검증
- 목업 백엔드의 입력 검증·오류 코드·멱등성
- 커밋 결과 불명 → 같은 키로 재시도 → 보상이 한 번만 지급되는지
- 선착장 접속(나 + 봇)과 자리 중복 없음
- 낚시 한 사이클 자동 플레이 → 가방 +1, 내 획득이 방 알림으로 돌아오는지
- 다른 플레이어 상태 수신
- 자리 옮기기 (빈자리, 남의 자리 거부, 다른 줄)
- 퇴장

`--no-save`를 붙이면 `user://`의 저장 파일을 건드리지 않습니다.

## 구조 한눈에

```text
            HTTP (요청-응답, 멱등성 키)                      WebSocket (실시간, 방 단위)
 ┌──────────┐  fish / sell / upgrade   ┌────────────┐    ┌───────────┐ join/move/state  ┌──────────────┐
 │ Backend  │ ───────────────────────▶ │ 백엔드     │    │  Lobby    │ ───────────────▶ │ 실시간 서버  │
 │ (autoload)│ ◀── {ok,data,error_code} │ Lambda     │    │ (autoload)│ ◀─ welcome/joined │ (미정, 팀    │
 └────┬─────┘                           │ DynamoDB   │──▶│           │   left/moved/    │  합의 대상)  │
      │ 오프라인: MockBackend           └────────────┘ catch       │   state/catch    └──────────────┘
      ▼                                  (보상 커밋 후 방송)        │ 오프라인: MockPresence(봇)
  GameState (잔액·가방 캐시, 도감)                        fishing_scene (선착장, 아바타, 피드)
```

- **Backend**: 돈과 아이템이 걸린 판정을 맡습니다(낚시 보상, 판매, 강화). 서버가 결정하고, 클라이언트는 결과만 반영합니다.
- **Lobby**: 같은 방 사람들의 자리·상태·획득 소식을 맡습니다. 보여 주기용이라 결과를 바꾸지 않습니다.
  - 획득 알림(`catch`)은 클라이언트가 보내지 않습니다. 서버가 낚시 보상을 커밋한 뒤 방에 알립니다(조작 방지).

## 게임 흐름 (내 캐릭터)

```text
CONNECTING ─(welcome)→ READY ─(누르기)→ CHARGING ─(떼기)→ CASTING → WAITING ─→ BITE(!) ─(누르기)→ REELING
                         ↑                                    너무 일찍 누름 ┘   시간 초과 ┘           │ 진행도 0% → 줄 끊어짐
                         └──── RESULT ←── RESOLVING: await Backend.fish() ←──────────────────────── 진행도 100%
```

각 단계에 맞춰 상태 이름(`idle`·`charging`·`casting`·`waiting`·`bite`·`reeling`·`caught`)을 `Lobby.set_local_state()`로 보냅니다.
다른 클라이언트는 이 상태로 아바타 애니메이션을 맞춥니다.

**어떤 물고기인지는 서버가 정합니다.** 미니게임에 성공한 뒤에만 `fish` 요청을 보내고, 응답의 `fishId`로 처음 알게 됩니다.
실패한 시도에는 보상 요청을 보내지 않습니다. 백엔드의 낚시 요청은 보상을 바로 커밋하기 때문입니다.

## 파일 구조

```text
project.godot          자동 로드: FishDB, Backend, GameState, Lobby, Sfx
config/backend.cfg     모드(offline/online), HTTP 주소·경로·헤더, WebSocket 주소·방, 목업 설정
                       (개인 값은 config/backend.local.cfg, Git 제외)
data/fish.json         물고기 10종 · 등급 6단계 · 아이콘 정의
scenes/main.tscn       선착장 장면 (노드는 스크립트가 만든다)
scripts/
  autoload/
    fish_db.gd         fish.json → FishData. 표시 확률, 목업용 가중치 추첨, 아이콘
    backend.gd         HTTP API 계층: fish() / sell() / upgrade() / fetch_profile(). 멱등성 키·재시도
    game_state.gd      잔액·가방·낚싯대 단계(서버 응답 캐시) + 도감(클라이언트 저장)
    lobby.gd           실시간 방: 플레이어 목록·자리·상태·획득 알림. 메시지 프로토콜 정의
    sfx.gd             효과음·BGM
  data/fish_data.gd    물고기 Resource (class_name FishData)
  net/
    backend_result.gd  응답 봉투 파싱, 10진 문자열 정수 변환, 재시도 판단
    mock_backend.gd    오프라인 HTTP 목업 (백엔드와 같은 검증·오류 코드·멱등성)
    mock_presence.gd   오프라인 실시간 목업 (봇 입장·퇴장·낚시, 내 획득 방송)
    websocket_presence.gd  온라인 실시간 전송 (WebSocketPeer, 자동 재접속)
  world/player_avatar.gd   플레이어 한 명 (이름표, 상태별 애니메이션, ! 표시, 찌 물결, 획득 물고기 띄우기)
  fishing/
    fishing_scene.gd   상태 기계, 카메라, 아바타 관리, 피드, 배경 그리기
    reel_minigame.gd   릴링 미니게임
  ui/
    collection_panel.gd  가방 / 도감 / 상점 화면 뼈대
    fish_icon_view.gd    물고기 아이콘 (텍스처 없으면 도형, 못 잡았으면 실루엣)
tests/                 smoke_test, screenshot
tools/copy_assets.sh   에셋 사본 만들기
```

## 백엔드(HTTP)와 맞춘 것

백엔드 저장소의 `docs/api-contract.md`, `docs/client-integration.md`, `docs/database-design.md`를 기준으로 했습니다.
백엔드 문서 스스로 **임시 계약**이라고 밝히고 있습니다.

| 백엔드 | 클라이언트 |
|---|---|
| `BalanceSettings`: 물고기 ID → 가중치. `FishingEngine.draw()`가 가중치에 비례해 추첨 | `fish.json`의 `id`·`weight`. 목업 추첨도 같은 규칙(가중치 0 제외)을 따릅니다 |
| ID 규칙: 비어 있지 않고 공백·출력 불가 문자 없음 | `FishData.is_valid_id()` |
| 시세 정책의 기준가, 판매 단가는 서버가 결정 | `base_price`는 표시용. 실제 판매가는 응답의 `unitPrice` |
| 낚시 본문 `{}` → `{fishId, quantity}` | `Backend.fish()` |
| 판매 `{fishId, quantity(JSON 정수)}` → `{fishId, quantity, unitPrice, totalAmount}` | `Backend.sell(id, n)` |
| 업그레이드 `{targetId}` → `{targetId, previousState, nextState, cost}` | `Backend.upgrade("rod")` |
| 응답 봉투 `{request_id, ok, data, error_code, retry?}` | `BackendResult.from_envelope()` |
| 정수는 10진 문자열. Godot int·JSON 숫자 정밀도에 주의하라는 안내 | `parse_decimal_int()`: 문자열에서 바로 int64로 바꾸고, 범위를 넘으면 거부합니다(float 경유 없음) |
| 멱등성 키: ASCII 영숫자 `.` `_` `-`, 1~128자. 같은 키·다른 입력은 `data_conflict` | 행동마다 `op-<24 hex>` 새 키. 목업도 같은 규칙으로 처리합니다 |
| `commit_outcome_unknown`·`committed_response_unavailable`·`temporarily_unavailable`은 **같은 키**로 재시도 | 네트워크 오류·시간 초과도 같은 키로 최대 2회 재시도합니다(지수 백오프 + 지터) |
| 본문에 userId·확률·가격·비용을 넣지 않음, 여분 필드 거부 | 보내지 않습니다. 목업도 거부합니다 |
| 오류 코드 `authentication_required`·`invalid_input`·`resource_not_found`·`insufficient_balance`·`insufficient_inventory`·`data_conflict`·`internal_error` | `BackendResult.ERROR_TEXT`에 한국어 문구가 있습니다 |

## 실시간(Lobby) 메시지 제안안

백엔드에는 아직 실시간 채널이 없습니다(문서에 WebSocket 형식·인증은 팀 합의 대상으로 적혀 있음).
아래는 클라이언트가 지금 쓰는 형식이고, 목업과 WebSocket 전송이 똑같이 씁니다. 모든 메시지는 JSON 텍스트 프레임입니다.

| 방향 | 메시지 | 설명 |
|---|---|---|
| 클라 → 서버 | `{"type":"join","room":"pier-1","name":"…","look":3}` | 방 입장. 실제 표시 이름은 서버(사용자 META `display_name` 후보)가 정하는 것이 맞습니다 |
| 클라 → 서버 | `{"type":"move","spot":12}` | 자리 이동 요청. 서버가 빈자리인지 확인합니다 |
| 클라 → 서버 | `{"type":"state","state":"waiting"}` | 낚시 단계 공유 (보여 주기용) |
| 서버 → 클라 | `{"type":"welcome","you":{player},"players":[{player},…]}` | 입장 확인, 서버가 정한 내 ID·자리, 기존 플레이어 목록 |
| 서버 → 클라 | `{"type":"joined","player":{player}}` / `{"type":"left","id":"…"}` | 입장·퇴장 |
| 서버 → 클라 | `{"type":"moved","id":"…","spot":12}` / `{"type":"state","id":"…","state":"bite"}` | 자리·상태 변경 (내 것도 돌아옵니다) |
| 서버 → 클라 | `{"type":"catch","id":"…","fishId":"golden_carp"}` | **서버가 낚시 보상 커밋 뒤에** 방 전체에 알림 |
| 서버 → 클라 | `{"type":"error","code":"spot_taken"}` | 요청 거부 |

`player`는 `{id, name, look, spot, state}`입니다. 자리 번호는 `줄 × 16 + 칸`입니다(`Lobby.SPOTS_PER_ROW`, `ROWS`).

API Gateway WebSocket으로 만든다면 서버 쪽에서 맡을 일:

- `$connect` 인증과, 연결 ID ↔ 사용자 매핑
- 방별 연결 목록, 자리 점유 관리
- `fish` Lambda 커밋 뒤 방 전체에 `catch` 방송

## 연동 지점 (팀 합의 후 바꿀 곳)

1. **HTTP 경로·멱등성 키 위치**: 지금은 `POST {base_url}/fish|/sell|/upgrade`와 `Idempotency-Key` 헤더를 씁니다(임시). `config/backend.cfg`의 `[paths]`와 `idempotency_header`만 바꾸면 됩니다.
   - Lambda 테스트 이벤트 모양(`{"body": "<JSON 문자열>", "idempotencyKey": "..."}`)으로 보내야 하면 `wrap_lambda_event=true`로 둡니다.
2. **실시간 채널**: `config/backend.cfg`의 `[presence] url`·`room`. 메시지 형식은 위 제안안입니다. 바뀌면 `lobby.gd`의 `receive()`와 각 `send()` 호출만 고치면 됩니다.
3. **인증**: Cognito 등은 미정입니다. 지금은 HTTP `auth_header`/`auth_token` 자리만 있습니다(`backend.local.cfg`에 넣고 Git에는 올리지 않습니다). WebSocket 인증도 같은 토큰을 접속 URL이나 첫 메시지로 넘기게 될 것입니다.
4. **조회 API**: 최초 사용자 초기화와 잔액·가방·시세·업그레이드 정책 조회는 백엔드에 아직 없습니다(api-contract Step 9.2 "추가 기능").
   - 온라인에서는 응답으로 캐시를 갱신합니다. 판매 후 잔액은 `+totalAmount`, 강화 후에는 `-cost`로 계산합니다.
   - 조회 API가 생기면 `Backend.fetch_profile()`만 구현하면 됩니다. 기대하는 응답 모양은 `{balance, inventory{id: 수량}, upgrades{rod: 단계}}`이고, 정수는 문자열입니다.
5. **입질 단계**: 서버가 어종을 성공 시점에야 알려 주므로, 미니게임 난이도는 낚싯대 단계와 무작위 "입질 세기"로 정합니다.
   - "입질(어종 결정, 미지급) → 획득 확정" 2단계 API가 생기면 BITE에서 어종을 받아 `FishData.difficulty`를 쓰면 됩니다(`fishing_scene.gd`의 `State.REELING`).
   - 낚시 시간·쿨다운도 합의 대상입니다.
6. **업그레이드 효과**: 단계·비용은 서버 정책입니다(목업 값은 `mock_backend.gd`의 `UPGRADE_POLICY`). 미니게임 효과는 클라이언트 임시 값입니다(`game_state.gd`).
7. **도감**: 백엔드에 없는 기능이라 지금은 클라이언트에만 저장합니다.
8. **내보내기(export)**: `config/*.cfg`와 `data/*.json`은 리소스가 아닙니다. 내보내기 프리셋의 "리소스가 아닌 파일 포함" 필터에 `*.cfg, *.json`을 추가해야 합니다.

## 사용한 에셋과 출처

| 에셋 | 출처 | 비고 |
|---|---|---|
| 낚시 캐릭터 애니메이션 (Farmer 1·2 Fishing, 16x16, 아래 방향) | **LimeZu — Modern Farm** (`Modern_Farm_v1.3.zip`) | 유료. 사용·수정 가능, **재배포·재판매 금지**, 크레딧 권장 |
| 물고기·장화·나뭇가지 아이콘, 낚싯대 아이콘 | **LimeZu — Modern Farm** | 같은 라이선스 |
| 황금 잉어 (낚시 테마 시트의 황금 물고기 접시) | **LimeZu — Modern Interiors** `9_Fishing_16x16.png` (`moderninteriors-win.zip`) | 유료. **크레딧 필수**, 재배포 금지 |
| BGM 「フィッシング・パラダイス」 | **Xion** (이전 팬게임 프로젝트에서 사용하던 파일) | 배포 전에 사용 조건을 확인하세요. Git 제외 |
| 효과음 (confirm·cancel·cursor·open·close·mail_get·quest) | 이전 팬게임 프로젝트의 `tools/generate_sfx.gd`로 합성한 자작음 | Git 포함 |
| 물마루 (Mulmaru) 폰트 | Copyright (c) 2025 Mushsooni — https://github.com/mushsooni/mulmaru | SIL OFL 1.1. 배포하려면 OFL 전문을 `font/OFL.txt`로 함께 넣어야 합니다. 지금은 Git 제외 |
| 배경(하늘·물·선착장), 미니게임 막대 | 코드로 그림 | |

LimeZu 원본: https://limezu.itch.io — 게임 크레딧에 표기하세요.
`assets/thirdparty/`, `assets/audio/bgm/`, `font/`는 `.gitignore`에 들어 있습니다.

## 다음에 할 만한 것

- 실시간 서버 만들기: API Gateway WebSocket + Lambda + DynamoDB 연결 테이블, 또는 별도 서버. 위 메시지 제안안을 팀과 확정
- LimeZu Farmer Generator로 외형을 여러 개 만들어 `PlayerAvatar.SHEETS`에 추가하기. 지금은 시트 2종 × 색조 4종입니다
- 물고기마다 다른 아이콘 그리기. 지금은 4가지 물고기 그림을 색조로 구분합니다
- 채팅·이모트 (Lobby 메시지 `{"type":"chat"}` 추가)
- 배경을 TileMapLayer로 바꾸기 (LimeZu 해변·선착장 타일)
