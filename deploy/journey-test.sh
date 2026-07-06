#!/usr/bin/env bash
# 다인가구 유저 여정 스모크 테스트 (이미지 생성 = 유료 endpoint 제외).
# 쓰기(mutation) 포함이므로, 실행 전후로 OPERATIONS.md §6 스냅샷 백업/복원 권장.
#
# 사용:  BASE=https://<현재 터널>.trycloudflare.com  bash deploy/journey-test.sh
set -uo pipefail
BASE="${BASE:-https://contents-plaintiff-clarke-items.trycloudflare.com}"
U="u_01"
T="$(mktemp -d)"; IMG="$T/seed.jpg"
PASS=0; FAIL=0
hr(){ printf '%s\n' "----------------------------------------------------------------"; }
jget(){ python3 -c "import json;d=json.load(open('$1'));
try: print($2)
except Exception as e: print('ERR:'+str(e))"; }
check(){ if [ "$2" = "$3" ]; then echo "  ✅ $1: $3"; PASS=$((PASS+1)); else echo "  ❌ $1: got '$3' expected '$2'"; FAIL=$((FAIL+1)); fi; }
note(){ echo "  ℹ️  $1"; }

echo "BASE=$BASE  user=$U"; hr
# 유효한 시드 이미지를 백엔드에서 받아와 업로드 테스트에 사용
curl -s -m20 -o "$IMG" "$BASE/uploads/seed/IMG_8211.jpg"

echo "[1] GET /health"
code=$(curl -s -m10 -o "$T/1" -w '%{http_code}' "$BASE/health")
check http 200 "$code"; check status ok "$(jget "$T/1" "d['status']")"; hr

echo "[2] POST /api/auth/demo-login"
code=$(curl -s -m10 -o "$T/2" -w '%{http_code}' -X POST "$BASE/api/auth/demo-login" -H 'Content-Type: application/json' -d '{"userId":"u_01"}')
check http 200 "$code"; check token demo-u_01 "$(jget "$T/2" "d['token']")"; hr

echo "[3] GET /api/users"
code=$(curl -s -m10 -o "$T/3" -w '%{http_code}' "$BASE/api/users")
check http 200 "$code"; check count 4 "$(jget "$T/3" "len(d['items'])")"; hr

echo "[4-9] GET /api/setlogs (filters)"
for f in all:5 friends:4 meal:1 nearby:3 sameGender:3 oppositeGender:1; do
  flt="${f%%:*}"; exp="${f##*:}"
  code=$(curl -s -m10 -o "$T/f_$flt" -w '%{http_code}' "$BASE/api/setlogs?filter=$flt&userId=$U")
  check "filter=$flt (http=$code)" "$exp" "$(jget "$T/f_$flt" "len(d['items'])")"
done; hr

echo "[10] GET /api/flash-meets"
code=$(curl -s -m10 -o "$T/10" -w '%{http_code}' "$BASE/api/flash-meets?userId=$U")
check http 200 "$code"; check "active meets" 4 "$(jget "$T/10" "len(d['items'])")"; hr

echo "[11] GET /api/chats"
code=$(curl -s -m10 -o "$T/11" -w '%{http_code}' "$BASE/api/chats?userId=$U")
check http 200 "$code"; check rooms 2 "$(jget "$T/11" "len(d['items'])")"; hr

echo "[12] GET /api/chats/c_01/messages"
code=$(curl -s -m10 -o "$T/12" -w '%{http_code}' "$BASE/api/chats/c_01/messages")
check http 200 "$code"; check messages 2 "$(jget "$T/12" "len(d['items'])")"; hr

echo "[13] GET /api/album"
code=$(curl -s -m10 -o "$T/13" -w '%{http_code}' "$BASE/api/album?userId=$U")
check http 200 "$code"; check "album items" 0 "$(jget "$T/13" "len(d['items'])")"; hr

echo "[14] POST like s_01 (true)  [seed=12]"
code=$(curl -s -m10 -o "$T/14" -w '%{http_code}' -X POST "$BASE/api/setlogs/s_01/like" -H 'Content-Type: application/json' -d '{"liked":true}')
check http 200 "$code"; check like_count 13 "$(jget "$T/14" "d['likeCount']")"; hr

echo "[15] POST like s_01 (false)"
code=$(curl -s -m10 -o "$T/15" -w '%{http_code}' -X POST "$BASE/api/setlogs/s_01/like" -H 'Content-Type: application/json' -d '{"liked":false}')
check http 200 "$code"; check like_count 12 "$(jget "$T/15" "d['likeCount']")"; hr

echo "[16] POST chat message  (KNOWN BUG: Gemini chat moderation, OPERATIONS.md §10-1)"
code=$(curl -s -m60 -o "$T/16" -w '%{http_code}' -X POST "$BASE/api/chats/c_01/messages" -H 'Content-Type: application/json' -d '{"senderId":"u_01","text":"여정 점검용 테스트 메시지입니다 :)"}')
note "http=$code  (현재 400 CHAT_MESSAGE_BLOCKED 이면 알려진 이슈)"; hr

echo "[17] POST /api/friends/u_03"
code=$(curl -s -m10 -o "$T/17" -w '%{http_code}' -X POST "$BASE/api/friends/u_03" -H 'Content-Type: application/json' -d '{"userId":"u_01"}')
check http 200 "$code"; check ok True "$(jget "$T/17" "d['ok']")"; hr

echo "[18] GET setlogs?filter=friends  (befriend u_03 반영 → 5)"
code=$(curl -s -m10 -o "$T/18" -w '%{http_code}' "$BASE/api/setlogs?filter=friends&userId=$U")
check "friends after befriend" 5 "$(jget "$T/18" "len(d['items'])")"; hr

echo "[19] POST /api/flash-meets (create)"
code=$(curl -s -m10 -o "$T/19" -w '%{http_code}' -X POST "$BASE/api/flash-meets" -H 'Content-Type: application/json' \
  -d '{"creatorId":"u_01","type":"meal","message":"[테스트] 저녁 같이 먹을 사람","cityLabel":"성수","expiresInHours":1}')
check http 200 "$code"; note "flash id=$(jget "$T/19" "d['item']['id']")"; hr

echo "[20] POST /api/flash-meets/r_02/join"
code=$(curl -s -m10 -o "$T/20" -w '%{http_code}' -X POST "$BASE/api/flash-meets/r_02/join" -H 'Content-Type: application/json' -d '{"userId":"u_01"}')
check http 200 "$code"; note "chat_room=$(jget "$T/20" "d['chatRoomId']")"; hr

echo "[21] POST /api/setlogs (multipart upload + Gemini image moderation)"
code=$(curl -s -m90 -o "$T/21" -w '%{http_code}' -X POST "$BASE/api/setlogs" \
  -F "userId=u_01" -F "caption=[테스트] 여정 점검용 로그" -F "category=meal" -F "visibility=public" -F "cityLabel=성수" \
  -F "media=@$IMG;type=image/jpeg")
check http 201 "$code"; note "new setlog=$(jget "$T/21" "d['item']['id']")  moderation=$(jget "$T/21" "d['item']['moderationStatus']")"; hr

echo "[22] POST /api/setlogs/caption-suggestion (Gemini caption)"
code=$(curl -s -m60 -o "$T/22" -w '%{http_code}' -X POST "$BASE/api/setlogs/caption-suggestion" -F "image=@$IMG;type=image/jpeg")
check http 200 "$code"; note "safety=$(jget "$T/22" "d['safetyStatus']")  suggestion=$(jget "$T/22" "d['suggestedCaption']")"; hr

echo "[23] GET setlogs?filter=all  (신규 로그 반영 → 6)"
code=$(curl -s -m10 -o "$T/23" -w '%{http_code}' "$BASE/api/setlogs?filter=all&userId=$U")
check "all after create" 6 "$(jget "$T/23" "len(d['items'])")"; hr

echo "SKIPPED (유료, OpenAI): POST /api/ai/group-photo, POST /api/ai/memo-photo"
rm -rf "$T"; hr
echo "RESULT: PASS=$PASS  FAIL=$FAIL"
