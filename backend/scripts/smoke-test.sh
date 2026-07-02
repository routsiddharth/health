#!/usr/bin/env bash
# Exercises the running local Supabase stack end-to-end, one section per
# milestone. Bypasses real Apple credentials by creating the auth user
# directly via the admin API (which fires the same on_auth_user_created
# trigger a real Apple sign-in would). Run after `supabase start`.
set -euo pipefail
cd "$(dirname "$0")/.."

API_URL="http://127.0.0.1:54321"
STATUS_JSON=$(npx --yes supabase status -o json 2>/dev/null)
ANON_KEY=$(echo "$STATUS_JSON" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).ANON_KEY))")
SERVICE_ROLE_KEY=$(echo "$STATUS_JSON" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).SERVICE_ROLE_KEY))")
DB_URL=$(echo "$STATUS_JSON" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).DB_URL))")

pass=0
fail=0
check() {
  local desc="$1" got="$2" want="$3"
  if [ "$got" = "$want" ]; then
    echo "  ok   $desc"
    pass=$((pass + 1))
  else
    echo "  FAIL $desc (got '$got', want '$want')"
    fail=$((fail + 1))
  fi
}

echo "== B0: auth + /me =="

EMAIL="smoketest-$$@example.com"
CREATE_RESP=$(curl -sS -X POST "$API_URL/auth/v1/admin/users" \
  -H "Authorization: Bearer $SERVICE_ROLE_KEY" -H "apikey: $SERVICE_ROLE_KEY" -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"testpass123!\",\"email_confirm\":true,\"user_metadata\":{\"given_name\":\"Sidd\",\"family_name\":\"Rout\",\"sub\":\"000123.testapplesub.$$\"}}")
USER_ID=$(echo "$CREATE_RESP" | node -e "process.stdin.on('data',d=>{try{console.log(JSON.parse(d).id)}catch(e){}})")
[ -n "$USER_ID" ] || { echo "  FAIL could not create test auth user: $CREATE_RESP"; exit 1; }

PROFILE_SUB=$(psql "$DB_URL" -tAc "select apple_sub from public.users where id='$USER_ID';")
check "on_auth_user_created provisions public.users" "$PROFILE_SUB" "000123.testapplesub.$$"

TOKEN_RESP=$(curl -sS -X POST "$API_URL/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"testpass123!\"}")
ACCESS_TOKEN=$(echo "$TOKEN_RESP" | node -e "process.stdin.on('data',d=>{try{console.log(JSON.parse(d).access_token)}catch(e){}})")
[ -n "$ACCESS_TOKEN" ] || { echo "  FAIL could not sign in test user: $TOKEN_RESP"; exit 1; }

UNAUTH_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" "$API_URL/functions/v1/me" -H "apikey: $ANON_KEY")
check "GET /me unauthenticated -> 401" "$UNAUTH_STATUS" "401"

GET_STATUS=$(curl -sS -o /tmp/me_get.json -w "%{http_code}" "$API_URL/functions/v1/me" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN")
check "GET /me authenticated -> 200" "$GET_STATUS" "200"
check "GET /me returns correct id" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/me_get.json')).id)")" "$USER_ID"

NEW_HANDLE="sidd_$$"
PATCH_STATUS=$(curl -sS -o /tmp/me_patch.json -w "%{http_code}" -X PATCH "$API_URL/functions/v1/me" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN" -H "Content-Type: application/json" \
  -d "{\"handle\":\"$NEW_HANDLE\"}")
check "PATCH /me -> 200" "$PATCH_STATUS" "200"
check "PATCH /me updates handle" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/me_patch.json')).handle)")" "$NEW_HANDLE"

APPLE_MISSING_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/auth/apple" -H "apikey: $ANON_KEY" -H "Content-Type: application/json" -d '{}')
check "POST /auth/apple missing token -> 400" "$APPLE_MISSING_STATUS" "400"

APPLE_BOGUS_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/auth/apple" -H "apikey: $ANON_KEY" -H "Content-Type: application/json" -d '{"identity_token":"not-a-real-jwt"}')
check "POST /auth/apple bogus token -> 401 (not 500)" "$APPLE_BOGUS_STATUS" "401"

auth() { curl -sS -H "apikey: $ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN" -H "Content-Type: application/json" "$@"; }

echo
echo "== B1: connections + ingest + timeline + cursors =="

CONN_STATUS=$(auth -o /tmp/conn.json -w "%{http_code}" -X POST "$API_URL/functions/v1/connections/apple_health")
check "POST /connections/apple_health -> 201" "$CONN_STATUS" "201"
CONNECTION_ID=$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/conn.json')).id)")

CONN_OAUTH_STATUS=$(auth -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/connections/whoop")
check "POST /connections/whoop (no adapter yet) -> 400" "$CONN_OAUTH_STATUS" "400"

LIST_CONN=$(auth -s "$API_URL/functions/v1/connections" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).length))")
check "GET /connections lists 1 connection" "$LIST_CONN" "1"

STEP_UUID="11111111-1111-1111-1111-111111111111"
INGEST_BODY=$(cat <<JSON
{"events":[
  {"source":"apple_health","type_identifier":"HKQuantityTypeIdentifierStepCount","uuid":"$STEP_UUID","start_date":"2026-07-01T12:00:00Z","end_date":"2026-07-01T12:30:00Z","value":1200,"unit":"count","timezone":"America/New_York"},
  {"source":"manual","type":"sleep","start_at":"2026-07-01T04:00:00Z","end_at":"2026-07-01T11:00:00Z","value":7,"unit":"hr","timezone":"America/New_York","client_event_id":"client-sleep-1"},
  {"source":"apple_health","type_identifier":"HKQuantityTypeIdentifierNotMapped","uuid":"22222222-2222-2222-2222-222222222222","start_date":"2026-07-01T12:00:00Z","timezone":"America/New_York"}
]}
JSON
)
INGEST_STATUS=$(auth -o /tmp/ingest1.json -w "%{http_code}" -X POST "$API_URL/functions/v1/ingest/events" -d "$INGEST_BODY")
check "POST /ingest/events -> 200" "$INGEST_STATUS" "200"
check "ingest: 2 succeeded" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/ingest1.json')).succeeded)")" "2"
check "ingest: 1 failed (unmapped type)" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/ingest1.json')).failed)")" "1"

ROW_COUNT_1=$(psql "$DB_URL" -tAc "select count(*) from public.health_events where user_id='$USER_ID';")
check "2 health_events rows after first ingest" "$ROW_COUNT_1" "2"

# Re-POST the same batch: idempotent re-sync must not duplicate rows (§6.2).
auth -o /tmp/ingest2.json -w "%{http_code}" -X POST "$API_URL/functions/v1/ingest/events" -d "$INGEST_BODY" >/dev/null
ROW_COUNT_2=$(psql "$DB_URL" -tAc "select count(*) from public.health_events where user_id='$USER_ID';")
check "re-ingesting the same batch does not duplicate rows" "$ROW_COUNT_2" "2"

LOCAL_DATE=$(psql "$DB_URL" -tAc "select local_date from public.health_events where source_external_id='$STEP_UUID';")
check "local_date computed in event's timezone (America/New_York on 2026-07-01T12:00Z)" "$LOCAL_DATE" "2026-07-01"

TIMELINE_COUNT=$(auth -s "$API_URL/functions/v1/timeline?from=2026-06-25&to=2026-07-05" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).events.length))")
check "GET /timeline returns both events in range" "$TIMELINE_COUNT" "2"

TIMELINE_EMPTY=$(auth -s "$API_URL/functions/v1/timeline?from=2020-01-01&to=2020-01-02" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).events.length))")
check "GET /timeline outside range returns 0" "$TIMELINE_EMPTY" "0"

CURSOR_STATUS=$(auth -o /tmp/cursor.json -w "%{http_code}" -X PUT "$API_URL/functions/v1/sync/cursors/$CONNECTION_ID/steps" -d '{"cursor":"anchor-abc"}')
check "PUT /sync/cursors/:connection/:type -> 200" "$CURSOR_STATUS" "200"
check "cursor value round-trips" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/cursor.json')).cursor)")" "anchor-abc"

CURSOR_LIST_COUNT=$(auth -s "$API_URL/functions/v1/sync/cursors" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).length))")
check "GET /sync/cursors lists 1 cursor" "$CURSOR_LIST_COUNT" "1"

echo
echo "== B3: scoring =="

# A full scoreable day on 2026-07-02 (America/New_York). The sleep session
# spans midnight — starts 23:15 on 07-01, ends 06:45 on 07-02 — so the §6.5
# wake-day rule must bucket it to 07-02.
B3_BODY=$(cat <<JSON
{"events":[
  {"source":"apple_health","type_identifier":"HKCategoryTypeIdentifierSleepAnalysis","uuid":"b3-sleep-$$","start_date":"2026-07-02T03:15:00Z","end_date":"2026-07-02T10:45:00Z","value":27000,"unit":"s","timezone":"America/New_York","metadata":{"stage":"asleepCore"}},
  {"source":"apple_health","type_identifier":"HKQuantityTypeIdentifierStepCount","uuid":"b3-steps-$$","start_date":"2026-07-02T13:00:00Z","end_date":"2026-07-02T13:30:00Z","value":8000,"unit":"count","timezone":"America/New_York"},
  {"source":"apple_health","type_identifier":"HKQuantityTypeIdentifierHeartRateVariabilitySDNN","uuid":"b3-hrv-$$","start_date":"2026-07-02T11:00:00Z","value":58,"unit":"ms","timezone":"America/New_York"}
]}
JSON
)
B3_STATUS=$(auth -o /tmp/b3_ingest.json -w "%{http_code}" -X POST "$API_URL/functions/v1/ingest/events" -d "$B3_BODY")
check "B3 ingest -> 200, all ok" "$B3_STATUS/$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b3_ingest.json')).succeeded)")" "200/3"

SLEEP_DATE=$(psql "$DB_URL" -tAc "select local_date from public.health_events where source_external_id='b3-sleep-$$';")
check "overnight sleep buckets to wake day (§6.5)" "$SLEEP_DATE" "2026-07-02"

auth -s "$API_URL/functions/v1/scores?from=2026-07-02&to=2026-07-02" > /tmp/b3_scores.json
day_field() { node -e "
  const d = JSON.parse(require('fs').readFileSync('/tmp/b3_scores.json')).days[0];
  const cat = (name) => d.categories.find(c => c.category === name);
  console.log($1);
"; }
check "scores day present" "$(day_field "d.local_date")" "2026-07-02"
check "sleep 7h30m vs default baseline -> 63" "$(day_field "cat('sleep').score")" "63"
check "steps at baseline -> 50" "$(day_field "cat('activity').score")" "50"
check "HRV 58 vs default 50/20 -> 60" "$(day_field "cat('recovery').score")" "60"
check "aura = weighted mean x10 -> 575" "$(day_field "d.aura.score")" "575"

# Late-arriving data recomputes the already-scored past day (§6.6, §7).
auth -o /dev/null -X POST "$API_URL/functions/v1/ingest/events" -d "{\"events\":[
  {\"source\":\"apple_health\",\"type_identifier\":\"HKQuantityTypeIdentifierStepCount\",\"uuid\":\"b3-steps2-$$\",\"start_date\":\"2026-07-02T20:00:00Z\",\"value\":4000,\"unit\":\"count\",\"timezone\":\"America/New_York\"}]}"
auth -s "$API_URL/functions/v1/scores?from=2026-07-02&to=2026-07-02" > /tmp/b3_scores.json
check "late steps update the day's raw (8000 -> 12000)" "$(day_field "cat('activity').raw_value")" "12000"
check "late steps rescore activity -> 83" "$(day_field "cat('activity').score")" "83"
check "late steps recompute aura -> 693" "$(day_field "d.aura.score")" "693"

# Anti-gaming cap: an absurd day pegs at 100 and is flagged (§7).
auth -o /dev/null -X POST "$API_URL/functions/v1/ingest/events" -d "{\"events\":[
  {\"source\":\"apple_health\",\"type_identifier\":\"HKQuantityTypeIdentifierStepCount\",\"uuid\":\"b3-steps3-$$\",\"start_date\":\"2026-07-02T21:00:00Z\",\"value\":1000000,\"unit\":\"count\",\"timezone\":\"America/New_York\"}]}"
auth -s "$API_URL/functions/v1/scores?from=2026-07-02&to=2026-07-02" > /tmp/b3_scores.json
check "absurd steps cap at 100" "$(day_field "cat('activity').score")" "100"
check "cap is flagged (is_capped)" "$(day_field "cat('activity').is_capped")" "true"

# Direct forgery must be impossible — scores tables are SELECT-only (§1).
FORGE_ERR=$(psql "$DB_URL" -tAc "set role authenticated; set request.jwt.claims to '{\"sub\":\"$USER_ID\",\"role\":\"authenticated\"}'; insert into public.aura_scores (user_id, local_date, score) values ('$USER_ID','2026-07-02',1000);" 2>&1 || true)
check "client cannot forge aura_scores (permission denied)" "$(echo "$FORGE_ERR" | grep -c 'permission denied')" "1"

TODAY_STATUS=$(auth -o /dev/null -w "%{http_code}" "$API_URL/functions/v1/scores/today")
check "GET /scores/today (lazy recompute path) -> 200" "$TODAY_STATUS" "200"

echo
echo "== cleanup: DELETE /me cascades everything =="

DELETE_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" -X DELETE "$API_URL/functions/v1/me" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN")
check "DELETE /me -> 204" "$DELETE_STATUS" "204"

REMAINING_USERS=$(psql "$DB_URL" -tAc "select count(*) from public.users where id='$USER_ID';")
check "DELETE /me cascades public.users row" "$REMAINING_USERS" "0"

REMAINING_EVENTS=$(psql "$DB_URL" -tAc "select count(*) from public.health_events where user_id='$USER_ID';")
check "DELETE /me cascades health_events rows" "$REMAINING_EVENTS" "0"

REMAINING_CURSORS=$(psql "$DB_URL" -tAc "select count(*) from public.sync_cursors where connection_id='$CONNECTION_ID';")
check "DELETE /me cascades sync_cursors rows" "$REMAINING_CURSORS" "0"

REMAINING_SCORES=$(psql "$DB_URL" -tAc "select (select count(*) from public.daily_scores where user_id='$USER_ID') + (select count(*) from public.aura_scores where user_id='$USER_ID') + (select count(*) from public.baselines where user_id='$USER_ID');")
check "DELETE /me cascades scoring rows" "$REMAINING_SCORES" "0"

rm -f /tmp/me_get.json /tmp/me_patch.json /tmp/conn.json /tmp/ingest1.json /tmp/ingest2.json /tmp/cursor.json /tmp/b3_ingest.json /tmp/b3_scores.json

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
