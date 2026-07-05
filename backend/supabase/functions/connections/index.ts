// GET /connections · POST /connections/:source · DELETE /connections/:source
// GET /connections/whoop/oauth/start · GET /connections/whoop/oauth/callback (B7)
import { Hono } from 'jsr:@hono/hono@^4'
import { createAdminClient, createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'
import { signOAuthState, verifyOAuthState } from '../_shared/oauth-state.ts'
import { WHOOP_AUTHORIZE_URL, WHOOP_SCOPES, exchangeCodeForTokens, fetchProfile, storeTokens } from '../_shared/whoop-client.ts'
import { fullWhoopSync } from '../_shared/whoop-sync.ts'

const app = new Hono().basePath('/connections')

const TOKENLESS_SOURCES = new Set(['apple_health', 'manual', 'screen_time'])

// D0 (data-source-and-scoring-plan §2): only these sources feed competitive
// scoring. Everything else may still show up on the timeline/Connect list.
const SCORE_ELIGIBLE_SOURCES = new Set(['apple_health', 'screen_time'])

app.get('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase.from('source_connections').select('*').eq('user_id', userId)
  if (error) return errorResponse(400, 'query_failed', error.message)
  return json((data ?? []).map((row) => ({
    ...row,
    counts_toward_score: SCORE_ELIGIBLE_SOURCES.has(row.source),
  })))
})

app.get('/whoop/oauth/start', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  const state = await signOAuthState(userId, 'whoop')
  const url = new URL(WHOOP_AUTHORIZE_URL)
  url.searchParams.set('client_id', Deno.env.get('WHOOP_CLIENT_ID')!)
  url.searchParams.set('redirect_uri', Deno.env.get('WHOOP_REDIRECT_URI')!)
  url.searchParams.set('response_type', 'code')
  url.searchParams.set('scope', WHOOP_SCOPES)
  url.searchParams.set('state', state)

  return Response.redirect(url.toString(), 302)
})

app.get('/whoop/oauth/callback', async (c) => {
  const code = c.req.query('code')
  const state = c.req.query('state')
  const deniedReason = c.req.query('error')

  if (deniedReason) {
    return errorResponse(400, 'whoop_denied', `WHOOP authorization was not granted: ${deniedReason}`)
  }
  if (!code || !state) return errorResponse(400, 'invalid_callback', 'Missing code or state.')

  // No Supabase session on a provider redirect — state (signed at
  // /oauth/start) is the only way back to which user started this.
  const userId = await verifyOAuthState(state, 'whoop')
  if (!userId) return errorResponse(400, 'invalid_state', 'State is invalid or expired — restart the connect flow.')

  let tokens
  try {
    tokens = await exchangeCodeForTokens(code)
  } catch (err) {
    return errorResponse(502, 'whoop_token_exchange_failed', err instanceof Error ? err.message : String(err))
  }

  const admin = createAdminClient()

  let externalUserId: string | null = null
  try {
    const profile = await fetchProfile(tokens.access_token)
    externalUserId = String(profile.user_id)
  } catch (err) {
    // Non-fatal: the connection still works, but webhooks for this user
    // won't resolve back to them until external_user_id is set (a later
    // full sync/reconnect would pick it up).
    console.error(`WHOOP profile fetch failed: ${err instanceof Error ? err.message : String(err)}`)
  }

  const { data: connection, error: connErr } = await admin
    .from('source_connections')
    .upsert(
      {
        user_id: userId, source: 'whoop', status: 'connected',
        connected_at: new Date().toISOString(), external_user_id: externalUserId,
      },
      { onConflict: 'user_id,source' },
    )
    .select('*')
    .single()
  if (connErr || !connection) {
    return errorResponse(500, 'connection_failed', connErr?.message ?? 'Could not create connection.')
  }

  await storeTokens(connection.id, tokens)

  // grant_consent() is auth.uid()-scoped and there's no session on this
  // request — this is the one place that writes consent_records directly
  // instead of through the RPC (see README).
  await admin.from('consent_records').insert({
    user_id: userId, source: 'whoop', category: null, scope: 'read', granted: true,
  })

  const { data: profileRow } = await admin.from('users').select('timezone').eq('id', userId).single()
  const timezone = profileRow?.timezone ?? 'UTC'

  let ingested = 0
  try {
    ingested = await fullWhoopSync(userId, connection.id, timezone)
  } catch (err) {
    console.error(`fullWhoopSync failed: ${err instanceof Error ? err.message : String(err)}`)
  }

  // TODO: redirect to the app's deep link instead of returning JSON once
  // the iOS side registers one (e.g. healthleague://connections/whoop) —
  // this is a browser-facing redirect endpoint, not an API response the
  // client parses.
  return json({ connected: true, source: 'whoop', ingested })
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
