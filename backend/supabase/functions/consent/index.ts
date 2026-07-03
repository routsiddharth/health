// GET /consent · POST /consent · POST /consent/:source/revoke
// PATCH /consent/settings (privacy_settings — not in backend-plan.md §5
// verbatim, but §4.3 lists the table and it needs a mutation path; folded
// into this function since it's the same "consent & privacy" domain).
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'

const app = new Hono().basePath('/consent')

const SOURCES = new Set([
  'apple_health', 'whoop', 'screen_time', 'manual',
  'oura', 'garmin', 'fitbit', 'withings', 'clinical_record',
])
const CATEGORIES = new Set([
  'sleep', 'recovery', 'activity', 'heart', 'screen_usage', 'meal', 'body', 'lab', 'medication',
])
const SETTINGS_FIELDS = ['hidden_categories', 'share_raw_data', 'retain_meal_photos'] as const

app.get('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  // Lazily provisioned by handle_new_user() on signup — this covers the
  // (should-be-impossible) case where a user predates that trigger version.
  let { data: settings } = await supabase
    .from('privacy_settings').select('*').eq('user_id', userId).maybeSingle()
  if (!settings) {
    const { data } = await supabase
      .from('privacy_settings').insert({ user_id: userId }).select('*').single()
    settings = data
  }

  const { data: records, error } = await supabase
    .from('consent_records').select('*').eq('user_id', userId)
    .order('granted_at', { ascending: false })
  if (error) return errorResponse(400, 'query_failed', error.message)

  return json({ privacy_settings: settings, consent_records: records })
})

app.post('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  let body: { source?: string; category?: string | null; scope?: string }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }
  if (!body.source || !SOURCES.has(body.source)) {
    return errorResponse(400, 'invalid_source', 'source must be a known source.')
  }
  if (body.category != null && !CATEGORIES.has(body.category)) {
    return errorResponse(400, 'invalid_category', 'category must be a known category, or omitted.')
  }
  if (body.scope !== 'read' && body.scope !== 'write') {
    return errorResponse(400, 'invalid_scope', 'scope must be "read" or "write".')
  }

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase.rpc('grant_consent', {
    p_source: body.source, p_category: body.category ?? null, p_scope: body.scope,
  })
  if (error) return errorResponse(400, 'grant_failed', error.message)
  return json(data, 201)
})

app.post('/:source/revoke', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  const source = c.req.param('source')
  if (!SOURCES.has(source)) return errorResponse(400, 'invalid_source', 'source must be a known source.')

  let body: { category?: string | null; scope?: string | null } = {}
  try {
    body = await c.req.json()
  } catch {
    // Body is optional here — a bare revoke means "everything for this source".
  }

  const supabase = createUserClient(c.req.raw)
  const { error } = await supabase.rpc('revoke_consent', {
    p_source: source, p_category: body.category ?? null, p_scope: body.scope ?? null,
  })
  if (error) return errorResponse(400, 'revoke_failed', error.message)
  return new Response(null, { status: 204 })
})

app.patch('/settings', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  let body: Record<string, unknown>
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }

  const patch: Record<string, unknown> = {}
  for (const field of SETTINGS_FIELDS) {
    if (field in body) patch[field] = body[field]
  }
  if (Object.keys(patch).length === 0) {
    return errorResponse(400, 'empty_patch', `Provide at least one of: ${SETTINGS_FIELDS.join(', ')}.`)
  }
  if ('hidden_categories' in patch) {
    const hidden = patch.hidden_categories
    if (!Array.isArray(hidden) || !hidden.every((cat) => typeof cat === 'string' && CATEGORIES.has(cat))) {
      return errorResponse(400, 'invalid_hidden_categories', 'hidden_categories must be an array of known categories.')
    }
  }

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase
    .from('privacy_settings')
    .upsert({ user_id: userId, ...patch }, { onConflict: 'user_id' })
    .select('*')
    .single()
  if (error) return errorResponse(400, 'update_failed', error.message)
  return json(data)
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
