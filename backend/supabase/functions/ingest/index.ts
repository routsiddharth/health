// POST /ingest/events — batch upsert of normalized events (§6). Idempotent
// per-item: safe to retry a whole batch after a partial failure or a lost
// response. Each item is independent — one bad event doesn't fail the batch.
import { Hono } from 'jsr:@hono/hono@^4'
import { createAdminClient, createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'
import { appleHealthAdapter, type RawAppleHealthSample } from '../_shared/adapters/appleHealth.ts'
import { manualAdapter, type RawManualEntry } from '../_shared/adapters/manual.ts'
import { screenTimeAdapter, type RawScreenTimeAggregate } from '../_shared/adapters/screenTime.ts'
import { AdapterError, type NormalizedEvent } from '../_shared/adapters/types.ts'
import { drainPushOutbox } from '../_shared/push.ts'

const app = new Hono().basePath('/ingest')

interface RawEvent {
  source?: string
  [key: string]: unknown
}

function normalize(raw: RawEvent): NormalizedEvent {
  switch (raw.source) {
    case 'apple_health':
      return appleHealthAdapter(raw as unknown as RawAppleHealthSample)
    case 'manual':
      return manualAdapter(raw as unknown as RawManualEntry)
    case 'screen_time':
      return screenTimeAdapter(raw as unknown as RawScreenTimeAggregate)
    default:
      throw new AdapterError(`No adapter for source: ${raw.source}`)
  }
}

app.post('/events', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  let body: { events?: RawEvent[] }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }
  if (!Array.isArray(body.events) || body.events.length === 0) {
    return errorResponse(400, 'empty_batch', 'events must be a non-empty array.')
  }
  if (body.events.length > 500) {
    return errorResponse(400, 'batch_too_large', 'Max 500 events per request.')
  }

  const supabase = createUserClient(c.req.raw)
  const results = await Promise.all(
    body.events.map(async (raw, index) => {
      let normalized: NormalizedEvent
      try {
        normalized = normalize(raw)
      } catch (err) {
        return { index, status: 'error' as const, error: err instanceof Error ? err.message : String(err) }
      }

      const { data, error } = await supabase.rpc('ingest_health_event', {
        p_source: normalized.source,
        p_type: normalized.type,
        p_start_at: normalized.start_at,
        p_end_at: normalized.end_at,
        p_value: normalized.value,
        p_unit: normalized.unit,
        p_metadata: normalized.metadata,
        p_local_date: normalized.local_date,
        p_timezone_at_event: normalized.timezone_at_event,
        p_source_external_id: normalized.source_external_id,
        p_is_manual: normalized.is_manual,
        p_dedupe_key: normalized.dedupe_key,
      })

      if (error) return { index, status: 'error' as const, error: error.message }
      return { index, status: 'ok' as const, event: data }
    }),
  )

  const succeeded = results.filter((r) => r.status === 'ok').length

  if (succeeded > 0) {
    const okEvents = results
      .filter((r) => r.status === 'ok')
      .map((r) => (r as { event?: { source?: string; local_date?: string } }).event)

    // Stamp last_synced_at on each source that landed events — this is what
    // the client's "synced 9:12" line reads.
    const syncedSources = [...new Set(
      okEvents.map((e) => e?.source).filter((s): s is string => typeof s === 'string'),
    )]
    if (syncedSources.length > 0) {
      await supabase
        .from('source_connections')
        .update({ last_synced_at: new Date().toISOString() })
        .eq('user_id', userId)
        .in('source', syncedSources)
    }

    // Recompute scores for every local day this batch touched (§7 write
    // path; late/out-of-order data recomputes past days, §6.6). Inline
    // rather than queued — batch size bounds the cost in V1.
    const touchedDates = [...new Set(
      okEvents.map((e) => e?.local_date).filter((d): d is string => typeof d === 'string'),
    )]
    for (const localDate of touchedDates) {
      const { error } = await supabase.rpc('recompute_scores', { p_local_date: localDate })
      if (error) console.error(`recompute_scores(${localDate}) failed: ${error.message}`)
    }
  }

  // Best-effort: a recompute above may have enqueued a push for this same
  // caller (e.g. their own recompute overtook someone, so THEY don't get a
  // push — but this also drains anything already sitting in their outbox
  // from an earlier request, same as any other lazy-drain point below).
  await drainPushOutbox(createAdminClient(), userId)

  return json({ succeeded, failed: results.length - succeeded, results })
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
