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

DELETE_STATUS=$(curl -sS -o /dev/null -w "%{http_code}" -X DELETE "$API_URL/functions/v1/me" -H "apikey: $ANON_KEY" -H "Authorization: Bearer $ACCESS_TOKEN")
check "DELETE /me -> 204" "$DELETE_STATUS" "204"

REMAINING=$(psql "$DB_URL" -tAc "select count(*) from public.users where id='$USER_ID';")
check "DELETE /me cascades public.users row" "$REMAINING" "0"

rm -f /tmp/me_get.json /tmp/me_patch.json

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
