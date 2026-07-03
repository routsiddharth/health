// GET/PATCH/DELETE /me — the caller's own account.
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, createAdminClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'

const app = new Hono().basePath('/me')

const PATCHABLE_FIELDS = ['display_name', 'avatar_url', 'handle', 'timezone', 'settings'] as const

app.get('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase.from('users').select('*').eq('id', userId).single()
  if (error || !data) return errorResponse(404, 'not_found', 'Profile not found.')
  return json(data)
})

app.patch('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  let body: Record<string, unknown>
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }

  const patch: Record<string, unknown> = {}
  for (const field of PATCHABLE_FIELDS) {
    if (field in body) patch[field] = body[field]
  }
  if (Object.keys(patch).length === 0) {
    return errorResponse(400, 'empty_patch', `Provide at least one of: ${PATCHABLE_FIELDS.join(', ')}.`)
  }

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase
    .from('users')
    .update(patch)
    .eq('id', userId)
    .select('*')
    .single()

  if (error) {
    if (error.code === '23505') return errorResponse(409, 'handle_taken', 'That handle is already in use.')
    return errorResponse(400, 'update_failed', error.message)
  }
  return json(data)
})

// The kinds award_trophies() can grant today — the client renders anything
// in the catalog it hasn't earned as locked.
const TROPHY_CATALOG = ['duel_winner', 'sleep_king', 'clean_week', 'week_streak', 'comeback']

// GET /me/stats — the profile header numbers (B5 addition to §5).
app.get('/stats', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  await supabase.rpc('award_trophies') // idempotent; keeps counts honest

  const [auraDays, duelsWon, trophiesCount, sourcesActive] = await Promise.all([
    supabase.from('aura_scores').select('local_date')
      .eq('user_id', userId).order('local_date', { ascending: false }).limit(60),
    supabase.from('challenges').select('id', { count: 'exact', head: true })
      .eq('winner_id', userId).eq('status', 'completed'),
    supabase.from('trophies').select('id', { count: 'exact', head: true })
      .eq('user_id', userId),
    supabase.from('source_connections').select('id', { count: 'exact', head: true })
      .eq('user_id', userId).eq('status', 'connected'),
  ])

  // Consecutive scored days ending today or yesterday.
  const dates = (auraDays.data ?? []).map((r) => r.local_date as string)
  let streak = 0
  if (dates.length > 0) {
    const newest = new Date(`${dates[0]}T00:00:00Z`)
    const gap = (Date.now() - newest.getTime()) / 86400000
    if (gap < 2.5) {
      streak = 1
      for (let i = 1; i < dates.length; i++) {
        const expected = new Date(newest.getTime() - i * 86400000).toISOString().slice(0, 10)
        if (dates[i] === expected) streak++
        else break
      }
    }
  }

  return json({
    streak,
    duels_won: duelsWon.count ?? 0,
    trophies_count: trophiesCount.count ?? 0,
    trophy_catalog_size: TROPHY_CATALOG.length,
    sources_active: sourcesActive.count ?? 0,
  })
})

// GET /me/trophies — lazily awards, then lists earned + the full catalog.
app.get('/trophies', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { error: awardError } = await supabase.rpc('award_trophies')
  if (awardError) return errorResponse(400, 'award_failed', awardError.message)

  const { data, error } = await supabase
    .from('trophies').select('kind, awarded_at, metadata')
    .eq('user_id', userId).order('awarded_at', { ascending: true })
  if (error) return errorResponse(400, 'query_failed', error.message)

  return json({ catalog: TROPHY_CATALOG, earned: data ?? [] })
})

app.delete('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  // Deleting the auth.users row cascades to public.users and everything that
  // references it (ON DELETE CASCADE) — connections, tokens, cursors, and,
  // once B1+ land, health_events / scores / social rows too.
  const admin = createAdminClient()
  const { error } = await admin.auth.admin.deleteUser(userId)
  if (error) return errorResponse(500, 'delete_failed', error.message)
  return new Response(null, { status: 204 })
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
