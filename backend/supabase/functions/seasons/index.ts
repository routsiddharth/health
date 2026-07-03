// GET /seasons/:id/recap (§5, B5) — raw stats for the weekly recap card.
// Returns numbers only; the client owns copywriting/formatting. Redaction by
// construction: aura totals, rank, streak, and the caller's OWN avg sleep —
// nothing about other members beyond league rank (§9 share-card rules).
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'

const app = new Hono().basePath('/seasons')

app.get('/:id/recap', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: season } = await supabase
    .from('seasons').select('*').eq('id', c.req.param('id')).maybeSingle()
  if (!season) return errorResponse(404, 'not_found', 'No such season (or not a member).')

  const { data: league } = await supabase
    .from('leagues').select('id, name').eq('id', season.league_id).maybeSingle()

  await supabase.rpc('settle_due_challenges')
  await supabase.rpc('recompute_standings', {
    p_league_id: season.league_id,
    p_season_id: season.id,
  })

  const { data: mine } = await supabase
    .from('standings').select('*')
    .eq('season_id', season.id).eq('user_id', userId)
    .maybeSingle()

  const start = season.starts_at.slice(0, 10)
  const end = season.ends_at.slice(0, 10)
  // Caller's own average nightly sleep across the season window.
  const { data: sleepRows } = await supabase
    .from('daily_scores')
    .select('raw_value')
    .eq('user_id', userId).eq('category', 'sleep')
    .gte('local_date', start).lte('local_date', end)
  const sleepValues = (sleepRows ?? []).map((r) => Number(r.raw_value))
  const avgSleepSeconds = sleepValues.length > 0
    ? Math.round(sleepValues.reduce((a, b) => a + b, 0) / sleepValues.length)
    : null

  const startDate = new Date(season.starts_at)
  const jan1 = new Date(Date.UTC(startDate.getUTCFullYear(), 0, 1))
  const weekNumber = Math.ceil(
    ((startDate.getTime() - jan1.getTime()) / 86400000 + jan1.getUTCDay() + 1) / 7,
  )

  return json({
    season_id: season.id,
    league_name: league?.name ?? null,
    week_number: weekNumber,
    starts_at: season.starts_at,
    ends_at: season.ends_at,
    me: {
      aura_total: mine?.points ?? 0,
      rank: mine?.rank ?? null,
      streak_days: mine?.streak ?? 0,
      avg_sleep_seconds: avgSleepSeconds,
    },
  })
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
