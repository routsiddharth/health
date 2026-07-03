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

  // Connecting a source IS granting read consent for it (§9: "consent as
  // first-class data"). Best-effort — a failure here shouldn't block the
  // connection itself, since the connection row is the source of truth for
  // sync state; consent_records is the audit trail alongside it.
  await supabase.rpc('grant_consent', { p_source: source, p_category: null, p_scope: 'read' })

  return json(data, 201)
})

app.delete('/:source', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  const source = c.req.param('source')
  const supabase = createUserClient(c.req.raw)

  const { data: existing } = await supabase
    .from('source_connections')
    .select('*')
    .eq('user_id', userId)
    .eq('source', source)
    .maybeSingle()
  if (!existing) return errorResponse(404, 'not_found', 'No connection for that source.')

  // revoke_consent() does the actual work (status -> revoked, drop tokens):
  // one place owns "what happens when a source is revoked" (§9), whether
  // triggered from here or from POST /consent/:source/revoke.
  const { error } = await supabase.rpc('revoke_consent', {
    p_source: source, p_category: null, p_scope: null,
  })
  if (error) return errorResponse(400, 'revoke_failed', error.message)

  const { data } = await supabase
    .from('source_connections')
    .select('*')
    .eq('user_id', userId)
    .eq('source', source)
    .single()
  return json(data)
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
