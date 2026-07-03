// POST /webhooks/whoop — unauthenticated, signature-verified (§5, §10).
// Acknowledges fast; downstream sync failures are logged, not surfaced —
// WHOOP has no session to retry against anyway if we 500, and this project
// has no queue to hand the retry to (§8's "later" list).
import { Hono } from 'jsr:@hono/hono@^4'
import { createAdminClient } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse } from '../_shared/responses.ts'
import { syncWhoopResource } from '../_shared/whoop-sync.ts'

const app = new Hono().basePath('/webhooks')

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false
  let diff = 0
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return diff === 0
}

// "Prepend the timestamp header value to the raw http request body, then
// HMAC-SHA256 with the app's client secret, base64-encoded" — verbatim from
// WHOOP's webhook docs (developer.whoop.com/docs/developing/webhooks).
async function verifyWhoopSignature(rawBody: string, timestamp: string, signature: string): Promise<boolean> {
  const secret = Deno.env.get('WHOOP_CLIENT_SECRET')
  if (!secret) return false
  const key = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'],
  )
  const digest = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(timestamp + rawBody))
  const expected = btoa(String.fromCharCode(...new Uint8Array(digest)))
  return timingSafeEqual(expected, signature)
}

interface WhoopWebhookPayload {
  user_id: number
  id: string | number
  type: string // "workout.updated" | "sleep.updated" | "recovery.updated" | "*.deleted"
  trace_id: string
}

app.post('/whoop', async (c) => {
  const rawBody = await c.req.raw.text()
  const signature = c.req.header('X-WHOOP-Signature')
  const timestamp = c.req.header('X-WHOOP-Signature-Timestamp')
  if (!signature || !timestamp || !(await verifyWhoopSignature(rawBody, timestamp, signature))) {
    return errorResponse(401, 'invalid_signature', 'Signature verification failed.')
  }

  let payload: WhoopWebhookPayload
  try {
    payload = JSON.parse(rawBody)
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }

  // Deletes aren't reconciled in V1: the ingested event stays on the
  // timeline/in scoring history. Handling this correctly means deleting (or
  // re-marking) the matching health_events row and recomputing every day
  // that touched — real work, deferred rather than done partially.
  const [resource, action] = payload.type.split('.')
  if (action !== 'updated' || !['workout', 'sleep', 'recovery'].includes(resource)) {
    return json({ received: true, skipped: payload.type })
  }

  const admin = createAdminClient()
  const { data: connection } = await admin
    .from('source_connections')
    .select('id, user_id, users(timezone)')
    .eq('source', 'whoop')
    .eq('external_user_id', String(payload.user_id))
    .eq('status', 'connected')
    .maybeSingle()

  if (!connection) {
    // Not an error from WHOOP's perspective (e.g. the user disconnected
    // after the event fired but before the webhook arrived) — ack anyway.
    return json({ received: true, skipped: 'no_matching_connection' })
  }

  try {
    const timezone = (connection as unknown as { users: { timezone: string } }).users?.timezone ?? 'UTC'
    await syncWhoopResource(
      connection.user_id, connection.id, timezone,
      resource as 'workout' | 'sleep' | 'recovery', String(payload.id),
    )
  } catch (err) {
    console.error(`webhook sync failed for trace_id=${payload.trace_id}: ${err instanceof Error ? err.message : String(err)}`)
  }

  return json({ received: true })
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
