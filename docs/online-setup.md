# 온라인 접속 · 웹 빌드 · 팀 요청 사항

이 문서는 Godot 클라이언트(A)를 실제 서버에 붙일 때 필요한 것만 모았다.
서버·인프라 저장소(C) `fishing-game-server` 와 백엔드 저장소(B) `fishing-game-backend` 는 참고만 했고 고치지 않았다.

## 1. 온라인 설정값

`config/deploy.example.cfg` 를 `config/deploy.cfg` 로 복사해 채운다. 이 파일은 Git 에서 빠지고(`.gitignore`) 웹 빌드에는 들어간다.

```bash
cp config/deploy.example.cfg config/deploy.cfg
```

| 설정 (`config/deploy.cfg`) | 값을 얻는 곳 (C 의 `sam deploy` Outputs) | 예 |
|---|---|---|
| `[backend] mode` | — | `"online"` |
| `[backend] base_url` | `RestApiUrl` | `https://abcd1234.execute-api.us-east-1.amazonaws.com/dev` |
| `[auth] region` | 스택 리전 | `"us-east-1"` |
| `[auth] client_id` | `UserPoolClientId` | `"1h2g3f…"` (client secret 없는 공개 클라이언트) |
| `[presence] url` | `WebSocketUrl` | `wss://wxyz5678.execute-api.us-east-1.amazonaws.com/dev` |

```bash
aws cloudformation describe-stacks --stack-name <스택 이름> --query "Stacks[0].Outputs" --output table
```

- 위 값은 모두 브라우저에 그대로 공개되는 값이라 비밀이 아니다. 그래도 환경마다 다르므로 저장소에는 올리지 않는다.
- **토큰·비밀번호·AWS 키는 어떤 설정 파일에도 넣지 않는다.** 로그인하면 `user://session.cfg` 에 갱신 토큰(refresh token)과
  이메일·sub·닉네임만 저장한다. 액세스 토큰은 메모리에만 있고, 비밀번호는 저장·출력하지 않는다. "로그인 유지"를 끄면 세션 파일도 남기지 않는다.
- 개인 개발용 덮어쓰기는 `config/backend.local.cfg` (Git 제외, **웹 빌드에서도 제외**).
- 나머지 기본값(`config/backend.cfg`): HTTP 시간 초과 8초, 재시도 2회, `auth_scheme="Bearer"`, 방 `harbor-1`, ping 300초, 신규 잔액 추정 50.

명령줄에서 `-- --online` / `-- --offline` 으로 설정 파일의 `mode` 를 덮어쓸 수 있다.

### 온라인에서 클라이언트가 하는 일

1. Cognito(HTTPS, `X-Amz-Target: AWSCognitoIdentityProviderService.*`)
   - `SignUp`(email, preferred_username), `ConfirmSignUp`, `ResendConfirmationCode`
   - `InitiateAuth` `USER_PASSWORD_AUTH` / `REFRESH_TOKEN_AUTH`, `GetUser`, `UpdateUserAttributes`(닉네임), `RevokeToken`(로그아웃)
2. HTTP API `POST /fish` `/sell` `/upgrade`
   - 헤더 `Authorization: Bearer <AccessToken>`, `Idempotency-Key: <op>-<24 hex>`
   - 재시도·401 갱신 뒤에도 **같은 키·같은 본문**
3. WebSocket `WebSocketUrl?token=<AccessToken>` → `join` → 5분마다 `ping`

## 2. 웹 빌드와 배포

```bash
# 1) 에셋 사본 (처음 한 번)
bash tools/copy_assets.sh
# 2) 온라인 값 (위 1절)
cp config/deploy.example.cfg config/deploy.cfg   # 채우기
# 3) 내보내기 (export 템플릿 4.7.2 필요)
"D:/Godot/Godot_v4.7.2-stable_win64.exe" --headless --path . --export-release "Web" build/web/index.html
# 4) 로컬 확인 (오프라인 설정이면 서버 없이 전부 동작)
py -m http.server 8765 --bind 127.0.0.1 --directory build/web    # → http://localhost:8765
# 5) 배포 (C 의 WebBucketName). index.html 을 열 때 HTTPS 주소(WebUrl)로 연다
aws s3 sync build/web s3://<WebBucketName>/ --delete
```

내보내기 프리셋(`export_presets.cfg`, "Web"):

- **Thread Support 끔** (`variant/thread_support=false`). S3 는 COOP/COEP 헤더를 보낼 수 없다(CloudFront 없음).
- 리소스가 아닌 파일 포함: `*.cfg, *.json` (설정·물고기·맵 데이터)
- 제외: `config/backend.local.cfg, config/*.local.cfg, config/deploy.example.cfg, export_presets.cfg, tests/*, tools/*`
  (빌드 뒤 `index.pck` 에 들어간 파일은 `config/backend.cfg`·`config/deploy.cfg`(있으면)·`data/*.json` 뿐임을 확인했다)

웹에서 확인한 것 (Chromium, 로컬 `http.server`):

- 타일·건물·캐릭터가 번짐 없이 그려진다 (기본 텍스처 필터 Nearest, 정수 배율 캐릭터 미리보기)
- 물마루 한글이 깨지지 않는다. 비밀번호 가림 문자는 글꼴에 있는 `*` 를 쓴다(기본 `•` 는 글꼴에 없어 네모로 보였음)
- 창 크기를 바꾸면 화면을 늘려 보여 주고(가로·세로 모두) HUD·미니맵·안내는 가장자리에 붙는다
- 회원가입 → 인증번호 → 자동 로그인 → 캐릭터 만들기 → 항구 입장, **새로고침하면** 자동 로그인으로 같은 캐릭터·데이터로 돌아온다
  (웹의 `user://` 는 브라우저 IndexedDB. 시작할 때 1~2초 읽는 시간이 있다)
- 소리: 브라우저는 사용자 입력 전 소리를 막는다. 로그인 화면에서 클릭·키 입력이 먼저 있으므로 항구 BGM 은 그 뒤에 시작된다
- 전체화면: 설정의 "전체화면" 버튼이나 F11 (사용자 입력 이벤트 안에서 요청)
- `http://` 의 S3 웹사이트 주소에서는 Godot 웹이 보안 컨텍스트 오류로 실행되지 않는다. 반드시 `https://…s3.<region>.amazonaws.com/<bucket>/index.html`(WebUrl) 로 연다.
  `ws://` 가 아닌 `wss://`, `http://` 가 아닌 `https://` API 주소를 쓴다(혼합 콘텐츠 차단)

온라인 웹 접속(실제 Cognito·API·WebSocket)은 이 작업에서 시험하지 않았다(배포 값 없음, AWS 배포 금지). 서버 쪽은 테스트의 가짜 HTTP 응답과
로컬 WebSocket 서버로 같은 형식을 검증했다.

## 3. 백엔드(B)에 요청할 API

GET /me 같은 조회 API 는 아직 없어서 **클라이언트는 호출하지 않는다.** 생기면 아래 자리만 채우면 된다.

| # | 요청 | 이유 | 클라이언트 연결 지점 |
|---|---|---|---|
| B1 | **내 상태 조회** `GET /me` → `{balance, inventory{fishId: "수량"}, upgrades{rod: "단계"}, nickname?, look?}` (정수는 10진 문자열, 같은 봉투) | 지금은 새 계정 잔액을 50으로 가정하고(`*` 표시) 응답으로만 캐시를 갱신한다. 다른 기기·브라우저에서 바뀐 값, 서버 직접 수정, 결과 불명 요청 이후 값을 맞출 수 없다 | `Backend.fetch_profile()` → `GameState.apply_profile()` (이미 구현, 모양만 맞추면 됨) |
| B2 | **프로필(외형) 저장** `PUT /me/profile {look}` (닉네임은 Cognito `preferred_username` 또는 같은 API) | 외형이 지금은 계정별 로컬 파일이라 다른 기기에서 첫 접속 때 다시 고르게 된다. 실시간 `join` 에는 매번 look 을 보내므로 다른 사람에게는 보인다 | `ProfileStore` 인터페이스(`scripts/data/profile_store.gd`)를 서버 구현으로 교체 |
| B3 | **랭킹** `GET /rankings/{kind}?page=&size=` (kind: `catches` `rare` `earnings` `rod` `dex`) → `{entries:[{rank,name,look,value,isMe}], total, me:{rank,value}}` | 전체 랭킹은 서버 집계가 필요하다. 지금 온라인은 "준비 중"을 표시 | `ServerRankingProvider.fetch()` / `parse_response()` (해석은 이미 구현·테스트) |
| B4 | **누적 기록** (총 획득 수, 희귀어 수, 판매 수익, 도감 등록) 서버 저장과 조회 | 지금은 계정별 로컬 `save.json`. 브라우저를 바꾸면 기록이 없다 | `GameState.records`, `GameState.register_pending()` |
| B5 | **정책 조회** `GET /policy` (강화 비용 표, 시세 정책, 신규 잔액) | 강화 비용을 "예상"으로만 보여 준다 | `Backend.estimated_upgrade_cost()` |
| B6 | (선택) 입질 2단계: "입질(어종 결정, 미지급)" → "획득 확정" | 미니게임 난이도를 물고기별로 하려면 성공 전에 어종을 알아야 한다 | `world_scene.gd` `State.REELING` |
| B7 | `catch` 중복 방송(재시도 시 두 번 갈 수 있다는 알려진 문제) | 클라이언트는 3초 안 같은 `(id, fishId)` 를 무시해 두었지만 연속으로 같은 물고기를 낚으면 하나가 빠질 수 있다. 메시지에 요청 ID(`requestId`)를 넣어 주면 정확히 걸러낼 수 있다 | `Lobby.receive()` `catch` |

모든 정수는 지금처럼 10진 문자열, 봉투는 `{request_id, ok, data, error_code, retry?}` 를 유지해 달라.

## 4. 서버·인프라(C)에 요청할 설정

| # | 요청 | 이유 |
|---|---|---|
| C1 | 배포 Outputs(`RestApiUrl`, `WebSocketUrl`, `UserPoolClientId`, `WebBucketName`, `WebUrl`) 공유 | `config/deploy.cfg` 작성 |
| C2 | HTTP API CORS `AllowedOrigin` 을 `*` 에서 실제 웹 출처(`https://<WebBucket>.s3.us-east-1.amazonaws.com`)로 좁히기. `AllowHeaders` 에 `authorization, content-type, idempotency-key` 유지 | 브라우저 요청 허용 범위 최소화 |
| C3 | Cognito 앱 클라이언트: `ALLOW_USER_PASSWORD_AUTH`·`ALLOW_REFRESH_TOKEN_AUTH` 유지, **토큰 폐기(Token revocation) 켜기**, client secret 없음 | 로그아웃 때 `RevokeToken` 으로 갱신 토큰을 무효화한다 |
| C4 | Cognito 인증 메일 발신 한도 확인 (기본 Cognito 메일은 하루 발송 수가 적다 → 필요하면 SES) | 회원가입·다시 받기 |
| C5 | WebSocket 은 `?token=` 쿼리로 토큰을 받으므로 **API Gateway 접근 로그·Lambda 로그에 쿼리스트링/토큰이 남지 않게** 설정 | 토큰 노출 방지 (클라이언트는 화면·로그에 토큰을 쓰지 않는다) |
| C6 | WebSocket 접속 거부 시 `$connect` 가 403 을 돌려주는 현재 동작 유지 | 클라이언트는 열리기 전에 닫히면 토큰을 갱신해 다시 시도한다 |
| C7 | 같은 방 재입장(`join` 다시) 허용 유지. 이름·외형을 바꾸면 클라이언트가 `join` 을 다시 보낸다 | 프로필 변경 즉시 반영 |
| C8 | `rare_catch` 에 `fishId` 와 이름 유지, 가능하면 `catch` 에 요청 ID 추가 (B7) | 알림 중복 제거 |
| C9 | (나중에) CloudFront 를 두면 COOP/COEP 헤더로 Thread Support 를 켤 수 있고, 커스텀 도메인·HTTPS 가 깔끔해진다 | 웹 성능 |

## 5. 서버 지원을 기다리는 기능

| 기능 | 지금 클라이언트 |
|---|---|
| 잔액·가방·낚싯대 서버 조회 | 응답으로만 갱신하는 계정별 캐시, 새 계정 잔액 50 추정(`*`), 잔액 부족 응답이 오면 추정 표시 |
| 외형 서버 저장 | 계정별 로컬 `profile.cfg` + 매 `join` 에 look 전송 |
| 전체 랭킹 (5종) | 온라인 "준비 중". "이 방" 랭킹(물고기·희귀어)은 접속 이후 `catch` 로 실시간 집계. "내 기록"은 이 기기 누적값 |
| 누적 기록·도감 서버 저장 | 계정별 로컬 `save.json` |
| 강화 비용 조회 | 서버 저장소 `config/game.json` 정책을 "예상"으로 표시, 실제 비용은 응답 |
| 물고기별 미니게임 난이도 | 낚싯대 단계 + 무작위 입질 세기 |

## 6. 결과를 모르는 요청 (이중 보상 방지)

- 응답을 못 받으면(시간 초과·네트워크 오류·`commit_outcome_unknown` 등) 같은 키로 최대 2회 다시 보낸다.
- 그래도 모르면 요청(작업, 본문, 키)을 계정별 `pending_ops.json` 에 남긴다. 화면에는 "결과를 확인하지 못했어요"를 띄우고 **보상을 임의로 주지 않는다.**
- 다음 요청 전, 8초마다, 다음 로그인 때 같은 키·같은 본문으로 다시 보내 서버가 확정한 결과를 받아 **한 번만** 반영한다.
- 회수되기 전에는 새 낚시·판매·강화 요청을 보내지 않는다(순서 보장). 24시간이 지난 기록은 버린다(서버 멱등성 보관 기간과 맞출 것 — C 에 확인).
