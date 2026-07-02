#!/usr/bin/env bash
# Seeds the LOCAL stack with the iOS app's dev-login user plus a plausible
# trailing week of health events (all five score categories), so the app
# opens onto real scores instead of an empty world. Idempotent: fixed
# client/provider event ids make re-runs update in place.
#
#   ./scripts/seed-dev.sh [email] [password]
#
# Defaults match DevAuthService (dev@healthleague.local / devpass123!).
set -euo pipefail
cd "$(dirname "$0")/.."

EMAIL="${1:-dev@healthleague.local}"
PASSWORD="${2:-devpass123!}"

API_URL="http://127.0.0.1:54321"
STATUS_JSON=$(npx --yes supabase status -o json 2>/dev/null)
ANON_KEY=$(echo "$STATUS_JSON" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).ANON_KEY))")
SERVICE_ROLE_KEY=$(echo "$STATUS_JSON" | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).SERVICE_ROLE_KEY))")

# Create the user if needed (fires handle_new_user, same as any sign-in path).
curl -sS -o /dev/null -X POST "$API_URL/auth/v1/admin/users" \
  -H "Authorization: Bearer $SERVICE_ROLE_KEY" -H "apikey: $SERVICE_ROLE_KEY" -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\",\"email_confirm\":true,\"user_metadata\":{\"given_name\":\"Dev\",\"family_name\":\"User\"}}" || true

TOKEN=$(curl -sS -X POST "$API_URL/auth/v1/token?grant_type=password" \
  -H "apikey: $ANON_KEY" -H "Content-Type: application/json" \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\"}" \
  | node -e "process.stdin.on('data',d=>console.log(JSON.parse(d).access_token))")
[ -n "$TOKEN" ] || { echo "FAIL: could not sign in $EMAIL"; exit 1; }

auth() { curl -sS -H "apikey: $ANON_KEY" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" "$@"; }

auth -o /dev/null -X POST "$API_URL/functions/v1/connections/apple_health"
auth -o /dev/null -X POST "$API_URL/functions/v1/connections/manual"

# Seven days of deterministic, gently varying events in the machine's
# timezone (what the simulator uses too).
node -e '
const tz = Intl.DateTimeFormat().resolvedOptions().timeZone
const events = []
const pad = (n) => String(n).padStart(2, "0")

// Local wall-clock time -> Date, via the ISO offset for that day.
const offset = (d) => {
  const mins = -d.getTimezoneOffset()
  const sign = mins >= 0 ? "+" : "-"
  const abs = Math.abs(mins)
  return `${sign}${pad(Math.floor(abs / 60))}:${pad(abs % 60)}`
}
const at = (daysAgo, h, m) => {
  const d = new Date()
  d.setDate(d.getDate() - daysAgo)
  const iso = `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(h)}:${pad(m)}:00${offset(d)}`
  return { iso, key: `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}` }
}
const shift = (isoWithOffset, minutes) =>
  new Date(new Date(isoWithOffset).getTime() + minutes * 60000).toISOString()

for (let day = 6; day >= 0; day--) {
  const wobble = Math.sin(day * 1.7) // deterministic day-to-day variation
  const key = at(day, 12, 0).key

  // Sleep: ~7h15m ± 45m across three stages, ending this morning.
  const sleepTotal = Math.round((7.25 + 0.75 * wobble) * 3600)
  const bed = at(day, 23, 5) // 23:05 the previous night...
  const bedStart = shift(at(day + 1, 23, 5).iso, 0) // ...i.e. day+1 ago at 23:05
  const stages = [
    ["asleepCore", 0.45], ["asleepDeep", 0.25], ["asleepREM", 0.30],
  ]
  let cursor = bedStart
  for (const [stage, share] of stages) {
    const dur = Math.round(sleepTotal * share)
    events.push({
      source: "apple_health", type_identifier: "HKCategoryTypeIdentifierSleepAnalysis",
      uuid: `seed-sleep-${key}-${stage}`, start_date: cursor,
      end_date: shift(cursor, dur / 60), value: dur, unit: "s",
      timezone: tz, metadata: { stage },
    })
    cursor = shift(cursor, dur / 60)
  }

  // Activity: steps + active energy + one workout every other day.
  events.push({
    source: "apple_health", type_identifier: "HKQuantityTypeIdentifierStepCount",
    uuid: `seed-steps-${key}`, start_date: at(day, 9, 0).iso, end_date: at(day, 20, 0).iso,
    value: Math.round(8200 + 2400 * wobble), unit: "count", timezone: tz,
  })
  events.push({
    source: "apple_health", type_identifier: "HKQuantityTypeIdentifierActiveEnergyBurned",
    uuid: `seed-energy-${key}`, start_date: at(day, 9, 0).iso, end_date: at(day, 20, 0).iso,
    value: Math.round(520 + 140 * wobble), unit: "kcal", timezone: tz,
  })
  if (day % 2 === 0) {
    events.push({
      source: "apple_health", type_identifier: "HKWorkoutTypeIdentifier",
      uuid: `seed-workout-${key}`, start_date: at(day, 18, 0).iso, end_date: at(day, 18, 42).iso,
      value: 42 * 60, unit: "s", timezone: tz, metadata: { activity: "running" },
    })
  }

  // Recovery + heart.
  events.push({
    source: "apple_health", type_identifier: "HKQuantityTypeIdentifierHeartRateVariabilitySDNN",
    uuid: `seed-hrv-${key}`, start_date: at(day, 7, 0).iso,
    value: Math.round(54 + 9 * wobble), unit: "ms", timezone: tz,
  })
  events.push({
    source: "apple_health", type_identifier: "HKQuantityTypeIdentifierRestingHeartRate",
    uuid: `seed-rhr-${key}`, start_date: at(day, 7, 0).iso,
    value: Math.round(55 - 3 * wobble), unit: "count/min", timezone: tz,
  })

  // Diet: two manual meals a day (logging consistency is what scores).
  for (const [i, hour] of [[0, 12], [1, 19]]) {
    events.push({
      source: "manual", type: "meal", client_event_id: `seed-meal-${key}-${i}`,
      start_at: at(day, hour, 15).iso, value: 550 + 120 * i, unit: "kcal", timezone: tz,
      metadata: { note: "seeded meal" },
    })
  }

  // Screen time: manual aggregate minutes (lower is better).
  events.push({
    source: "manual", type: "screen_usage", client_event_id: `seed-screen-${key}`,
    start_at: at(day, 21, 0).iso, value: Math.round(215 - 55 * wobble), unit: "min", timezone: tz,
  })
}
require("fs").writeFileSync("/tmp/seed_events.json", JSON.stringify({ events }))
console.log(`built ${events.length} events (${tz})`)
'

RESULT=$(auth -X POST "$API_URL/functions/v1/ingest/events" -d @/tmp/seed_events.json)
echo "$RESULT" | node -e "process.stdin.on('data',d=>{const r=JSON.parse(d);console.log(\`ingested: \${r.succeeded} ok, \${r.failed} failed\`);if(r.failed>0){r.results.filter(x=>x.status==='error').slice(0,5).forEach(x=>console.log('  error:',x.error))}})"

echo "scores by day:"
auth -s "$API_URL/functions/v1/scores" | node -e "
process.stdin.on('data', (d) => {
  for (const day of JSON.parse(d).days) {
    const cats = day.categories.map((c) => \`\${c.category}:\${c.score}\`).join(' ')
    console.log(\`  \${day.local_date}  aura \${day.aura?.score ?? '—'}   \${cats}\`)
  }
})
"
rm -f /tmp/seed_events.json
echo "done — sign in as $EMAIL in the app."