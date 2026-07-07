// POST /leagues · GET /leagues · GET /leagues/:id · POST /leagues/:id/join ·
// GET /leagues/:id/standings (§5 Social/B5).
//
// Standings serve the precomputed table (§7); the read sweeps settlement
// then recomputes the active season's standings — cheap at friend-league
// scale, queue-able later without changing the contract.
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'

const app = new Hono().basePath('/leagues')

/** Monday-anchored week window for the league's rolling season. */
function currentWeekWindow(): { start: Date; end: Date } {
  const now = new Date()
  const day = (now.getUTCDay() + 6) % 7 // 0 = Monday
  const start = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() - day))
  const end = new Date(start.getTime() + 7 * 24 * 3600 * 1000)
  return { start, end }
}

app.post('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  let body: { name?: string }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }
  if (!body.name?.trim()) return errorResponse(400, 'missing_name', 'name is required.')

  const supabase = createUserClient(c.req.raw)
  const { data: league, error } = await supabase
    .from('leagues')
    .insert({ name: body.name.trim(), owner_id: userId })
    .select('*')
    .single()
  if (error) return errorResponse(400, 'create_failed', error.message)

  const { error: memberError } = await supabase
    .from('league_members')
    .insert({ league_id: league.id, user_id: userId, role: 'owner' })
  if (memberError) return errorResponse(400, 'create_failed', memberError.message)

  const { start, end } = currentWeekWindow()
  const { data: season, error: seasonError } = await supabase
    .from('seasons')
    .insert({ league_id: league.id, starts_at: start.toISOString(), ends_at: end.toISOString() })
    .select('*')
    .single()
  if (seasonError) return errorResponse(400, 'create_failed', seasonError.message)

  return json({ ...league, season }, 201)
})

app.get('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: memberships, error } = await supabase
    .from('league_members').select('league_id').eq('user_id', userId)
  if (error) return errorResponse(400, 'query_failed', error.message)
  const ids = (memberships ?? []).map((m) => m.league_id)
  if (ids.length === 0) return json([])

  const { data: leagues } = await supabase.from('leagues').select('*').in('id', ids)
  const { data: members } = await supabase
    .from('league_members').select('league_id, user_id').in('league_id', ids)
  const counts = new Map<string, number>()
  const memberIdsByLeague = new Map<string, string[]>()
  for (const m of members ?? []) {
    counts.set(m.league_id, (counts.get(m.league_id) ?? 0) + 1)
    const arr = memberIdsByLeague.get(m.league_id) ?? []
    arr.push(m.user_id)
    memberIdsByLeague.set(m.league_id, arr)
  }

  // One batched profile fetch across every league's members (§6.6 perf
  // note) rather than a per-league round trip.
  const allMemberIds = [...new Set((members ?? []).map((m) => m.user_id))]
  const { data: profiles } = allMemberIds.length > 0
    ? await supabase.from('user_public').select('*').in('id', allMemberIds)
    : { data: [] }
  const profileById = new Map((profiles ?? []).map((p) => [p.id, p]))

  const enriched = await Promise.all((leagues ?? []).map(async (l) => {
    const { data: season } = await supabase
      .from('seasons').select('*').eq('league_id', l.id).eq('status', 'active')
      .order('starts_at', { ascending: false }).limit(1).maybeSingle()

    let me: { rank: number; delta: number; points: number; lead_or_gap: number } | null = null
    if (season) {
      await supabase.rpc('recompute_standings', { p_league_id: l.id, p_season_id: season.id })
      const { data: rows } = await supabase
        .from('standings').select('*')
        .eq('league_id', l.id).eq('season_id', season.id)
        .order('rank', { ascending: true })
      const mine = (rows ?? []).find((r) => r.user_id === userId)
      if (mine) {
        const leader = (rows ?? [])[0]
        const runnerUp = (rows ?? [])[1]
        me = {
          rank: mine.rank,
          delta: mine.previous_rank != null ? mine.previous_rank - mine.rank : 0,
          points: mine.points,
          lead_or_gap: mine.rank === 1
            ? mine.points - (runnerUp?.points ?? mine.points)
            : mine.points - (leader?.points ?? mine.points),
        }
      }
    }

    return {
      ...l,
      member_count: counts.get(l.id) ?? 0,
      member_avatars: (memberIdsByLeague.get(l.id) ?? [])
        .slice(0, 6)
        .map((id) => profileById.get(id))
        .filter((p) => p != null),
      me,
    }
  }))

  return json(enriched)
})

app.get('/:id', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: league } = await supabase
    .from('leagues').select('*').eq('id', c.req.param('id')).maybeSingle()
  if (!league) return errorResponse(404, 'not_found', 'No such league (or not a member).')

  const [{ data: members }, { data: season }] = await Promise.all([
    supabase.from('league_members').select('user_id, role, joined_at').eq('league_id', league.id),
    supabase.from('seasons').select('*').eq('league_id', league.id).eq('status', 'active')
      .order('starts_at', { ascending: false }).limit(1).maybeSingle(),
  ])
  const memberIds = (members ?? []).map((m) => m.user_id)
  const { data: profiles } = memberIds.length > 0
    ? await supabase.from('user_public').select('*').in('id', memberIds)
    : { data: [] }

  return json({ ...league, members: profiles ?? [], season })
})

app.post('/:id/join', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data, error } = await supabase
    .from('league_members')
    .insert({ league_id: c.req.param('id'), user_id: userId })
    .select('*')
    .single()
  if (error) {
    if (error.code === '23505') return errorResponse(409, 'already_member', 'Already in this league.')
    return errorResponse(400, 'join_failed', error.message)
  }
  return json(data, 201)
})

app.get('/:id/standings', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: league } = await supabase
    .from('leagues').select('*').eq('id', c.req.param('id')).maybeSingle()
  if (!league) return errorResponse(404, 'not_found', 'No such league (or not a member).')

  const { data: season } = await supabase
    .from('seasons').select('*').eq('league_id', league.id).eq('status', 'active')
    .order('starts_at', { ascending: false }).limit(1).maybeSingle()
  if (!season) return errorResponse(404, 'no_season', 'League has no active season.')

  await supabase.rpc('settle_due_challenges')
  const { error: recomputeError } = await supabase.rpc('recompute_standings', {
    p_league_id: league.id,
    p_season_id: season.id,
  })
  if (recomputeError) return errorResponse(400, 'recompute_failed', recomputeError.message)

  const { data: rows, error } = await supabase
    .from('standings').select('*')
    .eq('league_id', league.id).eq('season_id', season.id)
    .order('rank', { ascending: true })
  if (error) return errorResponse(400, 'query_failed', error.message)

  const memberIds = (rows ?? []).map((r) => r.user_id)
  const { data: profiles } = memberIds.length > 0
    ? await supabase.from('user_public').select('*').in('id', memberIds)
    : { data: [] }
  const byId = new Map((profiles ?? []).map((p) => [p.id, p]))

  // All-time = every aura point + every completed win, not just this season.
  // all_time_stats is the privacy-safe definer aggregate (league-mates only).
  const allTime = await Promise.all((rows ?? []).map(async (row) => {
    const { data } = await supabase.rpc('all_time_stats', { p_user_id: row.user_id })
    const stats = Array.isArray(data) ? data[0] : data
    return {
      user_id: row.user_id,
      points: (stats as { points?: number } | null)?.points ?? 0,
      wins: (stats as { wins?: number } | null)?.wins ?? 0,
    }
  }))
  allTime.sort((x, y) => y.points - x.points)

  // Race-chart data (§iOS Circle detail): every member's cumulative aura
  // per scored day this season, via the members-only definer RPC — the
  // same shareable tier as standings points.
  const { data: seriesData } = await supabase.rpc('league_week_series', {
    p_league_id: league.id,
    p_season_id: season.id,
  })
  type SeriesRow = { user_id: string; local_date: string; score: number }
  const seriesRows = (seriesData ?? []) as SeriesRow[]
  const seriesDays = [...new Set(seriesRows.map((r) => r.local_date))].sort()
  const cumulativeByUser = new Map<string, number[]>()
  for (const id of memberIds) {
    let cumulative = 0
    cumulativeByUser.set(id, seriesDays.map((day) => {
      cumulative += seriesRows
        .filter((r) => r.user_id === id && r.local_date === day)
        .reduce((sum, r) => sum + r.score, 0)
      return cumulative
    }))
  }

  return json({
    league: { id: league.id, name: league.name, type: league.type },
    season: {
      id: season.id,
      starts_at: season.starts_at,
      ends_at: season.ends_at,
      week_number: weekNumber(new Date(season.starts_at)),
    },
    series_days: seriesDays,
    this_week: (rows ?? []).map((row) => ({
      rank: row.rank,
      user: byId.get(row.user_id) ?? { id: row.user_id },
      points: row.points,
      wins: row.wins,
      losses: row.losses,
      streak: row.streak,
      is_me: row.user_id === userId,
      series: cumulativeByUser.get(row.user_id) ?? [],
    })),
    all_time: allTime.map((entry, index) => ({
      rank: index + 1,
      user: byId.get(entry.user_id) ?? { id: entry.user_id },
      points: entry.points,
      wins: entry.wins,
      is_me: entry.user_id === userId,
    })),
  })
})

function weekNumber(date: Date): number {
  const jan1 = new Date(Date.UTC(date.getUTCFullYear(), 0, 1))
  return Math.ceil(((date.getTime() - jan1.getTime()) / 86400000 + jan1.getUTCDay() + 1) / 7)
}

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
