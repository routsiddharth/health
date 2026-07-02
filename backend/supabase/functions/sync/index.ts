// GET /sync/cursors · PUT /sync/cursors/:connection/:type
// Incremental sync anchors (§6.4). A lost cursor (reinstall) is always safe
// — ingestion is idempotent, so the worst case is a full re-sync.
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'

const app = new Hono().basePath('/sync')

app.get('/cursors', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase
    .from('sync_cursors')
    .select('connection_id, data_type, cursor, updated_at, source_connections!inner(user_id, source)')
    .eq('source_connections.user_id', userId)

  if (error) return errorResponse(400, 'query_failed', error.message)
  return json(data)
})

app.put('/cursors/:connection/:type', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  const connectionId = c.req.param('connection')
  const dataType = c.req.param('type')

  let body: { cursor?: string }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }

  const supabase = createUserClient(c.req.raw)
  // RLS (sync_cursors owner rw) already scopes this to connections the
  // caller owns; the explicit ownership check below just turns "not yours"
  // into a clean 404 instead of an opaque RLS-denied write.
  const { data: connection, error: connErr } = await supabase
    .from('source_connections')
    .select('id')
    .eq('id', connectionId)
    .eq('user_id', userId)
    .maybeSingle()
  if (connErr || !connection) return errorResponse(404, 'not_found', 'No such connection.')

  const { data, error } = await supabase
    .from('sync_cursors')
    .upsert(
      { connection_id: connectionId, data_type: dataType, cursor: body.cursor ?? null },
      { onConflict: 'connection_id,data_type' },
    )
    .select('*')
    .single()

  if (error) return errorResponse(400, 'update_failed', error.message)
  return json(data)
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
