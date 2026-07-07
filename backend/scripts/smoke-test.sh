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
ORB_HUE=$(node -e "const h=JSON.parse(require('fs').readFileSync('/tmp/me_get.json')).orb_hue; console.log(Number.isInteger(h) && h>=0 && h<360)")
check "GET /me returns an orb_hue in [0,360)" "$ORB_HUE" "true"

NEW_HANDLE="sidd_$$"
PATCH_STATUS=$(curl -sS -o /tmp/me_patch.json -w "%{http_code}" -X PATCH "$API_URL/functions/v1/me" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN" -H "Content-Type: application/json" \
  -d "{\"handle\":\"$NEW_HANDLE\"}")
check "PATCH /me -> 200" "$PATCH_STATUS" "200"
check "PATCH /me updates handle" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/me_patch.json')).handle)")" "$NEW_HANDLE"

ORB_HUE_STATUS=$(curl -sS -o /tmp/me_orbhue.json -w "%{http_code}" -X PATCH "$API_URL/functions/v1/me" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN" -H "Content-Type: application/json" \
  -d '{"orb_hue":88}')
check "PATCH /me orb_hue -> 200" "$ORB_HUE_STATUS/$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/me_orbhue.json')).orb_hue)")" "200/88"
ORB_HUE_OOR_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" -X PATCH "$API_URL/functions/v1/me" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN" -H "Content-Type: application/json" \
  -d '{"orb_hue":400}')
check "PATCH /me orb_hue out of range -> 400" "$ORB_HUE_OOR_STATUS" "400"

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

LIST_CONN_JSON=$(auth -s "$API_URL/functions/v1/connections")
check "GET /connections lists 1 connection" "$(echo "$LIST_CONN_JSON" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).length))")" "1"
check "GET /connections marks apple_health as score-eligible" "$(echo "$LIST_CONN_JSON" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d)[0].counts_toward_score))")" "true"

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

LOCAL_DATE=$(psql "$DB_URL" -tAc "select local_date from public.health_events where source_external_id='$STEP_UUID' and user_id='$USER_ID';")
check "local_date computed in event's timezone (America/New_York on 2026-07-01T12:00Z)" "$LOCAL_DATE" "2026-07-01"

TIMELINE_COUNT=$(auth -s "$API_URL/functions/v1/timeline?from=2026-06-25&to=2026-07-05" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).events.length))")
check "GET /timeline returns both events in range" "$TIMELINE_COUNT" "2"

MANUAL_SLEEP_SCORE_COUNT=$(psql "$DB_URL" -tAc "select count(*) from public.daily_scores where user_id='$USER_ID' and local_date='2026-07-01' and category='sleep';")
check "manual sleep event does not contribute to scoring" "$MANUAL_SLEEP_SCORE_COUNT" "0"
APPLE_ACTIVITY_SCORE_COUNT=$(psql "$DB_URL" -tAc "select count(*) from public.daily_scores where user_id='$USER_ID' and local_date='2026-07-01' and category='activity';")
check "Apple Health event still contributes to scoring" "$APPLE_ACTIVITY_SCORE_COUNT" "1"

TIMELINE_EMPTY=$(auth -s "$API_URL/functions/v1/timeline?from=2020-01-01&to=2020-01-02" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).events.length))")
check "GET /timeline outside range returns 0" "$TIMELINE_EMPTY" "0"

CURSOR_STATUS=$(auth -o /tmp/cursor.json -w "%{http_code}" -X PUT "$API_URL/functions/v1/sync/cursors/$CONNECTION_ID/steps" -d '{"cursor":"anchor-abc"}')
check "PUT /sync/cursors/:connection/:type -> 200" "$CURSOR_STATUS" "200"
check "cursor value round-trips" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/cursor.json')).cursor)")" "anchor-abc"

CURSOR_LIST_COUNT=$(auth -s "$API_URL/functions/v1/sync/cursors" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).length))")
check "GET /sync/cursors lists 1 cursor" "$CURSOR_LIST_COUNT" "1"

echo
echo "== B2: consent + privacy =="

CONSENT_GET=$(auth -s "$API_URL/functions/v1/consent")
check "GET /consent has default privacy_settings" \
  "$(echo "$CONSENT_GET" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).privacy_settings.hidden_categories.length))")" "0"
check "connecting apple_health (B1) auto-granted consent" \
  "$(echo "$CONSENT_GET" | node -e "process.stdin.on('data',d=>{const r=JSON.parse(d).consent_records;console.log(r.some(x=>x.source==='apple_health'&&x.scope==='read'&&x.granted))})")" "true"

# Hide 'activity', ingest a fresh day's steps, confirm it never reaches
# daily_scores — enforced in recompute_scores(), not just the API (§9).
PATCH_HIDE=$(auth -o /dev/null -w "%{http_code}" -X PATCH "$API_URL/functions/v1/consent/settings" -d '{"hidden_categories":["activity"]}')
check "PATCH /consent/settings -> 200" "$PATCH_HIDE" "200"

# Deliberately far from every other section's test dates (2026-06-19 to
# ~today) so it never enters another section's 14-day trailing baseline
# window (recompute_scores looks back 13 days from whatever date it's given
# — sharing a window with B3's steps event would shift B3's baseline off
# its expected default, since count>=3 flips scoring from defaults to a
# real, skewed baseline).
HIDE_DAY_UUID="33333333-3333-3333-3333-333333333333"
HIDE_INGEST_BODY=$(cat <<JSON
{"events":[{"source":"apple_health","type_identifier":"HKQuantityTypeIdentifierStepCount","uuid":"$HIDE_DAY_UUID","start_date":"2026-01-01T12:00:00Z","timezone":"America/New_York","value":5000,"unit":"count"}]}
JSON
)
auth -o /dev/null -X POST "$API_URL/functions/v1/ingest/events" -d "$HIDE_INGEST_BODY"
HIDDEN_ROW_COUNT=$(psql "$DB_URL" -tAc "select count(*) from public.daily_scores where user_id='$USER_ID' and local_date='2026-01-01' and category='activity';")
check "hidden category never reaches daily_scores" "$HIDDEN_ROW_COUNT" "0"

# Un-hide and re-ingest the same (idempotent) event: recompute should now
# score it, proving the exclusion is live per-recompute, not a one-time flag.
auth -o /dev/null -X PATCH "$API_URL/functions/v1/consent/settings" -d '{"hidden_categories":[]}'
auth -o /dev/null -X POST "$API_URL/functions/v1/ingest/events" -d "$HIDE_INGEST_BODY"
UNHIDDEN_ROW_COUNT=$(psql "$DB_URL" -tAc "select count(*) from public.daily_scores where user_id='$USER_ID' and local_date='2026-01-01' and category='activity';")
check "un-hiding lets the category score on next recompute" "$UNHIDDEN_ROW_COUNT" "1"

# Whole-source revoke via the dedicated endpoint.
auth -o /dev/null -X POST "$API_URL/functions/v1/connections/screen_time" >/dev/null
REVOKE_STATUS=$(auth -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/consent/screen_time/revoke" -d '{}')
check "POST /consent/:source/revoke -> 204" "$REVOKE_STATUS" "204"
SCREEN_TIME_STATUS=$(psql "$DB_URL" -tAc "select status from public.source_connections where user_id='$USER_ID' and source='screen_time';")
check "revoke_consent flips source_connections to revoked" "$SCREEN_TIME_STATUS" "revoked"
SCREEN_TIME_CONSENT_REVOKED=$(psql "$DB_URL" -tAc "select revoked_at is not null from public.consent_records where user_id='$USER_ID' and source='screen_time' order by granted_at desc limit 1;")
check "revoke_consent sets revoked_at on the consent record" "$SCREEN_TIME_CONSENT_REVOKED" "t"

# DELETE /connections/:source goes through the same revoke_consent path.
auth -o /dev/null -X POST "$API_URL/functions/v1/connections/manual" >/dev/null
DISCONNECT_STATUS=$(auth -o /tmp/disconnect.json -w "%{http_code}" -X DELETE "$API_URL/functions/v1/connections/manual")
check "DELETE /connections/manual -> 200" "$DISCONNECT_STATUS" "200"
check "DELETE /connections/manual returns revoked status" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/disconnect.json')).status)")" "revoked"
MANUAL_CONSENT_REVOKED=$(psql "$DB_URL" -tAc "select revoked_at is not null from public.consent_records where user_id='$USER_ID' and source='manual' order by granted_at desc limit 1;")
check "DELETE /connections also revokes its consent record" "$MANUAL_CONSENT_REVOKED" "t"

rm -f /tmp/disconnect.json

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
echo "== Personal weekly recap (never gated behind a circle) =="

# Real "today" data (the B3 rows above are fixed at 2026-07-02 and may not
# fall in the actual current week) so weeks_ago=0 has something to sum.
RECAP_TODAY_UTC=$(date -u +%Y-%m-%d)
auth -o /dev/null -X POST "$API_URL/functions/v1/ingest/events" -d "{\"events\":[
  {\"source\":\"apple_health\",\"type_identifier\":\"HKQuantityTypeIdentifierStepCount\",\"uuid\":\"recap-steps-$$\",\"start_date\":\"${RECAP_TODAY_UTC}T09:00:00Z\",\"value\":9000,\"unit\":\"count\",\"timezone\":\"UTC\"}]}"

auth -s "$API_URL/functions/v1/me/recap" > /tmp/recap_no_circle.json
recap_field() { node -e "
  const r = JSON.parse(require('fs').readFileSync('/tmp/recap_no_circle.json'));
  console.log($1);
"; }
check "GET /me/recap (no circle) -> aura_total > 0" "$(recap_field "r.me.aura_total > 0")" "true"
check "GET /me/recap (no circle) -> rank is null" "$(recap_field "r.me.rank")" "null"
check "GET /me/recap (no circle) -> streak_days >= 1" "$(recap_field "r.me.streak_days >= 1")" "true"
check "GET /me/recap weeks_ago echoes back" "$(recap_field "r.weeks_ago")" "0"

PRIOR_WEEK_STATUS=$(auth -o /tmp/recap_prior.json -w "%{http_code}" "$API_URL/functions/v1/me/recap?weeks_ago=1")
check "GET /me/recap?weeks_ago=1 -> 200" "$PRIOR_WEEK_STATUS" "200"
check "GET /me/recap?weeks_ago=1 decrements week_number" "$(node -e "
  const cur = JSON.parse(require('fs').readFileSync('/tmp/recap_no_circle.json')).week_number;
  const prior = JSON.parse(require('fs').readFileSync('/tmp/recap_prior.json')).week_number;
  console.log(prior === cur - 1 || (cur === 1 && prior > 1));
")" "true"

echo
echo "== B4: invites + friends + challenges =="

# Rival user B.
B_EMAIL="smoketest-b-$$@example.com"
B_CREATE=$(curl -sS -X POST "$API_URL/auth/v1/admin/users" \
  -H "Authorization: Bearer $SERVICE_ROLE_KEY" -H "apikey: $SERVICE_ROLE_KEY" -H "Content-Type: application/json" \
  -d "{\"email\":\"$B_EMAIL\",\"password\":\"testpass123!\",\"email_confirm\":true,\"user_metadata\":{\"given_name\":\"Jordan\",\"family_name\":\"Reyes\"}}")
B_USER_ID=$(echo "$B_CREATE" | node -e "process.stdin.on('data',d=>{try{console.log(JSON.parse(d).id)}catch(e){}})")
B_TOKEN=$(curl -sS -X POST "$API_URL/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d "{\"email\":\"$B_EMAIL\",\"password\":\"testpass123!\"}" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).access_token))")
authb() { curl -sS -H "apikey: $ANON_KEY" -H "Authorization: Bearer $B_TOKEN" -H "Content-Type: application/json" "$@"; }

INVITE_STATUS=$(auth -o /tmp/b4_invite.json -w "%{http_code}" -X POST "$API_URL/functions/v1/invites" -d '{"type":"duel"}')
check "POST /invites -> 201" "$INVITE_STATUS" "201"
INVITE_CODE=$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b4_invite.json')).code)")

# Unauth preview: apikey only, NO bearer — redacted inviter fields.
PREVIEW=$(curl -sS "$API_URL/functions/v1/invites/$INVITE_CODE" -H "apikey: $ANON_KEY")
check "unauth GET /invites/:code shows inviter" "$(echo "$PREVIEW" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).inviter.display_name))")" "Sidd Rout"
check "preview is redacted (no inviter id)" "$(echo "$PREVIEW" | node -e "process.stdin.on('data',d=>{const p=JSON.parse(d);console.log(Boolean(p.inviter.id || p.inviter_id))})")" "false"
BOGUS_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" "$API_URL/functions/v1/invites/nope1234" -H "apikey: $ANON_KEY")
check "preview of bogus code -> 404" "$BOGUS_STATUS" "404"

REDEEM_STATUS=$(authb -o /tmp/b4_redeem.json -w "%{http_code}" -X POST "$API_URL/functions/v1/invites/$INVITE_CODE/redeem")
check "POST redeem -> 200, challenge active" "$REDEEM_STATUS/$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b4_redeem.json')).challenge.status)")" "200/active"
CHALLENGE_ID=$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b4_redeem.json')).challenge.id)")

REDEEM_AGAIN=$(authb -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/invites/$INVITE_CODE/redeem")
check "second redeem -> 409" "$REDEEM_AGAIN" "409"

auth -o /tmp/b4_invite2.json -X POST "$API_URL/functions/v1/invites" -d '{"type":"duel"}'
SELF_CODE=$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b4_invite2.json')).code)")
SELF_STATUS=$(auth -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/invites/$SELF_CODE/redeem")
check "self-redeem -> 400" "$SELF_STATUS" "400"

FRIENDS_A=$(auth -s "$API_URL/functions/v1/friends" | node -e "process.stdin.on('data',d=>{const f=JSON.parse(d);console.log(f.length+'/'+f[0].status+'/'+f[0].friend.display_name)})")
check "GET /friends (A) shows accepted Jordan" "$FRIENDS_A" "1/accepted/Jordan Reyes"

# B ingests steps TODAY (dynamic date) -> matchup points appear for B.
TODAY_UTC=$(date -u +%Y-%m-%d)
authb -o /dev/null -X POST "$API_URL/functions/v1/ingest/events" -d "{\"events\":[
  {\"source\":\"apple_health\",\"type_identifier\":\"HKQuantityTypeIdentifierStepCount\",\"uuid\":\"b4-steps-$$\",\"start_date\":\"${TODAY_UTC}T10:00:00Z\",\"value\":12000,\"unit\":\"count\",\"timezone\":\"UTC\"}]}"

auth -s "$API_URL/functions/v1/challenges?status=active" > /tmp/b4_list.json
check "GET /challenges?status=active lists the duel" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b4_list.json')).length)")" "1"
check "enrichment has both profiles" "$(node -e "const c=JSON.parse(require('fs').readFileSync('/tmp/b4_list.json'))[0];console.log(c.a.display_name+'/'+c.b.display_name)")" "Sidd Rout/Jordan Reyes"
check "B's ingested day mirrors into matchup points" "$(node -e "const c=JSON.parse(require('fs').readFileSync('/tmp/b4_list.json'))[0];console.log(c.totals.b > 0)")" "true"
check "today[] covers all 5 categories" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b4_list.json'))[0].today.length)")" "5"

auth -s "$API_URL/functions/v1/challenges/$CHALLENGE_ID" > /tmp/b4_detail.json
check "GET /challenges/:id has a series entry for today" "$(node -e "const d=JSON.parse(require('fs').readFileSync('/tmp/b4_detail.json'));console.log(d.series.some(s=>s.local_date==='$TODAY_UTC'))")" "true"
check "GET /challenges/:id series gap = a_cumulative - b_cumulative" "$(node -e "const d=JSON.parse(require('fs').readFileSync('/tmp/b4_detail.json'));const s=d.series.find(x=>x.local_date==='$TODAY_UTC');console.log(s.gap === s.a_cumulative - s.b_cumulative)")" "true"

# RLS: a third party must not see the challenge or its points.
C_EMAIL="smoketest-c-$$@example.com"
curl -sS -o /dev/null -X POST "$API_URL/auth/v1/admin/users" \
  -H "Authorization: Bearer $SERVICE_ROLE_KEY" -H "apikey: $SERVICE_ROLE_KEY" -H "Content-Type: application/json" \
  -d "{\"email\":\"$C_EMAIL\",\"password\":\"testpass123!\",\"email_confirm\":true}"
C_TOKEN=$(curl -sS -X POST "$API_URL/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d "{\"email\":\"$C_EMAIL\",\"password\":\"testpass123!\"}" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).access_token))")
C_SEES=$(curl -sS "$API_URL/functions/v1/challenges" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $C_TOKEN" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).length))")
check "third party sees no challenges (RLS)" "$C_SEES" "0"

# Settlement: expected winner = whoever leads now; shift ends_at into the
# past and any read settles it atomically.
EXPECTED_WINNER=$(node -e "
const c = JSON.parse(require('fs').readFileSync('/tmp/b4_list.json'))[0]
console.log(c.totals.a > c.totals.b ? c.a.id : c.totals.b > c.totals.a ? c.b.id : 'null')")
psql "$DB_URL" -tAc "update public.challenges set ends_at = now() - interval '1 hour' where id='$CHALLENGE_ID';" >/dev/null
auth -s "$API_URL/functions/v1/challenges/$CHALLENGE_ID" > /tmp/b4_settled.json
check "expired active settles to completed on read" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b4_settled.json')).status)")" "completed"
check "winner frozen to points leader" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b4_settled.json')).winner_id ?? 'null')")" "$EXPECTED_WINNER"

REMATCH_STATUS=$(auth -o /tmp/b4_rematch.json -w "%{http_code}" -X POST "$API_URL/functions/v1/challenges/$CHALLENGE_ID/rematch")
check "rematch -> 201 new active challenge" "$REMATCH_STATUS/$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b4_rematch.json')).status)")" "201/active"

echo
echo "== B5: leagues + standings + trophies + recap =="

LEAGUE_STATUS=$(auth -o /tmp/b5_league.json -w "%{http_code}" -X POST "$API_URL/functions/v1/leagues" -d '{"name":"Smoke League"}')
check "POST /leagues -> 201 with opening season" "$LEAGUE_STATUS/$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b5_league.json')).season.status)")" "201/active"
LEAGUE_ID=$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b5_league.json')).id)")
SEASON_ID=$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b5_league.json')).season.id)")

JOIN_STATUS=$(authb -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/leagues/$LEAGUE_ID/join")
check "POST /leagues/:id/join -> 201" "$JOIN_STATUS" "201"
JOIN_AGAIN=$(authb -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/leagues/$LEAGUE_ID/join")
check "joining twice -> 409" "$JOIN_AGAIN" "409"

# Non-member visibility: C (still alive here) must get 404s.
C_STANDINGS=$(curl -sS -o /dev/null -w "%{http_code}" "$API_URL/functions/v1/leagues/$LEAGUE_ID/standings" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $C_TOKEN")
check "non-member standings -> 404 (RLS)" "$C_STANDINGS" "404"

auth -s "$API_URL/functions/v1/leagues/$LEAGUE_ID/standings" > /tmp/b5_standings.json
standings_field() { node -e "
  const s = JSON.parse(require('fs').readFileSync('/tmp/b5_standings.json'));
  console.log($1);
"; }
check "standings list both members" "$(standings_field "s.this_week.length")" "2"
check "ranks are 1,2" "$(standings_field "s.this_week.map(r=>r.rank).join(',')")" "1,2"
check "exactly one row is_me" "$(standings_field "s.this_week.filter(r=>r.is_me).length")" "1"
check "B has weekly points (today's steps in window)" "$(standings_field "s.this_week.find(r=>r.user.display_name==='Jordan Reyes').points > 0")" "true"
check "all_time present for both" "$(standings_field "s.all_time.length")" "2"

MY_STANDINGS_RANK=$(standings_field "s.this_week.find(r=>r.is_me).rank")
LIST_LEAGUES=$(auth -s "$API_URL/functions/v1/leagues")
league_field() { echo "$LIST_LEAGUES" | node -e "process.stdin.on('data',d=>{const l=JSON.parse(d).find(x=>x.id==='$LEAGUE_ID');console.log($1)})"; }
check "GET /leagues includes the smoke league" "$(league_field 'Boolean(l)')" "true"
check "GET /leagues me.rank matches standings" "$(league_field 'l.me.rank')" "$MY_STANDINGS_RANK"
check "GET /leagues member_avatars has both members" "$(league_field 'l.member_avatars.length')" "2"

# Now that A is in a circle, the personal recap's rank becomes available —
# but it must still be present-but-optional, never a requirement to view it.
auth -s "$API_URL/functions/v1/me/recap" > /tmp/recap_with_circle.json
check "GET /me/recap (in a circle) -> rank matches standings" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/recap_with_circle.json')).me.rank)")" "$MY_STANDINGS_RANK"
check "GET /me/recap (in a circle) -> league_name populated" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/recap_with_circle.json')).me.league_name)")" "Smoke League"

RECAP_STATUS=$(auth -o /tmp/b5_recap.json -w "%{http_code}" "$API_URL/functions/v1/seasons/$SEASON_ID/recap")
check "GET /seasons/:id/recap -> 200 with rank" "$RECAP_STATUS/$(node -e "const r=JSON.parse(require('fs').readFileSync('/tmp/b5_recap.json'));console.log(r.me.rank !== null)")" "200/true"

# Trophies: the B4 settlement produced a winner — they must hold duel_winner.
WINNER_ID=$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/b4_settled.json')).winner_id ?? '')")
if [ -n "$WINNER_ID" ]; then
  WINNER_TOKEN=$([ "$WINNER_ID" = "$USER_ID" ] && echo "$ACCESS_TOKEN" || echo "$B_TOKEN")
  HAS_TROPHY=$(curl -sS "$API_URL/functions/v1/me/trophies" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $WINNER_TOKEN" \
    | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).earned.some(t=>t.kind==='duel_winner')))")
  check "settlement winner holds duel_winner trophy" "$HAS_TROPHY" "true"
fi

STATS_KEYS=$(auth -s "$API_URL/functions/v1/me/stats" | node -e "process.stdin.on('data',d=>console.log(Object.keys(JSON.parse(d)).sort().join(',')))")
check "GET /me/stats shape" "$STATS_KEYS" "duels_won,sources_active,streak,trophies_count,trophy_catalog_size"

echo
echo "== Stage1: Arena/People (search, suggested rivals, friend accept/decline) =="

authc() { curl -sS -H "apikey: $ANON_KEY" -H "Authorization: Bearer $C_TOKEN" -H "Content-Type: application/json" "$@"; }
C_USER_ID=$(authc -s "$API_URL/functions/v1/me" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).id))")

SEARCH_STATUS=$(auth -o /tmp/search.json -w "%{http_code}" -G "$API_URL/functions/v1/users/search" --data-urlencode "q=Jordan")
check "GET /users/search -> 200" "$SEARCH_STATUS" "200"
check "GET /users/search finds Jordan by display name" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/search.json')).some(u=>u.display_name==='Jordan Reyes'))")" "true"
check "GET /users/search excludes the caller" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/search.json')).some(u=>u.id==='$USER_ID'))")" "false"
EMPTY_SEARCH=$(auth -s -G "$API_URL/functions/v1/users/search" --data-urlencode "q=")
check "GET /users/search with empty q -> []" "$EMPTY_SEARCH" "[]"

RIVALS_STATUS=$(auth -o /tmp/rivals.json -w "%{http_code}" "$API_URL/functions/v1/rivals/suggested")
check "GET /rivals/suggested -> 200" "$RIVALS_STATUS" "200"
# A and B are mid-rematch (an active duel, from the B4 rematch test) — a
# "friends-not-currently-dueling" rail must exclude a live opponent even
# though they're an accepted friend and a mutual league member.
check "GET /rivals/suggested excludes a currently-dueling opponent" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/rivals.json')).some(r=>r.user.display_name==='Jordan Reyes'))")" "false"
check "GET /rivals/suggested never suggests the caller" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/rivals.json')).some(r=>r.user.id==='$USER_ID'))")" "false"

# A -> C friend request; C accepts.
FRIEND_REQ_STATUS=$(auth -o /tmp/friend_req.json -w "%{http_code}" -X POST "$API_URL/functions/v1/friends" -d "{\"user_id\":\"$C_USER_ID\"}")
check "POST /friends (A -> C) -> 201" "$FRIEND_REQ_STATUS" "201"
FRIEND_REQ_ID=$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/friend_req.json')).id)")

C_FRIENDS_BEFORE=$(authc -s "$API_URL/functions/v1/friends" | node -e "process.stdin.on('data',d=>{const f=JSON.parse(d).find(x=>x.id==='$FRIEND_REQ_ID');console.log(f.status+'/'+f.direction)})")
check "C sees the request as pending/incoming" "$C_FRIENDS_BEFORE" "pending/incoming"

ACCEPT_BY_A_STATUS=$(auth -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/friends/$FRIEND_REQ_ID/accept")
check "requester cannot accept their own outbound request -> 409" "$ACCEPT_BY_A_STATUS" "409"

ACCEPT_STATUS=$(authc -o /tmp/friend_accept.json -w "%{http_code}" -X POST "$API_URL/functions/v1/friends/$FRIEND_REQ_ID/accept")
check "POST /friends/:id/accept (recipient) -> 200, accepted" "$ACCEPT_STATUS/$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/friend_accept.json')).status)")" "200/accepted"

# Now that C is an accepted (non-dueling) friend, they should surface as a
# suggested rival too.
auth -s "$API_URL/functions/v1/rivals/suggested" > /tmp/rivals2.json
check "GET /rivals/suggested surfaces a fresh accepted friend" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/rivals2.json')).some(r=>r.user.id==='$C_USER_ID'))")" "true"

# Fresh pair (D, E) for the decline path — A/C are now already 'accepted'.
D_EMAIL="smoketest-d-$$@example.com"
D_CREATE=$(curl -sS -X POST "$API_URL/auth/v1/admin/users" \
  -H "Authorization: Bearer $SERVICE_ROLE_KEY" -H "apikey: $SERVICE_ROLE_KEY" -H "Content-Type: application/json" \
  -d "{\"email\":\"$D_EMAIL\",\"password\":\"testpass123!\",\"email_confirm\":true}")
D_USER_ID=$(echo "$D_CREATE" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).id))")
D_TOKEN=$(curl -sS -X POST "$API_URL/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d "{\"email\":\"$D_EMAIL\",\"password\":\"testpass123!\"}" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).access_token))")
authd() { curl -sS -H "apikey: $ANON_KEY" -H "Authorization: Bearer $D_TOKEN" -H "Content-Type: application/json" "$@"; }

DECLINE_REQ_STATUS=$(authc -o /tmp/decline_req.json -w "%{http_code}" -X POST "$API_URL/functions/v1/friends" -d "{\"user_id\":\"$D_USER_ID\"}")
check "POST /friends (C -> D) -> 201" "$DECLINE_REQ_STATUS" "201"
DECLINE_REQ_ID=$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/decline_req.json')).id)")

DECLINE_STATUS=$(authd -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/friends/$DECLINE_REQ_ID/decline")
check "POST /friends/:id/decline (recipient) -> 204" "$DECLINE_STATUS" "204"
D_FRIENDS_AFTER=$(authd -s "$API_URL/functions/v1/friends" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).length))")
check "declined request is removed, not just hidden" "$D_FRIENDS_AFTER" "0"

curl -sS -o /dev/null -X DELETE "$API_URL/functions/v1/me" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $D_TOKEN"

echo
echo "== Stage2: Pulse feed (posts, reactions, RLS, forgery, abuse) =="

# A (friends with both B and C at this point) posts a text moment.
POST_STATUS=$(auth -o /tmp/pulse_post.json -w "%{http_code}" -X POST "$API_URL/functions/v1/pulse" -d '{"kind":"text","body":"Feeling great today"}')
check "POST /pulse (text) -> 201" "$POST_STATUS" "201"
PULSE_POST_ID=$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/pulse_post.json')).id)")

check "GET /pulse (B, a friend) sees A's post" "$(authb -s "$API_URL/functions/v1/pulse" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).items.some(p=>p.id==='$PULSE_POST_ID')))")" "true"

# A fresh stranger (no friend edge to A at all) must not see it.
E_EMAIL="smoketest-e-$$@example.com"
E_CREATE=$(curl -sS -X POST "$API_URL/auth/v1/admin/users" \
  -H "Authorization: Bearer $SERVICE_ROLE_KEY" -H "apikey: $SERVICE_ROLE_KEY" -H "Content-Type: application/json" \
  -d "{\"email\":\"$E_EMAIL\",\"password\":\"testpass123!\",\"email_confirm\":true}")
E_USER_ID=$(echo "$E_CREATE" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).id))")
E_TOKEN=$(curl -sS -X POST "$API_URL/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d "{\"email\":\"$E_EMAIL\",\"password\":\"testpass123!\"}" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).access_token))")
authe() { curl -sS -H "apikey: $ANON_KEY" -H "Authorization: Bearer $E_TOKEN" -H "Content-Type: application/json" "$@"; }
check "GET /pulse (stranger) does not see A's post" "$(authe -s "$API_URL/functions/v1/pulse" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).items.some(p=>p.id==='$PULSE_POST_ID')))")" "false"

REACT_STATUS=$(authb -o /tmp/pulse_react.json -w "%{http_code}" -X POST "$API_URL/functions/v1/pulse/$PULSE_POST_ID/reactions" -d '{"kind":"fire"}')
check "POST /pulse/:id/reactions (B, fire) -> 201" "$REACT_STATUS/$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/pulse_react.json')).reactions.fire)")" "201/1"
REACT_AGAIN_STATUS=$(authb -o /tmp/pulse_react2.json -w "%{http_code}" -X POST "$API_URL/functions/v1/pulse/$PULSE_POST_ID/reactions" -d '{"kind":"fire"}')
check "re-reacting the same kind is idempotent (still 1)" "$REACT_AGAIN_STATUS/$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/pulse_react2.json')).reactions.fire)")" "201/1"

check "GET /pulse/:id reacted_by lists B" "$(auth -s "$API_URL/functions/v1/pulse/$PULSE_POST_ID" | node -e "process.stdin.on('data',d=>{const p=JSON.parse(d);console.log(p.reacted_by.some(r=>r.kind==='fire'))})")" "true"
check "reaction enqueued a push to the author" "$(psql "$DB_URL" -tAc "select count(*) from public.push_outbox where user_id='$USER_ID' and body like '%reacted%';")" "1"

UNREACT_STATUS=$(authb -o /dev/null -w "%{http_code}" -X DELETE "$API_URL/functions/v1/pulse/$PULSE_POST_ID/reactions/fire")
check "DELETE /pulse/:id/reactions/:kind -> 200" "$UNREACT_STATUS" "200"
check "unreact removes the count" "$(auth -s "$API_URL/functions/v1/pulse/$PULSE_POST_ID" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).reactions.fire ?? 0))")" "0"

REPORT_STATUS=$(authb -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/pulse/$PULSE_POST_ID/report" -d '{"reason":"spam"}')
check "POST /pulse/:id/report -> 201" "$REPORT_STATUS" "201"
REPORT_AGAIN_STATUS=$(authb -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/pulse/$PULSE_POST_ID/report" -d '{"reason":"spam"}')
check "reporting twice -> 409" "$REPORT_AGAIN_STATUS" "409"

# Forgery: a client-inserted origin='auto' row must be rejected by RLS
# (posts insert check requires origin='user'), same test shape as the
# existing aura_scores forgery check.
FORGE_RESULT=$(psql "$DB_URL" -c "set role authenticated; set request.jwt.claims = '{\"sub\":\"$USER_ID\"}'; insert into public.posts (author_id, kind, snapshot, origin) values ('$USER_ID','text','{}','auto');" 2>&1 || true)
check "client cannot forge an origin='auto' post" "$(echo "$FORGE_RESULT" | grep -c 'row-level security')" "1"

# Blocking hides posts (and reactions) both directions (§6.6) — C posts,
# A can see it while friended; after A blocks C, neither sees the other's.
authc -o /tmp/c_post.json -X POST "$API_URL/functions/v1/pulse" -d '{"kind":"text","body":"C says hi"}'
C_POST_ID=$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/c_post.json')).id)")
check "A sees C's post before blocking" "$(auth -s "$API_URL/functions/v1/pulse" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).items.some(p=>p.id==='$C_POST_ID')))")" "true"

auth -o /dev/null -X POST "$API_URL/functions/v1/friends/$FRIEND_REQ_ID/block"
check "A no longer sees C's post after blocking" "$(auth -s "$API_URL/functions/v1/pulse" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).items.some(p=>p.id==='$C_POST_ID')))")" "false"
check "C no longer sees A's post after blocking" "$(authc -s "$API_URL/functions/v1/pulse" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).items.some(p=>p.id==='$PULSE_POST_ID')))")" "false"

# Pagination: limit=1 with 2+ visible posts (A's own + B's/duel posts don't
# exist yet, but A has at least the text post plus whatever auto-posts have
# landed) must return a next_cursor, and following it must not repeat items.
PAGE1=$(auth -s "$API_URL/functions/v1/pulse?limit=1")
PAGE1_COUNT=$(echo "$PAGE1" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).items.length))")
if [ "$PAGE1_COUNT" = "1" ]; then
  NEXT_CURSOR=$(echo "$PAGE1" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).next_cursor ?? ''))")
  if [ -n "$NEXT_CURSOR" ]; then
    PAGE1_ID=$(echo "$PAGE1" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).items[0].id))")
    PAGE2_HAS_SAME=$(auth -s -G "$API_URL/functions/v1/pulse" --data-urlencode "limit=1" --data-urlencode "cursor=$NEXT_CURSOR" \
      | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).items.some(p=>p.id==='$PAGE1_ID')))")
    check "keyset pagination does not repeat the same item" "$PAGE2_HAS_SAME" "false"
  fi
fi

# Rate limit: check_rate_limit itself, exercised directly (3rd call over a
# limit of 2 must deny) — the same primitive POST /pulse and reactions use.
RATE_CHECK=$(psql "$DB_URL" -tAc "
  set role authenticated; set request.jwt.claims = '{\"sub\":\"$USER_ID\"}';
  select public.check_rate_limit('smoke_test_action', 2, interval '1 minute');
  select public.check_rate_limit('smoke_test_action', 2, interval '1 minute');
  select public.check_rate_limit('smoke_test_action', 2, interval '1 minute');
" | grep -E '^[tf]$' | tr -d '\n')
check "check_rate_limit allows N, denies N+1" "$RATE_CHECK" "ttf"

curl -sS -o /dev/null -X DELETE "$API_URL/functions/v1/me" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $E_TOKEN"

# Clean up B and C accounts (A is deleted in the final section).
curl -sS -o /dev/null -X DELETE "$API_URL/functions/v1/me" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $B_TOKEN"
curl -sS -o /dev/null -X DELETE "$API_URL/functions/v1/me" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $C_TOKEN"
B_REMAINS=$(psql "$DB_URL" -tAc "select count(*) from public.users where id='$B_USER_ID';")
check "rival DELETE /me cascades" "$B_REMAINS" "0"

echo
echo "== B6: notifications + realtime =="

DEVICE_TOKEN="test-device-token-$$"
REGISTER_STATUS=$(auth -o /tmp/device.json -w "%{http_code}" -X POST "$API_URL/functions/v1/devices" -d "{\"token\":\"$DEVICE_TOKEN\"}")
check "POST /devices -> 201" "$REGISTER_STATUS" "201"
check "registered token matches" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/device.json')).token)")" "$DEVICE_TOKEN"

# Re-registering the same token (e.g. app relaunch) must not duplicate the row.
auth -o /dev/null -X POST "$API_URL/functions/v1/devices" -d "{\"token\":\"$DEVICE_TOKEN\"}" >/dev/null
DEVICE_ROW_COUNT=$(psql "$DB_URL" -tAc "select count(*) from public.device_tokens where token='$DEVICE_TOKEN';")
check "re-registering the same token does not duplicate" "$DEVICE_ROW_COUNT" "1"

# The B4 settlement earlier in this run should have enqueued (and, since
# GET /challenges drains inline, already sent) a push to this user.
DUEL_PUSH_COUNT=$(psql "$DB_URL" -tAc "select count(*) from public.push_outbox where user_id='$USER_ID' and body ilike '%duel%';")
check "settlement enqueued a duel-result push" "$DUEL_PUSH_COUNT" "1"
DUEL_PUSH_SENT=$(psql "$DB_URL" -tAc "select count(*) from public.push_outbox where user_id='$USER_ID' and body ilike '%duel%' and sent_at is not null;")
check "GET /challenges drained it inline (sent_at set)" "$DUEL_PUSH_SENT" "1"

DEREGISTER_STATUS=$(auth -o /dev/null -w "%{http_code}" -X DELETE "$API_URL/functions/v1/devices" -d "{\"token\":\"$DEVICE_TOKEN\"}")
check "DELETE /devices -> 204" "$DEREGISTER_STATUS" "204"
DEVICE_ROW_COUNT_AFTER=$(psql "$DB_URL" -tAc "select count(*) from public.device_tokens where token='$DEVICE_TOKEN';")
check "DELETE /devices removes the row" "$DEVICE_ROW_COUNT_AFTER" "0"

REALTIME_TABLE_COUNT=$(psql "$DB_URL" -tAc "select count(*) from pg_publication_tables where pubname='supabase_realtime' and tablename in ('aura_scores','matchup_scores','standings','challenges');")
check "4 scoring/social tables added to supabase_realtime" "$REALTIME_TABLE_COUNT" "4"

rm -f /tmp/device.json

echo
echo "== B7: WHOOP OAuth + webhook =="
# No real WHOOP credentials in local dev — this section covers everything
# that doesn't require one: the start redirect's shape, state tamper
# rejection, and webhook signature verification (computed with the same
# WHOOP_CLIENT_SECRET the function reads, per WHOOP's documented HMAC
# scheme). It deliberately does NOT drive a real code exchange (that would
# make a live network call to WHOOP's servers from an offline-friendly test).

# Need a fresh authenticated user again — A was deleted in the B6 section's
# lead-up... no, A is still alive until the final cleanup section. Reuse it.
START_HEADERS=$(auth -sD - -o /dev/null "$API_URL/functions/v1/connections/whoop/oauth/start")
START_STATUS=$(echo "$START_HEADERS" | head -1 | tr -d '\r')
check "GET /connections/whoop/oauth/start -> 302" "$START_STATUS" "HTTP/1.1 302 Found"
LOCATION=$(echo "$START_HEADERS" | grep -i '^location:' | tr -d '\r' | cut -d' ' -f2-)
check "redirects to WHOOP's authorize endpoint" "$(node -e "console.log(new URL('$LOCATION').origin + new URL('$LOCATION').pathname)")" "https://api.prod.whoop.com/oauth/oauth2/auth"
STATE=$(node -e "console.log(new URL('$LOCATION').searchParams.get('state'))")
check "start URL carries a state param" "$([ -n "$STATE" ] && [ "$STATE" != "null" ] && echo yes)" "yes"

UNAUTH_START_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" "$API_URL/functions/v1/connections/whoop/oauth/start" -H "apikey: $ANON_KEY")
check "GET /connections/whoop/oauth/start unauthenticated -> 401" "$UNAUTH_START_STATUS" "401"

CALLBACK_MISSING_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" "$API_URL/functions/v1/connections/whoop/oauth/callback" -H "apikey: $ANON_KEY")
check "callback missing code/state -> 400" "$CALLBACK_MISSING_STATUS" "400"

TAMPERED_STATE="${STATE}tampered"
CALLBACK_TAMPERED_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" "$API_URL/functions/v1/connections/whoop/oauth/callback?code=whatever&state=$TAMPERED_STATE" -H "apikey: $ANON_KEY")
check "callback with tampered state -> 400" "$CALLBACK_TAMPERED_STATUS" "400"

WHOOP_SECRET=$(grep '^WHOOP_CLIENT_SECRET=' supabase/functions/.env | cut -d= -f2-)
WEBHOOK_TIMESTAMP=$(node -e "console.log(Date.now())")
WEBHOOK_BODY='{"user_id":999999999,"id":"test-resource-id","type":"workout.updated","trace_id":"smoke-test-trace"}'
WEBHOOK_SIGNATURE=$(node -e "
const crypto = require('crypto');
console.log(crypto.createHmac('sha256', process.argv[1]).update(process.argv[2] + process.argv[3]).digest('base64'));
" "$WHOOP_SECRET" "$WEBHOOK_TIMESTAMP" "$WEBHOOK_BODY")

WEBHOOK_VALID_STATUS=$(curl -sS -o /tmp/webhook.json -w "%{http_code}" -X POST "$API_URL/functions/v1/webhooks/whoop" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -H "X-WHOOP-Signature: $WEBHOOK_SIGNATURE" -H "X-WHOOP-Signature-Timestamp: $WEBHOOK_TIMESTAMP" \
  -d "$WEBHOOK_BODY")
check "webhook with valid signature -> 200" "$WEBHOOK_VALID_STATUS" "200"
check "webhook for unmapped WHOOP user acks without erroring" \
  "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/webhook.json')).skipped)")" "no_matching_connection"

WEBHOOK_BAD_SIG_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/webhooks/whoop" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -H "X-WHOOP-Signature: not-the-right-signature" -H "X-WHOOP-Signature-Timestamp: $WEBHOOK_TIMESTAMP" \
  -d "$WEBHOOK_BODY")
check "webhook with invalid signature -> 401" "$WEBHOOK_BAD_SIG_STATUS" "401"

WEBHOOK_NO_SIG_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/webhooks/whoop" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" -d "$WEBHOOK_BODY")
check "webhook with no signature header -> 401" "$WEBHOOK_NO_SIG_STATUS" "401"

rm -f /tmp/webhook.json

echo
echo "== B8: meal stub + screen time ingestion =="

echo -n "fake-jpeg-bytes" > /tmp/meal_photo.jpg
curl -sS -o /dev/null -X POST "$API_URL/storage/v1/object/meal-photos/$USER_ID/meal1.jpg" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN" -H "Content-Type: image/jpeg" --data-binary @/tmp/meal_photo.jpg

MEAL_STATUS=$(auth -o /tmp/meal1.json -w "%{http_code}" -X POST "$API_URL/functions/v1/meals" \
  -d "{\"photo_path\":\"$USER_ID/meal1.jpg\",\"text\":\"grilled chicken and rice\"}")
check "POST /meals with photo -> 201" "$MEAL_STATUS" "201"
check "retains photo_path (retain_meal_photos defaults true)" \
  "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/meal1.json')).photo_path)")" "$USER_ID/meal1.jpg"
check "analysis_status is 'stubbed'" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/meal1.json')).analysis_status)")" "stubbed"
check "estimate is the empty stub shape" \
  "$(node -e "const e=JSON.parse(require('fs').readFileSync('/tmp/meal1.json')).estimate;console.log(e.calories===null&&Array.isArray(e.labels)&&e.labels.length===0)")" "true"
MEAL1_ID=$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/meal1.json')).id)")

MEAL_EVENT_COUNT=$(psql "$DB_URL" -tAc "select count(*) from public.health_events where user_id='$USER_ID' and type='meal' and source_external_id='meal-$MEAL1_ID';")
check "meal feeds a health_events row" "$MEAL_EVENT_COUNT" "1"
MEAL_LOCAL_DATE=$(psql "$DB_URL" -tAc "select local_date from public.health_events where source_external_id='meal-$MEAL1_ID';")
DIET_SCORE_COUNT=$(psql "$DB_URL" -tAc "select count(*) from public.daily_scores where user_id='$USER_ID' and local_date='$MEAL_LOCAL_DATE' and category='diet';")
check "manual meal does not contribute to scoring" "$DIET_SCORE_COUNT" "0"

EMPTY_MEAL_STATUS=$(auth -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/meals" -d '{}')
check "POST /meals with neither photo nor text -> 400" "$EMPTY_MEAL_STATUS" "400"

FOREIGN_PATH_STATUS=$(auth -o /dev/null -w "%{http_code}" -X POST "$API_URL/functions/v1/meals" -d '{"text":"x","photo_path":"someone-else/x.jpg"}')
check "photo_path outside caller's folder -> 400" "$FOREIGN_PATH_STATUS" "400"

# Opt out of photo retention, then log a second meal with a photo — the
# response must not carry a photo_path, and the storage object must
# actually be gone (§9 data minimization), not just hidden.
auth -o /dev/null -X PATCH "$API_URL/functions/v1/consent/settings" -d '{"retain_meal_photos":false}'
curl -sS -o /dev/null -X POST "$API_URL/storage/v1/object/meal-photos/$USER_ID/meal2.jpg" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN" -H "Content-Type: image/jpeg" --data-binary @/tmp/meal_photo.jpg

MEAL2_STATUS=$(auth -o /tmp/meal2.json -w "%{http_code}" -X POST "$API_URL/functions/v1/meals" \
  -d "{\"photo_path\":\"$USER_ID/meal2.jpg\",\"text\":\"oatmeal\"}")
check "POST /meals (retain=false) -> 201" "$MEAL2_STATUS" "201"
check "photo_path stripped from the response" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/meal2.json')).photo_path)")" "null"
PHOTO_STILL_EXISTS_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" "$API_URL/storage/v1/object/meal-photos/$USER_ID/meal2.jpg" \
  -H "apikey: $ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN")
check "photo actually deleted from storage (not just hidden)" "$PHOTO_STILL_EXISTS_STATUS" "400"
auth -o /dev/null -X PATCH "$API_URL/functions/v1/consent/settings" -d '{"retain_meal_photos":true}'

MEALS_LIST_COUNT=$(auth -s "$API_URL/functions/v1/meals" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).length))")
check "GET /meals lists both logged meals" "$MEALS_LIST_COUNT" "2"

# ScreenTimeAdapter: a device-reported daily aggregate, no per-app data.
SCREEN_BODY='{"events":[{"source":"screen_time","start_at":"2025-12-01T05:00:00Z","end_at":"2025-12-02T05:00:00Z","total_minutes":187,"timezone":"America/New_York"}]}'
SCREEN_INGEST_STATUS=$(auth -o /tmp/screen_ingest.json -w "%{http_code}" -X POST "$API_URL/functions/v1/ingest/events" -d "$SCREEN_BODY")
check "screen_time aggregate ingest -> 200, ok" "$SCREEN_INGEST_STATUS/$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/screen_ingest.json')).succeeded)")" "200/1"
SCREEN_ROW=$(psql "$DB_URL" -tAc "select value || '|' || metadata::text from public.health_events where user_id='$USER_ID' and source='screen_time' and local_date='2025-12-01';")
check "screen_time value + empty metadata (no app names)" "$SCREEN_ROW" "187|{}"
SCREEN_SCORE_COUNT=$(psql "$DB_URL" -tAc "select count(*) from public.daily_scores where user_id='$USER_ID' and local_date='2025-12-01' and category='screen';")
check "screen_time aggregate contributes to scoring" "$SCREEN_SCORE_COUNT" "1"

NEGATIVE_SCREEN_BODY='{"events":[{"source":"screen_time","start_at":"2025-12-03T05:00:00Z","total_minutes":-5,"timezone":"America/New_York"}]}'
NEGATIVE_SCREEN_STATUS=$(auth -o /tmp/screen_neg.json -X POST "$API_URL/functions/v1/ingest/events" -d "$NEGATIVE_SCREEN_BODY")
check "negative total_minutes rejected by the adapter" "$(node -e "console.log(JSON.parse(require('fs').readFileSync('/tmp/screen_neg.json')).failed)")" "1"

rm -f /tmp/meal_photo.jpg /tmp/meal1.json /tmp/meal2.json /tmp/screen_ingest.json /tmp/screen_neg.json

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

REMAINING_CONSENT=$(psql "$DB_URL" -tAc "select (select count(*) from public.privacy_settings where user_id='$USER_ID') + (select count(*) from public.consent_records where user_id='$USER_ID');")
check "DELETE /me cascades consent + privacy rows" "$REMAINING_CONSENT" "0"

REMAINING_PUSH=$(psql "$DB_URL" -tAc "select (select count(*) from public.device_tokens where user_id='$USER_ID') + (select count(*) from public.push_outbox where user_id='$USER_ID');")
check "DELETE /me cascades device_tokens + push_outbox rows" "$REMAINING_PUSH" "0"

REMAINING_MEALS=$(psql "$DB_URL" -tAc "select count(*) from public.meals where user_id='$USER_ID';")
check "DELETE /me cascades meals rows" "$REMAINING_MEALS" "0"

REMAINING_PULSE=$(psql "$DB_URL" -tAc "select (select count(*) from public.posts where author_id='$USER_ID') + (select count(*) from public.reactions where user_id='$USER_ID') + (select count(*) from public.post_reports where reporter_id='$USER_ID');")
check "DELETE /me cascades posts, reactions, post_reports rows" "$REMAINING_PULSE" "0"

rm -f /tmp/me_get.json /tmp/me_patch.json /tmp/conn.json /tmp/ingest1.json /tmp/ingest2.json /tmp/cursor.json /tmp/b3_ingest.json /tmp/b3_scores.json /tmp/b4_invite.json /tmp/b4_invite2.json /tmp/b4_redeem.json /tmp/b4_list.json /tmp/b4_settled.json /tmp/b4_rematch.json /tmp/b5_league.json /tmp/b5_standings.json /tmp/b5_recap.json

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
