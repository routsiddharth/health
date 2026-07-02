// GET /connections · POST /connections/:source · DELETE /connections/:source
// WHOOP (and other OAuth providers) get their own start/callback sub-routes
// once B7 lands — this function only handles token-less sources for now.
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'

const app = new Hono().basePath('/connections')

const TOKENLESS_SOURCES = new Set(['apple_health', 'manual', 'screen_time'])

app.get('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase.from('source_connections').select('*').eq('user_id', userId)
  if (error) return errorResponse(400, 'query_failed', error.message)
  return json(data)
})

app.post('/:source', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  const source = c.req.param('source')
  if (!TOKENLESS_SOURCES.has(source)) {
    return errorResponse(400, 'oauth_required', `${source} connects via OAuth — use /connections/${source}/oauth/start.`)
  }

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase
    .from('source_connections')
    .upsert(
      { user_id: userId, source, status: 'connected', connected_at: new Date().toISOString() },
      { onConflict: 'user_id,source' },
    )
    .select('*')
    .single()

  if (error) return errorResponse(400, 'connect_failed', error.message)
  return json(data, 201)
})

app.delete('/:source', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  const source = c.req.param('source')
  const supabase = createUserClient(c.req.raw)
  // Soft revoke, not delete: sync_cursors history stays intact for a
  // reconnect, and oauth_tokens deletion (when a source has any) is handled
  // separately once B7 adds real tokens to revoke.
  const { data, error } = await supabase
    .from('source_connections')
    .update({ status: 'revoked' })
    .eq('user_id', userId)
    .eq('source', source)
    .select('*')
    .single()

  if (error) return errorResponse(404, 'not_found', 'No connection for that source.')
  return json(data)
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
