# 낚시 온라인 (가제) — Godot 클라이언트

여러 플레이어가 한 항구 맵을 돌아다니며 함께 낚시하는 **온라인 낚시 게임**의 Godot 4 클라이언트 기본 틀입니다.
바닷가·선착장·등대 언덕에서 낚시하고, 마을로 돌아와 어시장에 팔고, 도감 관리인에게 새 물고기를 등록하고, 낚시점에서 낚싯대를 강화합니다.
낚시 판정·보상은 팀 백엔드 [yohan-Park0713/fishing-game-backend](https://github.com/yohan-Park0713/fishing-game-backend)
(Python·Lambda·DynamoDB)의 데이터 구조와 응답 형식에 맞췄습니다.
온라인에서는 서버·인프라 저장소 [xilver2918/fishing-game-server](https://github.com/xilver2918/fishing-game-server)의
Cognito 로그인, HTTP API(`/fish` `/sell` `/upgrade`), 실시간 WebSocket(방·위치·상태·획득 알림·시세)에 붙습니다.
서버가 없어도 **오프라인 목업 모드**로 모든 기능(회원가입·로그인·캐릭터·낚시·판매·강화·시세·랭킹·희귀어 알림)을 시험할 수 있습니다.
이때 가짜 플레이어(봇)가 맵을 걸어 다니며 함께 낚시하고 마을에 들릅니다. 온라인에서는 봇을 만들지 않습니다.

온라인 접속 설정·웹 배포·백엔드/서버에 요청할 것은 **[docs/online-setup.md](docs/online-setup.md)** 에 정리했습니다.

- 엔진: Godot **4.7** (4.7.2-stable에서 확인)
- 화면: 640×360 픽셀 아트, 창 1280×720(2배). 창·브라우저 비율이 달라도 늘려 보여 준다(`stretch/aspect=expand`, HUD는 가장자리 고정)
- 맵: 「물빛 항구」 100×64칸(16px 타일, 1600×1024px). 카메라가 내 캐릭터를 따라가고, 한 화면에 40×22칸이 보입니다

```text
 ┌──────────────────────────── 항구 마을 ────────────────────┐ ┌ 등대 언덕 ┐
 │ [도감관]      [어시장] [낚시점]   [집]   [집]             │ │  등대   │
 │  윤 박사        해순     덕배                              │ │ 등대지기│
 │ ════════════ 큰길 ═══════════════════════════════════════ │ └─────────┘
 │               광장(시작 위치)                              │
 ├──────────────────────────── 모래 해변 ─────────────────────┤
 │   야자수  파라솔        ║ 선착장 ║          ║작은 선착장║  │
 ~~~~~~~~~~~~~~~~~~~~~~~~ 바다 ~~~~ ╚══T══╝ ~~~~~~~~~~~~~~~~~~~
```

## 실행

**처음 한 번:** 그래픽·BGM·폰트는 재배포가 금지됐거나 라이선스 파일을 함께 넣어야 해서 Git에 올리지 않습니다.
아래 스크립트로 원본에서 사본을 만듭니다(원본은 읽기만 합니다).

```bash
bash tools/copy_assets.sh
# 원본 위치가 다르면: HANSEUL_DIR="D:/hanseul" LIMEZU_DIR="D:/2d assets" bash tools/copy_assets.sh
```

그다음 Godot 4.7에서 `project.godot`을 열고 F5를 누릅니다. 명령줄에서 실행하려면:

```bash
"D:/Godot/Godot_v4.7.2-stable_win64.exe" --path .                # config 기본값: 오프라인
"D:/Godot/Godot_v4.7.2-stable_win64.exe" --path . -- --online    # config/deploy.cfg 값으로 온라인
```

에셋 없이도 실행은 됩니다. 이때 캐릭터와 물고기는 도형으로 대신 그려지고, 소리가 나지 않으며, 기본 폰트가 쓰입니다.

### 처음 실행하면

1. **로그인 화면** — 저장된 로그인이 있으면 자동 로그인합니다(“로그인 유지”). 없으면 이메일·비밀번호로 로그인하거나 회원가입합니다.
2. **회원가입** — 이메일, 닉네임, 비밀번호(8자 이상, 소문자·숫자 포함)를 넣으면 이메일로 6자리 인증번호가 갑니다.
   인증번호를 넣으면 바로 로그인합니다. “다시 받기”는 30초에 한 번. 오프라인에서는 인증번호를 화면에 보여 줍니다.
3. **캐릭터 만들기** — 처음 들어온 계정은 외형 8종 중 하나(◀ ▶ 또는 아래 작은 그림, 대기 애니메이션 미리보기)와 닉네임을 고릅니다.
4. 항구에 입장합니다. 다음부터는 바로 입장합니다. 설정(Esc)에서 **캐릭터·닉네임 변경**, **로그아웃**(두 번 눌러 확인)을 할 수 있습니다.

닉네임: 앞뒤 공백 제외 2~16자, 한글·영문·숫자와 `_ - .` 공백(한 칸씩). 숫자만, 같은 글자 반복은 안 됩니다.
서버는 16자로 자르므로 클라이언트가 미리 막아 내가 보는 이름과 남이 보는 이름이 같습니다.

| 키 | 동작 |
|---|---|
| 방향키 / WASD | 걷기 (Shift: 달리기) |
| Space · E · Enter (NPC 옆) | 말 걸기 (대화 넘기기, 선택지는 ↑↓ + Space, Esc 취소) |
| Space / 마우스 왼쪽 (물가에서 꾹 눌렀다 떼기) | 던지기. 물가나 선착장 끝에서 바다 쪽을 보고 있어야 합니다. 힘을 많이 모을수록 입질이 빨리 옵니다 |
| Space (`!` 말풍선이 떴을 때) | 챔질 |
| 미니게임 ① 릴 감기: Space 누르고 있기 | 초록 잡기 구간이 올라갑니다. 물고기를 구간 안에 두면 진행도가 찹니다 |
| 미니게임 ② 방향키: ← ↑ → ↓ / WASD | 화면에 뜬 화살표를 순서대로 누릅니다. 틀리면 시간이 깎입니다 |
| Tab / I · B | 가방 · 도감 |
| P | 시세표 (기준가·현재가·직전 대비 ▲▼·기준 대비 %, 마지막 갱신 시각) |
| R | 랭킹 (물고기·희귀어·판매 수익·낚싯대·도감, 이 방 / 전체. 창 안에서 ←→ 쪽, Tab 종류) |
| M | 미니맵 켜고 끄기 |
| Esc | 설정 (계정·캐릭터 변경·로그아웃·전체화면·소리). 열린 창에서는 그 창을 닫습니다 |
| F11 | 전체화면 (웹에서도 키·클릭 직후에 전환) |

오른쪽 위 아이콘 버튼은 같은 기능입니다(이름과 단축키는 마우스를 올리면 보입니다). 왼쪽 위 `●` 는 실시간 연결 상태입니다
(초록 접속됨 · 노랑 접속/재접속 중 · 빨강 끊김/로그인 만료 · 청록 오프라인 목업). 잔액 뒤 `*` 는 서버 조회 API가 없어 이 기기에서 계산한 값이라는 표시입니다.

전체 음량, 배경음, 효과음을 각각 0~100%로 조절할 수 있습니다. 소리는 즉시 바뀌며 전체 음소거를 풀면 이전 음량으로 돌아옵니다. 기본값은 전체 100%, 배경음 32%, 효과음 100%입니다. 설정은 기기별로 `user://audio.cfg`에 자동 저장됩니다. `--no-save`로 실행하면 저장된 설정을 읽거나 덮어쓰지 않습니다.

입질마다 두 미니게임 중 하나가 무작위로 나옵니다.

| NPC (마을) | 하는 일 |
|---|---|
| 어시장 상인 해순 | 가방의 물고기 팔기 (`Backend.sell`), 오늘의 시세 보기. 판매 창은 현재 시세와 수량별 예상 금액을 보여 주고, 실제 금액은 서버 응답을 따릅니다(다르면 안내) |
| 도감 관리인 윤 박사 (도감관 앞) | 잡아 온 새 물고기를 도감에 등록. 잡기만 하면 "등록 대기"이고, 여기서 등록해야 도감에 올라갑니다 |
| 낚시점 사장 덕배 | 낚싯대 강화 (`Backend.upgrade`) |
| 등대지기 할아버지 (등대 언덕) | 미니게임 요령 안내 |

가방·도감은 어디서나 열어 볼 수 있지만, 팔기와 강화는 해당 NPC에게 말을 걸어 연 창에서만 됩니다.

## 테스트

```bash
# 헤드리스 흐름 테스트 (실패 개수가 종료 코드)
"D:/Godot/Godot_v4.7.2-stable_win64.exe" --headless --path . res://tests/smoke_test.tscn -- --no-save
# 기능 테스트: 인증·계정·온라인 HTTP·실시간(로컬 WebSocket 서버)·시세·랭킹·알림
"D:/Godot/Godot_v4.7.2-stable_win64.exe" --headless --path . res://tests/feature_test.tscn -- --no-save
# 주요 화면 PNG 저장 (창이 뜬다)
"D:/Godot/Godot_v4.7.2-stable_win64.exe" --path . res://tests/screenshot.tscn -- --no-save --out=shots
```

`smoke_test`가 검사하는 항목:

- 물고기 데이터 (ID 규칙, 확률 합, 가중치 추첨), 10진 문자열 정수 파싱, 응답 봉투 검증
- 목업 백엔드의 입력 검증·오류 코드·멱등성, 커밋 결과 불명 → 같은 키로 재시도 → 보상이 한 번만 지급되는지
- 맵: 시작 위치, 충돌(바다·NPC·건물), 선착장, 낚시 가능 판정, 낚시 자리, NPC 4명, 길찾기
- 방향키 미니게임
- 맵 장면: 첫 입장 캐릭터 만들기(빈 이름·17자 거부, Esc로 닫히지 않음), 고른 이름·외형으로 입장, 접속(나 + 봇 4명)
- 소리 설정, 자동 낚시 두 번 → 가방 +2, 걷기, 도감 등록, 판매, 대화
- 시세 수신·판매 기대값, P/R 단축키와 창이 열렸을 때 단축키 차단, 랭킹, 희귀어 배너(중복 1번), 캐릭터 변경 → 다시 join, 로그아웃 확인, 퇴장

`feature_test`가 검사하는 항목:

- 닉네임 규칙
- Cognito 흐름(MockCognito): 가입 검증, 인증번호 틀림·다시 받기·확인, 인증 전 로그인 거부, 중복 클릭 차단,
  로그인, 세션 파일에 비밀번호·액세스 토큰이 없는지, 만료 직전 갱신, 동시 갱신 1회, 자동 로그인, 닉네임 저장,
  로그아웃(갱신 토큰 폐기·세션 삭제), 갱신 거부 → 로그인 만료, 인증 서버 장애 때 세션 유지
- 계정별 저장: 폴더 이름에 이메일 없음, 로그아웃하면 메모리 비움, 다른 계정 분리, 다시 로그인하면 복원
- 온라인 HTTP(가짜 전송): `Authorization: Bearer`, `Idempotency-Key`, 본문 형식, 503 재시도 같은 키, 401 → 토큰 갱신 → 같은 키,
  큰 정수 문자열, 잔액 부족은 재시도 안 함, 중복 요청 차단, 시간 초과 → 보류 → 같은 키로 회수(보상 1번),
  보류가 남아 있으면 새 요청 안 함, 온라인 실패 때 오프라인 보상 없음, 주소 미설정
- 시세·랭킹 공급자(테스트 데이터 표시, 서버 API 준비 중, 동순위)·희귀어 배너 대기열·WebSocket 주소 토큰 가림
- 실시간: 로컬 WebSocket 서버에 실제로 접속해 join·welcome·move·state·moved·catch 중복·market·joined·left·ping,
  서버가 끊으면 재접속 → join 다시 → welcome 으로 재동기화(예전 내 ID 잔상 숨김), 프로필 변경 → join, `not_joined` → join, 로그인 만료·주소 미설정이면 재접속 안 함

`--no-save`를 붙이면 `user://`의 저장 파일을 건드리지 않습니다(기능 테스트는 세션 파일을 잠깐 쓰고 원래대로 돌려 놓습니다).

## 구조 한눈에

```text
 LoginScreen ──▶ Auth (Cognito HTTPS: SignUp·ConfirmSignUp·InitiateAuth·GetUser·RevokeToken) ── 오프라인: MockCognito
      │ signed_in
      ▼
 Account.begin(sub)  ─ user://accounts/<sub 해시>/ profile.cfg · save.json · pending_ops.json · mock_server.json
      │
      ▼
 world_scene ──────────────┬──────────────────────────────────────┐
   │                       │ HTTP (요청-응답)                      │ WebSocket (실시간, harbor-1)
   ▼                       ▼                                      ▼
 GameState ◀── Backend: POST /fish /sell /upgrade           Lobby: join·move·state·ping ▶
 (잔액·가방 캐시,   Authorization: Bearer · Idempotency-Key     ◀ welcome·joined·left·moved·state·catch·rare_catch·market·error
  도감·누적 기록)   재시도 같은 키 · 401 갱신 · 결과 불명 보류      ├─▶ Market (시세)   ├─▶ Ranking (이 방 집계)
                  오프라인: MockBackend                         오프라인: MockPresence(봇·시세·희귀어)
```

- **Backend**: 돈과 아이템이 걸린 판정(낚시 보상, 판매, 강화). 서버가 결정하고, 클라이언트는 응답만 반영합니다.
  온라인 연결이 실패해도 오프라인 목업으로 대신 보상하지 않습니다.
- **Lobby**: 같은 방 사람들의 위치·상태·획득 소식. 보여 주기용이라 결과를 바꾸지 않습니다.
  획득 알림(`catch`·`rare_catch`)은 서버가 낚시 보상을 커밋한 뒤 보냅니다(클라이언트는 보내지 않음).

## 게임 흐름 (내 캐릭터)

```text
CONNECTING ─(welcome)→ FREE(걷기) ─(물가에서 누르기)→ CHARGING ─(떼기)→ CASTING → WAITING ─→ BITE(!) ─(누르기)→ REELING
                        │  ↑                                         너무 일찍 누름 ┘   시간 초과 ┘    릴 감기 / 방향키
                        │  └──── RESULT ←── RESOLVING: await Backend.fish() ←──────────────────── 미니게임 성공 (실패 → MESSAGE)
                        └─(NPC 옆에서 누르기)→ BUSY: 대화 → 판매 / 도감 등록 / 강화 창
```

각 단계에 맞춰 상태 이름(`idle`·`charging`·`casting`·`waiting`·`bite`·`reeling`·`caught`)을 `Lobby.set_local_state()`로,
위치·방향은 `Lobby.send_move()`로(움직이는 동안 초당 최대 10번) 보냅니다.
다른 클라이언트는 받은 위치까지 부드럽게 따라가고, 방향과 상태로 걷기·낚시 애니메이션(4방향)을 맞춥니다.

**어떤 물고기인지는 서버가 정합니다.** 미니게임에 성공한 뒤에만 `fish` 요청을 보내고, 응답의 `fishId`로 처음 알게 됩니다.
실패한 시도에는 보상 요청을 보내지 않습니다. 백엔드의 낚시 요청은 보상을 바로 커밋하기 때문입니다.

## 파일 구조

```text
project.godot          시작 장면 scenes/app.tscn
                       자동 로드: FishDB, Account, Backend, Auth, GameState, Market, Lobby, Ranking, Sfx
config/backend.cfg     기본 설정(오프라인). 섹션 [backend] [paths] [auth] [account] [presence] [mock]
config/deploy.example.cfg  배포 출력값 예시 → config/deploy.cfg 로 복사 (Git 제외, 웹 빌드에 포함)
config/backend.local.cfg   개인 개발용 덮어쓰기 (Git 제외, 웹 빌드에서도 제외)
data/fish.json         물고기 10종 · 등급 6단계 · 아이콘 정의
data/world.json        타일 시트 · 바닥 타일 · 소품 정의와 지나갈 수 없는 칸
data/maps/harbor.json  맵 (tools/gen_map.py 가 만든다)
scenes/app.tscn        시작 장면: 로그인 → 항구 → 로그아웃 시 로그인으로
scenes/main.tscn       항구 장면 (따로 실행하면 오프라인 개발 계정으로 들어온다)
scripts/
  app/app.gd           로그인·계정·항구 장면 전환, F11 전체화면
  autoload/
    fish_db.gd         fish.json → FishData
    account.gd         로그인한 계정: 계정별 저장 폴더, 프로필(닉네임·외형), 이전 버전 저장 옮기기
    auth.gd            Cognito 인증: 가입·인증번호·로그인·자동 로그인·토큰 갱신(한 번만)·로그아웃·닉네임 저장. 오류 한국어 문구
    backend.gd         HTTP API: fish/sell/upgrade. 멱등성 키, 같은 키 재시도, 401 갱신, 결과 불명 요청 보류·회수, 중복 실행 방지
    game_state.gd      잔액·가방·낚싯대(서버 응답 캐시) + 도감 + 누적 기록(획득·희귀어·판매 수익·최고 낚싯대·희귀어 기록)
    market.gd          시세: market 메시지 → 현재가·직전가·갱신 시각
    lobby.gd           실시간 방: 플레이어 목록 재동기화, 잔상·중복 알림 제거, 연결 상태
    ranking.gd         랭킹: 이 방 실시간 집계 + 전체 랭킹 공급자(서버/테스트 데이터)
    sfx.gd             효과음·BGM, 음량 저장
  data/
    fish_data.gd       물고기 Resource
    nickname.gd        닉네임 규칙
    profile_store.gd / local_profile_store.gd   프로필 저장소 인터페이스 / 계정별 로컬 파일 (서버 저장으로 바꿀 자리)
  net/
    app_config.gd      설정 파일 세 개를 겹쳐 읽기
    http_sender.gd     HTTPRequest 한 번 보내기 (시간 초과·네트워크 오류 구분)
    cognito_client.gd  Cognito HTTPS API 호출, 오류 해석, JWT 내용 읽기
    mock_cognito.gd    오프라인 Cognito (비밀번호는 솔트+해시만, 인증번호는 화면에)
    backend_result.gd  응답 봉투 파싱, 10진 문자열 정수, 재시도·불확실 판단, 오류 문구
    mock_backend.gd    오프라인 HTTP 목업 (서버와 같은 검증·오류 코드·멱등성·시세 변동)
    mock_presence.gd   오프라인 실시간 목업 (봇, 시세, 희귀어 알림)
    websocket_presence.gd  온라인 실시간 (?token=, 5분 ping, 재접속 백오프, 토큰 갱신)
    ranking_provider.gd / server_ranking_provider.gd / mock_ranking_provider.gd   랭킹 공급자
  world/
    world_scene.gd     항구 장면: 걷기·충돌, 낚시 상태 기계, NPC, HUD(연결 상태·아이콘 메뉴·피드·미니맵), 이름표 겹침 줄이기
    world_map.gd       맵·충돌·낚시 판정·길찾기
    player_avatar.gd   플레이어 (외형 8종 = 시트 2 × 색조 4, 위치 보간, 이름표)
    npc.gd             마을 NPC
  fishing/             reel_minigame.gd · arrow_minigame.gd
  ui/
    login_screen.gd    로그인·회원가입·인증번호·자동 로그인 화면
    character_panel.gd 캐릭터 만들기·변경
    avatar_preview.gd  외형 미리보기(전신·얼굴)
    pixel_window.gd    공용 도트 창(제목·닫기·열고 닫는 애니메이션·Esc)
    market_panel.gd    시세표
    ranking_panel.gd   랭킹 (메달·내 줄 강조·내 기록·쪽 넘김·불러오는 중/비었음/오류/준비 중)
    rare_banner.gd     희귀어 전체 알림 배너 (차례 대기·중복 제거·반짝임·전용 효과음)
    collection_panel.gd  가방(시세 판매·수량 선택·예상 금액) / 도감 / 낚시점
    settings_panel.gd  계정·캐릭터 변경·로그아웃·전체화면·소리
    dialogue_box.gd · fish_icon_view.gd · ui_theme.gd(공용 테마·조사 처리) · pixel_icons.gd(도트 아이콘)
tests/                 smoke_test, feature_test, screenshot
tools/copy_assets.sh   에셋 사본 만들기
tools/gen_map.py       맵 JSON 만들기
docs/online-setup.md   온라인 설정 · 웹 빌드·배포 · 백엔드/서버 요청 사항
```

## 백엔드(HTTP)와 맞춘 것

백엔드 저장소의 `docs/client-integration.md`와 서버 저장소의 `docs/client-guide.md`를 기준으로 했습니다.

| 백엔드 | 클라이언트 |
|---|---|
| `BalanceSettings`: 물고기 ID → 가중치. `FishingEngine.draw()`가 가중치에 비례해 추첨 | `fish.json`의 `id`·`weight`. 목업 추첨도 같은 규칙(가중치 0 제외)을 따릅니다 |
| ID 규칙: 비어 있지 않고 공백·출력 불가 문자 없음 | `FishData.is_valid_id()` |
| 인증: HTTP API JWT authorizer, `Authorization` 에 Cognito AccessToken | `Authorization: Bearer <AccessToken>` (`auth_scheme`), 만료 120초 전 갱신 |
| 401 (`authentication_required` 봉투 또는 API Gateway `{"message":"Unauthorized"}`) | 토큰 갱신 후 **같은 키**로 한 번 더. 갱신도 거부되면 로그인 화면 |
| 시세 정책의 기준가, 판매 단가는 서버가 결정 | 판매 창은 WebSocket `market` 시세로 예상 금액을 보여 주고, 실제 금액은 응답의 `unitPrice`·`totalAmount` |
| 낚시 본문 `{}` → `{fishId, quantity}` | `Backend.fish()` |
| 판매 `{fishId, quantity(JSON 정수)}` → `{fishId, quantity, unitPrice, totalAmount}` | `Backend.sell(id, n)` |
| 업그레이드 `{targetId}` → `{targetId, previousState, nextState, cost}` | `Backend.upgrade("rod")` |
| 응답 봉투 `{request_id, ok, data, error_code, retry?}` | `BackendResult.from_envelope()` |
| 정수는 10진 문자열. Godot int·JSON 숫자 정밀도에 주의하라는 안내 | `parse_decimal_int()`: 문자열에서 바로 int64로 바꾸고, 범위를 넘으면 거부합니다(float 경유 없음) |
| 멱등성 키: ASCII 영숫자 `.` `_` `-`, 1~128자. 같은 키·다른 입력은 `data_conflict` | 행동마다 `op-<24 hex>` 새 키. 목업도 같은 규칙으로 처리합니다 |
| `commit_outcome_unknown`·`committed_response_unavailable`·`temporarily_unavailable`(503)은 **같은 키**로 재시도 | 네트워크 오류·시간 초과도 같은 키로 최대 2회 재시도합니다(지수 백오프 + 지터) |
| 재시도 뒤에도 결과를 모름 | 요청(작업·본문·키)을 계정별 `pending_ops.json`에 남기고, 다음 요청 전·8초마다·다음 로그인 때 **같은 키·같은 본문**으로 회수해 한 번만 반영합니다. 회수 전에는 새 요청을 보내지 않습니다 |
| 본문에 userId·확률·가격·비용을 넣지 않음, 여분 필드 거부 | 보내지 않습니다. 목업도 거부합니다 |
| 오류 코드 `authentication_required`·`invalid_input`·`resource_not_found`·`insufficient_balance`·`insufficient_inventory`·`data_conflict`·`internal_error` | `BackendResult.ERROR_TEXT`에 한국어 문구가 있습니다 |

## 실시간(Lobby) 메시지

서버 저장소 `src/realtime/` 의 프로토콜을 그대로 씁니다. 모든 메시지는 JSON 텍스트 프레임입니다.
접속 주소는 `WebSocketUrl?token=<AccessToken>` 이고, 토큰이 틀리면 접속 단계에서 거부됩니다(이때 토큰을 갱신해 다시 시도).

| 방향 | 메시지 | 클라이언트 처리 |
|---|---|---|
| 클라 → 서버 | `{"type":"join","room":"harbor-1","name":"…","look":3}` | 접속·재접속 때마다, 캐릭터를 바꿨을 때, `not_joined` 오류 때 |
| 클라 → 서버 | `{"type":"move","x":600.0,"y":402.0,"dir":3,"moving":true}` | 움직이는 동안 초당 최대 10번. 끊긴 동안은 쌓지 않음 |
| 클라 → 서버 | `{"type":"state","state":"waiting"}` | 낚시 단계 (idle·charging·casting·waiting·bite·reeling·caught) |
| 클라 → 서버 | `{"type":"ping"}` | 5분마다 (서버는 10분 조용하면 끊음) |
| 서버 → 클라 | `welcome {you, players}` | 목록 전체 재동기화: 목록에 없는 사람과 예전 내 ID(잔상)를 지움 |
| 서버 → 클라 | `joined` / `left` / `moved` / `state` | 입장·퇴장·위치(0.12초 늦춰 보간, 멀면 순간 이동)·상태 |
| 서버 → 클라 | `catch {id, fishId}` | 같은 방 획득 알림. 재시도로 두 번 오면 3초 안 중복 무시 |
| 서버 → 클라 | `rare_catch {name, fishId}` | 전체 희귀어 알림 배너 (starlight_koi·golden_carp). 6초 안 중복 무시 |
| 서버 → 클라 | `market {prices}` | 시세 (1분마다). 받기 전에는 기준가를 "기준가"로 표시 |
| 서버 → 클라 | `error {code}` | 안내 문구. `not_joined` 면 join 다시 |

끊기면 1·2·4·8·15·30초(+지터) 간격으로 다시 접속하고, 접속 전마다 토큰을 확인·갱신합니다.
로그인이 만료됐거나 주소가 설정되지 않았으면 다시 시도하지 않고 상태만 보여 줍니다. 토큰이 든 주소는 화면·로그에 쓰지 않습니다.

## 서버 지원을 기다리는 기능 (지금 클라이언트가 하는 일)

| 기능 | 지금 | 서버에 생기면 |
|---|---|---|
| 잔액·가방·낚싯대 조회 (GET /me 등) | 조회 API가 없어 **호출하지 않습니다.** 새 계정은 초기 잔액 50을 가정(`*` 표시)하고 응답으로 계정별 캐시를 갱신 | `Backend.fetch_profile()` 만 구현 → `GameState.apply_profile()` |
| 외형(look) 저장 | 계정별 `profile.cfg` (`LocalProfileStore`). 닉네임은 Cognito `preferred_username` 에도 저장 | `ProfileStore` 를 서버 구현으로 교체 |
| 도감·누적 기록·희귀어 기록 | 계정별 `save.json` | 서버 기록 API |
| 전체 랭킹 | 온라인: "서버 전체 랭킹 API 준비 중". 이 방 랭킹(물고기·희귀어)은 실시간 `catch` 로 집계. 오프라인: 테스트 데이터(“실제 순위 아님” 표시) | `ServerRankingProvider.fetch()` 에 연결 (제안 형식은 그 파일 주석과 docs/online-setup.md) |
| 낚싯대 강화 비용 | 서버 정책(0→1 50, 150, 400, 1000, 2500)을 "예상"으로 표시 | 정책 조회 API |

## 사용한 에셋과 출처

| 에셋 | 출처 | 비고 |
|---|---|---|
| 플레이어 걷기·낚시 애니메이션 (Farmer 1·2, 16x16, 4방향) | **LimeZu — Modern Farm** (`Modern_Farm_v1.3.zip`) | 유료. 사용·수정 가능, **재배포·재판매 금지**, 크레딧 권장 |
| 맵 타일(풀·흙길·모래·바다), 선착장 판자, 건물(어시장·낚시점·집·도감관), 등대, 나무·야자수·파라솔·보트·바위·상자 | **LimeZu — Modern Exteriors** (`modernexteriors-win.zip`, 16x16 Theme Sorter) | 유료. 재배포 금지, 크레딧 권장 |
| 마을 NPC 4명 | **LimeZu — Modern Interiors** 기본 제공 캐릭터 (Premade Character 03·08·12·14) | 크레딧 필수. 이전 팬게임의 캐릭터·초상화·이름은 쓰지 않았습니다 |
| 물고기·장화·나뭇가지 아이콘, 낚싯대 아이콘 | **LimeZu — Modern Farm** | 같은 라이선스 |
| 황금 잉어 (낚시 테마 시트의 황금 물고기 접시) | **LimeZu — Modern Interiors** `9_Fishing_16x16.png` (`moderninteriors-win.zip`) | 유료. **크레딧 필수**, 재배포 금지 |
| BGM 「フィッシング・パラダイス」 | **Xion** (이전 팬게임 프로젝트에서 사용하던 파일) | 배포 전에 사용 조건을 확인하세요. Git 제외 |
| 효과음 (confirm·cancel·cursor·open·close·mail_get·quest) | 이전 팬게임 프로젝트의 `tools/generate_sfx.gd`로 합성한 자작음 | Git 포함 |
| 물마루 (Mulmaru) 폰트 | Copyright (c) 2025 Mushsooni — https://github.com/mushsooni/mulmaru | SIL OFL 1.1. 배포하려면 OFL 전문을 `font/OFL.txt`로 함께 넣어야 합니다. 지금은 Git 제외 |
| 물결 반짝임, 선착장 그림자·기둥, 등대 불빛, 미니게임 화면 | 코드로 그림 | |

LimeZu 원본: https://limezu.itch.io — 게임 크레딧에 표기하세요.
`assets/thirdparty/`, `assets/audio/bgm/`, `font/`는 `.gitignore`에 들어 있습니다.

## 다음에 할 만한 것

- 서버 조회·랭킹·프로필 API가 생기면 연결 (위 "서버 지원을 기다리는 기능")
- 입질 2단계 API("입질: 어종 결정, 미지급 → 획득 확정")가 생기면 BITE에서 어종을 받아 `FishData.difficulty`로 미니게임 난이도를 정하기
  (지금은 낚싯대 단계와 무작위 "입질 세기", `world_scene.gd`의 `State.REELING`)
- LimeZu Farmer Generator로 외형을 여러 개 만들어 `PlayerAvatar.LOOKS`에 추가하기. 지금은 시트 2종 × 색조 4종입니다
- 건물 안(실내) 맵, 맵 사이 이동. 지금은 한 장짜리 맵입니다
- 물고기마다 다른 아이콘 그리기. 지금은 4가지 물고기 그림을 색조로 구분합니다
- 채팅·이모트 (Lobby 메시지 `{"type":"chat"}` 추가)
- 낚시 장소별 물고기 차이 (서버 추첨에 장소 ID 전달. 구역 이름은 `WorldMap.zone_at()`)
