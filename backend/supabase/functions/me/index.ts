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
  if ('orb_hue' in body) {
    const hue = body.orb_hue
    if (typeof hue !== 'number' || !Number.isInteger(hue) || hue < 0 || hue >= 360) {
      return errorResponse(400, 'invalid_orb_hue', 'orb_hue must be an integer in [0, 360).')
    }
    patch.orb_hue = hue
  }
  if (Object.keys(patch).length === 0) {
    return errorResponse(400, 'empty_patch', `Provide at least one of: ${PATCHABLE_FIELDS.join(', ')}, orb_hue.`)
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

/** Monday-anchored week window, `weeksAgo` weeks back from the current week. */
function mondayAnchoredWeek(weeksAgo: number): { start: Date; end: Date } {
  const now = new Date()
  const day = (now.getUTCDay() + 6) % 7 // 0 = Monday
  const thisMonday = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() - day))
  const start = new Date(thisMonday.getTime() - weeksAgo * 7 * 24 * 3600 * 1000)
  const end = new Date(start.getTime() + 7 * 24 * 3600 * 1000)
  return { start, end }
}

function isoWeekNumber(date: Date): number {
  const jan1 = new Date(Date.UTC(date.getUTCFullYear(), 0, 1))
  return Math.ceil(((date.getTime() - jan1.getTime()) / 86400000 + jan1.getUTCDay() + 1) / 7)
}

// GET /me/recap?weeks_ago=N — the personal weekly recap (arena-pulse-plan.md
// §12 fix: recaps are individual, not gated behind circle membership). A
// circle rank is included as bonus data ONLY for the current week and ONLY
// if the caller happens to be in one with an active season — never required
// to view a recap.
app.get('/recap', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const weeksAgo = Math.max(0, parseInt(c.req.query('weeks_ago') ?? '0', 10) || 0)
  const { start, end } = mondayAnchoredWeek(weeksAgo)
  const startStr = start.toISOString().slice(0, 10)
  const lastDay = new Date(end.getTime() - 24 * 3600 * 1000)
  const endStr = lastDay.toISOString().slice(0, 10)

  // Freeze any duels that ended so this week's "duels won" is accurate
  // (same lazy-settle model the challenges screen uses on every read).
  await supabase.rpc('settle_due_challenges')

  const [auraRows, sleepRows, earlier, wonRows] = await Promise.all([
    supabase.from('aura_scores').select('score')
      .eq('user_id', userId).gte('local_date', startStr).lte('local_date', endStr),
    supabase.from('daily_scores').select('raw_value')
      .eq('user_id', userId).eq('category', 'sleep')
      .gte('local_date', startStr).lte('local_date', endStr),
    supabase.from('aura_scores').select('id', { count: 'exact', head: true })
      .eq('user_id', userId).lt('local_date', startStr),
    // Duels the caller won that ended inside this week (universal stat —
    // not gated behind circle membership).
    supabase.from('challenges').select('id', { count: 'exact', head: true })
      .eq('winner_id', userId).eq('status', 'completed')
      .gte('ends_at', start.toISOString()).lt('ends_at', end.toISOString()),
  ])

  const auraScores = (auraRows.data ?? []).map((r) => r.score as number)
  const auraTotal = auraScores.reduce((sum, s) => sum + s, 0)
  const bestDay = auraScores.length > 0 ? Math.max(...auraScores) : 0
  const activeDays = auraScores.length
  const duelsWon = wonRows.count ?? 0
  const sleepValues = (sleepRows.data ?? []).map((r) => Number(r.raw_value))
  const avgSleepSeconds = sleepValues.length > 0
    ? Math.round(sleepValues.reduce((a, b) => a + b, 0) / sleepValues.length)
    : null

  // Consecutive-day streak ending at the window's last day (today, for the
  // current week, since it hasn't finished yet).
  const asOfStr = weeksAgo === 0 ? new Date().toISOString().slice(0, 10) : endStr
  const { data: streakRows } = await supabase
    .from('aura_scores').select('local_date')
    .eq('user_id', userId).lte('local_date', asOfStr)
    .order('local_date', { ascending: false }).limit(60)
  const dates = (streakRows ?? []).map((r) => r.local_date as string)
  let streak = 0
  if (dates.length > 0) {
    const newest = new Date(`${dates[0]}T00:00:00Z`)
    const gap = (new Date(`${asOfStr}T00:00:00Z`).getTime() - newest.getTime()) / 86400000
    if (gap < 2.5) {
      streak = 1
      for (let i = 1; i < dates.length; i++) {
        const expected = new Date(newest.getTime() - i * 24 * 3600 * 1000).toISOString().slice(0, 10)
        if (dates[i] === expected) streak++
        else break
      }
    }
  }

  let rank: number | null = null
  let leagueName: string | null = null
  if (weeksAgo === 0) {
    const { data: memberships } = await supabase
      .from('league_members').select('league_id').eq('user_id', userId).limit(1)
    const leagueId = memberships?.[0]?.league_id
    if (leagueId) {
      const { data: season } = await supabase
        .from('seasons').select('*').eq('league_id', leagueId).eq('status', 'active')
        .order('starts_at', { ascending: false }).limit(1).maybeSingle()
      if (season) {
        await supabase.rpc('recompute_standings', { p_league_id: leagueId, p_season_id: season.id })
        const [{ data: mine }, { data: league }] = await Promise.all([
          supabase.from('standings').select('rank')
            .eq('season_id', season.id).eq('user_id', userId).maybeSingle(),
          supabase.from('leagues').select('name').eq('id', leagueId).maybeSingle(),
        ])
        rank = mine?.rank ?? null
        leagueName = league?.name ?? null
      }
    }
  }

  return json({
    weeks_ago: weeksAgo,
    week_number: isoWeekNumber(start),
    starts_at: start.toISOString(),
    ends_at: lastDay.toISOString(),
    has_earlier: (earlier.count ?? 0) > 0,
    me: {
      aura_total: auraTotal,
      rank,
      league_name: leagueName,
      streak_days: streak,
      avg_sleep_seconds: avgSleepSeconds,
      duels_won: duelsWon,
      best_day: bestDay,
      active_days: activeDays,
    },
  })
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
