# 다인가구(Setlog) 운영 런북 & 현재 스펙

> 배포일 2026-07-01 기준. 이 문서는 **살아있는 데모 서비스의 운영 방법 + 현재까지의 스펙**을 남긴다.
> 최초 배포 절차(0부터 세팅)는 [`DEPLOY.md`](./DEPLOY.md) 참고. 이 문서는 **이미 떠 있는 서비스를 굴리는 법**에 집중.

---

## 0. 한눈에 보기

```
[브라우저]
   │ https
   ▼
[Vercel 정적 SPA]  https://multi-person-household.vercel.app
   │ fetch(VITE_API_BASE_URL)  ← 여기가 터널 URL (바뀜!)
   ▼
[Cloudflare quick tunnel]  https://<random>.trycloudflare.com   (tmux 세션, 재시작 시 URL 변경)
   │
   ▼
[Oracle A1  127.0.0.1:8000]  uvicorn FastAPI + SQLite + 로컬 uploads
```

| 항목 | 값 |
|---|---|
| 프론트 (고정) | https://multi-person-household.vercel.app |
| 백엔드 서버 | Oracle Cloud A1.Flex `a1-free-chuncheon` (region `ap-chuncheon-1`) |
| 서버 사양 | Ubuntu 24.04 aarch64 · 2 OCPU · 11GB RAM · 45GB 디스크 · Always Free |
| SSH | `ssh oci-a1` (alias, user `ubuntu`, IP `144.24.66.149`) |
| 백엔드 프로세스 | systemd `daingagu-backend` (uvicorn @ 127.0.0.1:8000) |
| 터널 | cloudflared quick tunnel, tmux 세션 `tunnel`, 로그 `/tmp/tunnel.log` |
| 현재 터널 URL | `https://contents-plaintiff-clarke-items.trycloudflare.com` (수시 변경) |
| AI | `MOCK_AI=false` — Gemini(검열·캡션) 실사용 / OpenAI `gpt-image-2`(이미지 생성, 유료) |

**서버 내부 경로 (외우기)**
| 무엇 | 경로 |
|---|---|
| 레포 | `/home/ubuntu/multi-person-household` |
| 백엔드 | `.../backend` |
| DB(SQLite) | `.../backend/daingagu.db` |
| 업로드 | `.../backend/app/uploads`  ⚠️ (`backend/uploads`가 아니라 `app/uploads`. config가 `app/` 기준으로 해석) |
| 환경변수 | `.../backend/.env`  (루트 `.env`보다 우선) |
| uv 바이너리 | `/home/ubuntu/.local/bin/uv`  (비대화형 SSH엔 PATH에 없음 → **풀경로로 호출**) |

---

## 1. 서버 접속

```bash
ssh oci-a1                      # = ssh ubuntu@144.24.66.149  (~/.ssh/config alias)
```
- 키: `~/.ssh/oci_a1_chuncheon`. 집 메인 PC는 자기 기존 키(`oci_a1_ed25519` / `a1-free-chuncheon`)로 접속됨(서버 authorized_keys에 3개 등록).
- **IP는 인스턴스 stop/start 시 바뀔 수 있음.** 바뀌면 `~/.ssh/config`의 HostName 갱신.
- 22번 막히면 OCI 콘솔 → VCN → Security List에 Ingress TCP 22 확인.

---

## 2. 백엔드 (systemd `daingagu-backend`)

부팅 시 자동 기동됨(`enabled`). 죽으면 3초 후 자동 재시작(`Restart=always`).

```bash
# 상태 / 로그 / 재시작
systemctl status daingagu-backend --no-pager
journalctl -u daingagu-backend -n 100 --no-pager        # 최근 로그
journalctl -u daingagu-backend -f                       # 실시간
sudo systemctl restart daingagu-backend

# 헬스체크 (로컬)
curl -s http://127.0.0.1:8000/health        # -> {"status":"ok"}
```
- 기동 시 `seed_database()`가 **idempotent upsert**로 시드 데이터를 항상 재생성한다. 시드 setlog의 `like_count`, flash meet 만료시간 등은 **재시작 때마다 시드값으로 리셋**됨(사용자가 만든 행은 유지).
- 코드/의존성 갱신 후:
  ```bash
  cd /home/ubuntu/multi-person-household && git pull
  cd backend && /home/ubuntu/.local/bin/uv sync      # uv.lock 기준 (openai 2.36.0). requirements.txt는 stale, 쓰지 말 것
  sudo systemctl restart daingagu-backend
  ```

---

## 3. Cloudflare 퀵터널  ⚠️ 가장 깨지기 쉬운 부분

퀵터널은 **계정/도메인 없이** 백엔드를 공개하지만, **URL이 재시작마다 랜덤으로 바뀐다**. 그리고 **부팅 시 자동 기동되지 않는다**(systemd 아님, tmux 세션 `tunnel`에서만 돎).

```bash
# 살아있는지 / 현재 URL 확인
tmux ls                                                  # 'tunnel' 세션 있어야 정상
grep -Eo 'https://[a-z0-9-]+\.trycloudflare\.com' /tmp/tunnel.log | tail -1

# 죽었으면 다시 띄우기
tmux new -s tunnel                                       # 새 세션
cd /home/ubuntu/multi-person-household && ./deploy/quick-tunnel.sh   # https://<random>.trycloudflare.com 출력
# Ctrl-b 다음 d 로 detach

# 외부에서 검증
curl https://<random>.trycloudflare.com/health           # -> {"status":"ok"}
```

**URL이 바뀌면 반드시 프론트도 갱신** (§4). 안 하면 프론트가 죽은 URL을 때려 CORS/네트워크 에러.

> 고정 URL이 필요하면 → Cloudflare **named tunnel**(도메인 필요) 또는 **Tailscale Funnel**로 승급. 지금은 도메인 없어서 퀵터널.

---

## 4. 프론트엔드 (Vercel)

| 항목 | 값 |
|---|---|
| 프로젝트 | `multi-person-household` (team `kimbyeongju`, 로그인 `rlaqudwn1`) |
| 고정 도메인 | https://multi-person-household.vercel.app |
| 프레임워크 | Vite · build `npm run build` · output `dist` · root=레포 루트 |
| 핵심 env | `VITE_API_BASE_URL = https://<현재 터널>.trycloudflare.com` (반드시 https) |
| CLI | `/home/rlaqu/.local/node/bin/vercel` (PATH에 없음, 풀경로) |

**터널 URL이 바뀌었을 때 프론트 갱신 절차:**
1. Vercel 대시보드 → Project → Settings → Environment Variables → `VITE_API_BASE_URL`를 새 터널 URL로 수정
   (또는 CLI: `vercel env rm VITE_API_BASE_URL production` → `vercel env add ...`)
2. **재배포**(빌드 타임에 주입되므로 env만 바꾸면 안 되고 재배포 필수): `vercel --prod` 또는 대시보드 Redeploy
3. 백엔드 `CLIENT_ORIGIN`은 **그대로**(Vercel 도메인은 고정). 터널만 바뀌므로 백엔드 재시작 불필요.

> ⚠️ Vercel이 이 레포를 monorepo(`services`)로 오인해 `vercel.json`을 자동 생성하면 빌드가 깨진다. 해결: `vercel.json` 삭제 + 프로젝트 framework를 `vite`로 고정(대시보드 또는 API PATCH). `.vercelignore`가 backend/docs/deploy 제외.

---

## 5. 환경변수 (`backend/.env`)

```
PORT=8000
CLIENT_ORIGIN=https://multi-person-household.vercel.app   # CORS 허용 origin(단일). 프론트 도메인과 일치해야 함
DATABASE_URL=sqlite:///./daingagu.db
MOCK_AI=true                                              # 현재 true(비용안전). false면 실제 Gemini/OpenAI 호출
UPLOAD_DIR=uploads
OPENAI_API_KEY=sk-proj-...                                # gpt-image-2 (이미지 생성, 유료). MOCK_AI=true면 미호출
GEMINI_API_KEY=...                                        # 검열/캡션
GEMINI_CAPTION_TIMEOUT_SECONDS=45                         # 기본 8s는 짧음(이미지 분석 ~10s) → 45로 상향
GEMINI_MODERATION_TIMEOUT_SECONDS=45                      # 기본 18s → 45
AI_GUARD_SECRET=<hex>                                     # 설정 시 /api/ai/* 는 헤더 X-AI-Key 일치해야 호출 가능(빈값=가드 off)
```

### 보안 조치 이력 (2026-07-01 저녁)
- **`MOCK_AI=true`로 전환** — 유료 OpenAI 지출 원천 차단(코드가 mock 이미지 반환). 실제 데모 때 `false`로.
- **AI 엔드포인트 헤더 가드** — `/api/ai/*`(group-photo·memo-photo)는 `AI_GUARD_SECRET` 설정 시 요청 헤더 `X-AI-Key`가 일치해야 함. 없으면 **403 `AI_FORBIDDEN`**. 코드: `routers/ai.py` `require_ai_key` 의존성 + `config.py` `ai_guard_secret`. ⚠️ 프론트(브라우저)는 이 헤더를 안 보내므로 **가드 켜면 브라우저 이미지생성은 403**. 실제로 브라우저에서 쓰려면 시크릿을 프론트에 넣거나(=공개됨) 진짜 인증을 붙여야 함 — 데모용으론 "가드 켠 채 이미지생성은 인증된 호출만" 권장.
- **OS 보안 업데이트 전부 적용** — `apt upgrade` + 커널(`linux-oracle` 6.17.0-1018) 설치. 남은 보안 업데이트 0. ⚠️ **재부팅 대기**(apparmor + 새 커널 활성화). 재부팅 시 IP·터널 URL 바뀌므로 §7 절차 필요.
- **OpenAI 하드캡 주의:** OpenAI는 monthly budget을 **알림 전용**으로 바꿈(초과해도 차단 안 됨). 진짜 하드캡은 **선불 크레딧 + auto-recharge OFF**뿐. https://platform.openai.com/settings/organization/limits (예산·알림) / .../billing (크레딧·auto-recharge) / https://platform.openai.com/usage (사용량) / https://platform.openai.com/api-keys (키 회전).
- **키는 절대 커밋/유출 금지.** 서버에서 직접 편집(VS Code SSH 등). 확인 시 길이/prefix만 보고 값은 출력하지 말 것.
- 키 유효성은 **무료** 엔드포인트로 확인: `curl https://api.openai.com/v1/models -H "Authorization: Bearer $KEY"` (유료 이미지 생성으로 확인 금지).
- OpenAI 키 붙일 때 `sk-` **중복 주의**(템플릿에 `sk-` 프리필 있으면 `sk-sk-`로 401).

---

## 6. 백업 & 복원 (스냅샷)  ★ 데이터 안전하게 만지는 법

DB는 SQLite 단일 파일, 업로드는 로컬 디렉토리라서 **파일 복사만으로 완전 백업/복원**이 된다. (테스트·데모 리허설 전에 뜨고, 끝나면 원복하는 용도로 검증됨.)

**백업(스냅샷):**
```bash
ssh oci-a1
B=/home/ubuntu/multi-person-household/backend
mkdir -p /tmp/journeytest
sudo systemctl stop daingagu-backend                  # 일관성 위해 정지(다운타임 ~2초)
cp $B/daingagu.db /tmp/journeytest/daingagu.db.bak
cp -a $B/app/uploads /tmp/journeytest/uploads.bak
sudo systemctl start daingagu-backend
md5sum /tmp/journeytest/daingagu.db.bak                # 복원 검증용 해시 기록
```

**복원(원복):**
```bash
B=/home/ubuntu/multi-person-household/backend
sudo systemctl stop daingagu-backend
rm -f $B/daingagu.db $B/daingagu.db-wal $B/daingagu.db-shm   # 스테일 WAL 제거 필수
cp /tmp/journeytest/daingagu.db.bak $B/daingagu.db
rm -rf $B/app/uploads && cp -a /tmp/journeytest/uploads.bak $B/app/uploads
sudo systemctl start daingagu-backend
md5sum $B/daingagu.db                                  # 백업 해시와 일치하면 바이트 단위 원복 성공
```
> 재기동 시 시드가 idempotent하게 재생성되므로 시드 데이터는 유지되고, **스냅샷에 없던(=테스트가 만든) 행만 사라진다.** 2026-07-01 유저 여정 테스트를 이 방식으로 돌리고 md5 일치까지 확인해 완전 원복함.

---

## 7. 재부팅 후 복구 체크리스트

서버가 리부트되면 **백엔드는 자동 복구되지만 터널은 안 뜬다.**
```bash
ssh oci-a1
systemctl is-active daingagu-backend      # active 여야 함(자동)
tmux ls                                    # 'tunnel' 없으면 §3으로 다시 띄우기
# 터널 새로 뜨면 URL 바뀜 → §4로 Vercel VITE_API_BASE_URL 갱신 + 재배포
```
IP까지 바뀌었으면 `~/.ssh/config` HostName도 갱신.

---

## 8. 현재 API 스펙

Base: `/`. 에러는 `{"error":{"code","message"}}`. 요청/응답 JSON은 **camelCase**(`userId`, `likeCount` 등).

| Method | Path | 설명 | 비고 |
|---|---|---|---|
| GET | `/health` | 헬스체크 | |
| POST | `/api/auth/demo-login` | `{userId}` → `{token, user}` | 데모 로그인 |
| GET | `/api/users` | 유저 목록 | |
| GET | `/api/setlogs?filter=&userId=` | 피드 | filter: `all/friends/sameGender/oppositeGender/nearby/meal` |
| POST | `/api/setlogs` | 로그 작성 (multipart) | `userId,caption,category,visibility,cityLabel,media[,thumbnail]` · Gemini 이미지 검열 |
| POST | `/api/setlogs/from-url` | URL 이미지로 작성 | |
| POST | `/api/setlogs/caption-suggestion` | 썸네일 → 캡션 추천 (multipart `image`) | Gemini(flash-lite) |
| POST | `/api/setlogs/{id}/like` | `{liked:bool}` → `{likeCount}` | approved 로그만 |
| GET | `/api/flash-meets?userId=` | 번개 목록(활성) | |
| POST | `/api/flash-meets` | 번개 생성 | `expiresInHours` 1~3 |
| POST | `/api/flash-meets/{id}/join` | 참여 → `{chatRoomId, flashMeet}` | 생성자는 참여 불가 |
| POST | `/api/friends/{targetId}` | `{userId}` 친구 추가(양방향+채팅방 생성) | |
| GET | `/api/chats?userId=` | 채팅방 목록 | |
| GET | `/api/chats/{roomId}/messages` | 메시지 목록 | |
| POST | `/api/chats/{roomId}/messages` | `{senderId,text}` 메시지 전송 | ⚠️ **§10 버그로 현재 전부 차단됨** |
| GET | `/api/album?userId=` | AI 그룹포토 앨범 | |
| POST | `/api/ai/group-photo` | 그룹포토 생성 | 💰 **유료(OpenAI)**. `prompt` 필수, source ≥2 |
| POST | `/api/ai/memo-photo` | 메모포토 생성 | 💰 **유료(OpenAI)** |
| WS | `/ws?userId=` | 웹소켓 | **프론트 미사용**(REST-only) |

**피드 필터 규칙:** 차단(blocked) 로그는 절대 노출 안 됨. `all`=공개+본인+친구 / `friends`=친구·본인의 public·friends / `sameGender`·`oppositeGender`·`nearby`(같은 city)·`meal`=공개 한정. `public`이라는 필터는 **없음**.

---

## 9. 시드 데이터 (재기동 시 항상 재생성)

- **유저:** `u_01`(성수 지은,여,성수/프론트 로그인 계정)·`u_02`(여,성수)·`u_03`(뚝섬 산책러,남,뚝섬)·`u_04`(여,성수)
  - ⚠️ 낡은 문서의 `user-mina`는 **없음**. 실제는 `u_01`~`u_04`.
- **친구:** u_01 ↔ u_02, u_01 ↔ u_04
- **Setlog:** `s_01`~`s_05`(승인) + `s_blocked_01`(차단, 피드 미노출). `s_04`는 friends 공개, `s_05`는 meal.
- **번개(flash):** `r_01`~`r_04`(활성)
- **채팅방:** `c_01`(u_01,u_02)·`c_02`(u_01,u_04) / 메시지 `m_01`~`m_03`
- 기본 피드 기대치(userId=u_01): all=5, friends=4, meal=1, nearby=3, sameGender=3, oppositeGender=1

---

## 10. 알려진 이슈 (현재 미수정, 문서로만 남김)

1. **채팅 검열이 모든 메시지를 차단** — `MOCK_AI=false`일 때 `POST /api/chats/{room}/messages`가 정상 문구도 전부 `CHAT_MESSAGE_BLOCKED`(400).
   - 원인: `services/moderation.py` `_build_chat_payload`의 `maxOutputTokens: 48`. 검열 모델 `gemini-2.5-flash`가 **thinking 모델**이라 48토큰을 내부 사고(`thoughtsTokenCount:42`)에 다 쓰고 `finishReason: MAX_TOKENS`로 결정 JSON을 못 뱉음 → 파서가 `_status_from_gemini_response`의 **기본값 blocked**(moderation.py:292)로 폴백.
   - **미수정 결정(2026-07-01):** 데모에서 채팅은 필수 아님. 고치려면 `generationConfig`에 `maxOutputTokens: 512` + `thinkingConfig: {thinkingBudget: 0}` 추가.
   - 참고: 이미지 검열(`_build_gemini_payload`)은 토큰 상한이 없어 정상, 캡션은 `flash-lite`+96토큰이라 정상.
2. **퀵터널 URL 휘발성** — §3/§4. 재시작마다 URL 변경 + 부팅 시 자동기동 안 됨.
3. **이미지 생성 = 유료 + 100초 제한** — `POST /api/ai/group-photo|memo-photo`는 OpenAI `gpt-image-2` 실과금. 게다가 Cloudflare 무료 프록시는 단일 요청 ~100초 상한이라, 생성이 오래 걸리면 브라우저에서 **524**가 날 수 있음(키/코드 문제 아님). 테스트는 **의도적으로 아낄 것**.

---

## 11. 유저 여정 스모크 테스트

이미지 생성(§10-3) 제외한 전 엔드포인트를 공개 터널로 훑는 스크립트: [`deploy/journey-test.sh`](./journey-test.sh).
사용 전 §6 백업 → 실행 → §6 복원 순서 권장(멱등 아닌 쓰기 포함).
```bash
BASE=https://<현재 터널>.trycloudflare.com bash deploy/journey-test.sh
```
2026-07-01 실행 결과: 33개 체크 중 32 PASS, 1 FAIL(§10-1 채팅). 이후 스냅샷 복원으로 완전 원복.
