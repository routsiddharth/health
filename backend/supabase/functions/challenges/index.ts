// POST /challenges · GET /challenges?status= · GET /challenges/:id ·
// POST /challenges/:id/accept|decline|rematch (§5 Social).
//
// Reads are enriched for the duel screen: both user_public profiles,
// cumulative totals, and the latest scored day's per-category points — all
// from precomputed matchup_scores (§7: never scan raw events on read).
// Every read first sweeps settlement (settle_due_challenges) so expired
// actives freeze their winner exactly once.
import { Hono } from 'jsr:@hono/hono@^4'
import { createAdminClient, createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'
import type { SupabaseClient } from 'jsr:@supabase/supabase-js@^2'
import { drainPushOutbox } from '../_shared/push.ts'

const app = new Hono().basePath('/challenges')

const DEFAULT_CATEGORIES = ['sleep', 'activity', 'recovery', 'diet', 'screen']

interface ChallengeRow {
  id: string
  type: string
  a_user_id: string
  b_user_id: string
  categories: string[]
  starts_at: string
  ends_at: string
  status: string
  winner_id: string | null
}

interface MatchupRow {
  user_id: string
  local_date: string
  category: string
  points: number
  momentum: number
}

async function enrich(supabase: SupabaseClient, challenge: ChallengeRow) {
  const [{ data: profiles }, { data: scores }] = await Promise.all([
    supabase.from('user_public').select('*').in('id', [challenge.a_user_id, challenge.b_user_id]),
    supabase.from('matchup_scores')
      .select('user_id, local_date, category, points, momentum')
      .eq('challenge_id', challenge.id),
  ])
  const byId = new Map((profiles ?? []).map((p) => [p.id, p]))
  const rows = (scores ?? []) as MatchupRow[]

  const totalFor = (userId: string) =>
    rows.filter((r) => r.user_id === userId).reduce((sum, r) => sum + r.points, 0)

  // Per-category comparison for the most recent day with any points.
  const latestDate = rows.map((r) => r.local_date).sort().at(-1) ?? null
  const today = challenge.categories.map((category) => {
    const pointsFor = (userId: string) =>
      rows.find((r) => r.local_date === latestDate && r.category === category && r.user_id === userId)
        ?.points ?? 0
    return {
      category,
      a: latestDate ? pointsFor(challenge.a_user_id) : 0,
      b: latestDate ? pointsFor(challenge.b_user_id) : 0,
    }
  })

  // Gap sparkline (§6.2): cumulative totals per scored day, oldest first.
  // Derived straight from matchup_scores — never re-scans raw health data.
  const days = [...new Set(rows.map((r) => r.local_date))].sort()
  let aCumulative = 0
  let bCumulative = 0
  const series = days.map((localDate) => {
    aCumulative += rows
      .filter((r) => r.local_date === localDate && r.user_id === challenge.a_user_id)
      .reduce((sum, r) => sum + r.points, 0)
    bCumulative += rows
      .filter((r) => r.local_date === localDate && r.user_id === challenge.b_user_id)
      .reduce((sum, r) => sum + r.points, 0)
    return {
      local_date: localDate,
      a_cumulative: aCumulative,
      b_cumulative: bCumulative,
      gap: aCumulative - bCumulative,
    }
  })

  // Full per-day, per-category head-to-head — the permanent rivalry's history
  // (both sides' matchup POINTS only; never the underlying raw scores, §9).
  const daily = days.map((localDate) => {
    const forUser = (userId: string) => {
      const out: Record<string, number> = {}
      for (const r of rows) {
        if (r.local_date === localDate && r.user_id === userId) out[r.category] = r.points
      }
      return out
    }
    return {
      local_date: localDate,
      a: forUser(challenge.a_user_id),
      b: forUser(challenge.b_user_id),
    }
  })

  return {
    id: challenge.id,
    type: challenge.type,
    status: challenge.status,
    starts_at: challenge.starts_at,
    ends_at: challenge.ends_at,
    categories: challenge.categories,
    winner_id: challenge.winner_id,
    a: byId.get(challenge.a_user_id) ?? { id: challenge.a_user_id },
    b: byId.get(challenge.b_user_id) ?? { id: challenge.b_user_id },
    totals: { a: totalFor(challenge.a_user_id), b: totalFor(challenge.b_user_id) },
    today,
    series,
    daily,
  }
}

app.get('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  await supabase.rpc('settle_due_challenges')
  await drainPushOutbox(createAdminClient(), userId)

  let query = supabase.from('challenges').select('*').order('created_at', { ascending: false })
  const status = c.req.query('status')
  if (status) query = query.eq('status', status)
  const { data, error } = await query
  if (error) return errorResponse(400, 'query_failed', error.message)

  const enriched = await Promise.all(((data ?? []) as ChallengeRow[]).map((ch) => enrich(supabase, ch)))
  return json(enriched)
})

app.get('/:id', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  await supabase.rpc('settle_due_challenges')
  await drainPushOutbox(createAdminClient(), userId)

  const { data, error } = await supabase
    .from('challenges').select('*').eq('id', c.req.param('id')).maybeSingle()
  if (error) return errorResponse(400, 'query_failed', error.message)
  if (!data) return errorResponse(404, 'not_found', 'No such challenge.')
  return json(await enrich(supabase, data as ChallengeRow))
})

app.post('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  let body: { opponent_id?: string; type?: string; categories?: string[] }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }
  if (!body.opponent_id) return errorResponse(400, 'missing_opponent', 'opponent_id is required.')

  const type = body.type ?? 'rivalry'
  if (!['daily', 'weekly', 'monthly', 'rivalry'].includes(type)) {
    return errorResponse(400, 'invalid_type', 'type must be daily, weekly, monthly, or rivalry.')
  }
  // A rivalry is permanent: a far-future ends_at means it never settles, so
  // matchup_scores keep accumulating for the full head-to-head history.
  const days = type === 'daily' ? 1 : type === 'monthly' ? 30 : 7
  const endsAt = type === 'rivalry'
    ? new Date(Date.now() + 100 * 365 * 24 * 3600 * 1000).toISOString()
    : new Date(Date.now() + days * 24 * 3600 * 1000).toISOString()

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase
    .from('challenges')
    .insert({
      type,
      a_user_id: userId,
      b_user_id: body.opponent_id,
      categories: body.categories ?? DEFAULT_CATEGORIES,
      starts_at: new Date().toISOString(),
      ends_at: endsAt,
      status: 'pending',
    })
    .select('*')
    .single()
  if (error) return errorResponse(400, 'create_failed', error.message)
  return json(await enrich(supabase, data as ChallengeRow), 201)
})

async function transition(
  c: Parameters<Parameters<typeof app.post>[1]>[0],
  allowed: (ch: ChallengeRow, userId: string) => string | null,
) {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: challenge } = await supabase
    .from('challenges').select('*').eq('id', c.req.param('id')).maybeSingle()
  if (!challenge) return errorResponse(404, 'not_found', 'No such challenge.')

  const next = allowed(challenge as ChallengeRow, userId)
  if (!next) return errorResponse(409, 'invalid_transition', 'That action is not available.')

  const { data, error } = await supabase
    .from('challenges').update({ status: next }).eq('id', challenge.id).select('*').single()
  if (error) return errorResponse(400, 'update_failed', error.message)
  return json(await enrich(supabase, data as ChallengeRow))
}

app.post('/:id/accept', (c) =>
  transition(c, (ch, uid) => ch.status === 'pending' && ch.b_user_id === uid ? 'active' : null))

app.post('/:id/decline', (c) =>
  transition(c, (ch, uid) => ch.status === 'pending' && ch.b_user_id === uid ? 'cancelled' : null))

app.post('/:id/rematch', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: prior } = await supabase
    .from('challenges').select('*').eq('id', c.req.param('id')).maybeSingle()
  if (!prior) return errorResponse(404, 'not_found', 'No such challenge.')
  if (prior.status !== 'completed') {
    return errorResponse(409, 'invalid_transition', 'Only completed challenges can be rematched.')
  }

  const days = prior.type === 'daily' ? 1 : prior.type === 'monthly' ? 30 : 7
  const opponent = prior.a_user_id === userId ? prior.b_user_id : prior.a_user_id
  const { data, error } = await supabase
    .from('challenges')
    .insert({
      type: prior.type,
      a_user_id: userId,
      b_user_id: opponent,
      categories: prior.categories,
      starts_at: new Date().toISOString(),
      ends_at: new Date(Date.now() + days * 24 * 3600 * 1000).toISOString(),
      status: 'active',
    })
    .select('*')
    .single()
  if (error) return errorResponse(400, 'create_failed', error.message)
  return json(await enrich(supabase, data as ChallengeRow), 201)
})

// GET /challenges/:id/messages — the duel chat thread, oldest first. RLS
// scopes this to the two participants; anyone else reads an empty thread.
app.get('/:id/messages', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data, error } = await supabase
    .from('duel_messages')
    .select('id, challenge_id, sender_id, body, created_at')
    .eq('challenge_id', c.req.param('id'))
    .order('created_at', { ascending: true })
    .limit(200)
  if (error) return errorResponse(400, 'query_failed', error.message)
  return json({ messages: data ?? [] })
})

// POST /challenges/:id/messages — send a message to the duel thread. The
// insert RLS policy rejects non-participants and spoofed senders.
app.post('/:id/messages', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  let body: { body?: string }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }
  const text = (body.body ?? '').trim()
  if (!text) return errorResponse(400, 'empty_message', 'A message body is required.')
  if (text.length > 2000) return errorResponse(400, 'message_too_long', 'Messages are capped at 2000 characters.')

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase
    .from('duel_messages')
    .insert({ challenge_id: c.req.param('id'), sender_id: userId, body: text })
    .select('id, challenge_id, sender_id, body, created_at')
    .single()
  if (error) return errorResponse(400, 'send_failed', error.message)
  return json(data, 201)
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
