// Orchestrates a WHOOP pull → adapter → ingest for the two places that need
// it: the OAuth callback (full pull) and the webhook handler (one changed
// resource). Both run with no Supabase session (§10 — see the B7 migration
// header for why ingest_health_event_as/recompute_scores_as exist).
import { createAdminClient } from './supabase-clients.ts'
import {
  getValidAccessToken, fetchRecoveryCollection, fetchSleepCollection, fetchWorkoutCollection,
  fetchBodyMeasurement, fetchSleepById, fetchWorkoutById,
} from './whoop-client.ts'
import {
  whoopRecoveryAdapter, whoopSleepAdapter, whoopWorkoutAdapter, whoopBodyMeasurementAdapter,
  type WhoopRecovery, type WhoopSleep, type WhoopWorkout,
} from './adapters/whoop.ts'
import type { NormalizedEvent } from './adapters/types.ts'

async function ingestAndRecompute(userId: string, events: NormalizedEvent[]): Promise<number> {
  const admin = createAdminClient()
  const touchedDates = new Set<string>()
  let ingested = 0

  for (const e of events) {
    const { error } = await admin.rpc('ingest_health_event_as', {
      p_user_id: userId,
      p_source: e.source, p_type: e.type, p_start_at: e.start_at, p_end_at: e.end_at,
      p_value: e.value, p_unit: e.unit, p_metadata: e.metadata,
      p_local_date: e.local_date, p_timezone_at_event: e.timezone_at_event,
      p_source_external_id: e.source_external_id, p_is_manual: e.is_manual, p_dedupe_key: e.dedupe_key,
    })
    if (error) console.error(`ingest_health_event_as failed: ${error.message}`)
    else {
      ingested += 1
      touchedDates.add(e.local_date)
    }
  }

  for (const localDate of touchedDates) {
    const { error } = await admin.rpc('recompute_scores_as', { p_user_id: userId, p_local_date: localDate })
    if (error) console.error(`recompute_scores_as(${localDate}) failed: ${error.message}`)
  }

  return ingested
}

// Full pull across a lookback window — called right after OAuth connect.
export async function fullWhoopSync(
  userId: string, connectionId: string, timezone: string, lookbackDays = 30,
): Promise<number> {
  const accessToken = await getValidAccessToken(connectionId)
  const end = new Date().toISOString()
  const start = new Date(Date.now() - lookbackDays * 86_400_000).toISOString()

  const [recovery, sleep, workouts, body] = await Promise.all([
    fetchRecoveryCollection<WhoopRecovery>(accessToken, start, end),
    fetchSleepCollection<WhoopSleep>(accessToken, start, end),
    fetchWorkoutCollection<WhoopWorkout>(accessToken, start, end),
    fetchBodyMeasurement(accessToken),
  ])

  const events: NormalizedEvent[] = []
  for (const r of recovery.records) {
    const e = whoopRecoveryAdapter(r, timezone)
    if (e) events.push(e)
  }
  for (const s of sleep.records) {
    const e = whoopSleepAdapter(s, timezone)
    if (e) events.push(e)
  }
  for (const w of workouts.records) events.push(...whoopWorkoutAdapter(w, timezone))
  events.push(...whoopBodyMeasurementAdapter(body, timezone, end))

  return ingestAndRecompute(userId, events)
}

// Targeted re-fetch after a webhook notification for one resource.
export async function syncWhoopResource(
  userId: string, connectionId: string, timezone: string,
  resourceType: 'workout' | 'sleep' | 'recovery', resourceId: string,
): Promise<number> {
  const accessToken = await getValidAccessToken(connectionId)
  const events: NormalizedEvent[] = []

  if (resourceType === 'workout') {
    const w = await fetchWorkoutById<WhoopWorkout>(accessToken, resourceId)
    events.push(...whoopWorkoutAdapter(w, timezone))
  } else if (resourceType === 'sleep') {
    const s = await fetchSleepById<WhoopSleep>(accessToken, resourceId)
    const e = whoopSleepAdapter(s, timezone)
    if (e) events.push(e)
  } else {
    // v2 recovery webhooks carry the associated *sleep's* id, not a cycle
    // id, so a single recovery record isn't directly resolvable from the
    // payload alone. Best-effort: re-pull the last couple of days instead.
    const end = new Date().toISOString()
    const start = new Date(Date.now() - 2 * 86_400_000).toISOString()
    const recent = await fetchRecoveryCollection<WhoopRecovery>(accessToken, start, end)
    for (const r of recent.records) {
      const e = whoopRecoveryAdapter(r, timezone)
      if (e) events.push(e)
    }
  }

  return ingestAndRecompute(userId, events)
}
