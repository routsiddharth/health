// GET /scores/today · GET /scores?from&to — aura + category breakdown (§5,
// B3). Read path serves precomputed rows (§7: never scan raw events on
// read); /today lazily recomputes once if the day has no aura row yet
// (covers "first open of the day before any new ingest").
import { Hono } from 'jsr:@hono/hono@^4'
import { createAdminClient, createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'
import { drainPushOutbox } from '../_shared/push.ts'

const app = new Hono().basePath('/scores')

interface DailyScoreRow {
  local_date: string
  category: string
  raw_value: number
  baseline: number | null
  normalized_score: number
  is_capped: boolean
}

interface AuraRow {
  local_date: string
  score: number
  breakdown: Record<string, number>
}

/** YYYY-MM-DD "today" in the user's profile timezone (falls back to UTC). */
function localToday(timezone: string): string {
  try {
    return new Date().toLocaleDateString('en-CA', { timeZone: timezone })
  } catch {
    return new Date().toISOString().slice(0, 10)
  }
}

function shiftDate(isoDate: string, days: number): string {
  const d = new Date(`${isoDate}T00:00:00Z`)
  d.setUTCDate(d.getUTCDate() + days)
  return d.toISOString().slice(0, 10)
}

function categoriesPayload(rows: DailyScoreRow[]) {
  return rows.map((r) => ({
    category: r.category,
    raw_value: r.raw_value,
    baseline: r.baseline,
    score: r.normalized_score,
    is_capped: r.is_capped,
  }))
}

app.get('/today', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: profile } = await supabase.from('users').select('timezone').eq('id', userId).single()
  const today = localToday(profile?.timezone ?? 'UTC')
  const yesterday = shiftDate(today, -1)

  let { data: aura } = await supabase
    .from('aura_scores').select('local_date, score, breakdown')
    .eq('user_id', userId).eq('local_date', today).maybeSingle()

  if (!aura) {
    const { error: rpcError } = await supabase.rpc('recompute_scores', { p_local_date: today })
    if (rpcError) return errorResponse(400, 'recompute_failed', rpcError.message)
    ;({ data: aura } = await supabase
      .from('aura_scores').select('local_date, score, breakdown')
      .eq('user_id', userId).eq('local_date', today).maybeSingle())
  }

  const { data: categories, error } = await supabase
    .from('daily_scores')
    .select('local_date, category, raw_value, baseline, normalized_score, is_capped')
    .eq('user_id', userId).eq('local_date', today)
  if (error) return errorResponse(400, 'query_failed', error.message)

  const { data: prior } = await supabase
    .from('aura_scores').select('score')
    .eq('user_id', userId).eq('local_date', yesterday).maybeSingle()

  await drainPushOutbox(createAdminClient(), userId)

  return json({
    local_date: today,
    aura: aura
      ? {
        score: (aura as AuraRow).score,
        delta_from_yesterday: prior ? (aura as AuraRow).score - prior.score : null,
        breakdown: (aura as AuraRow).breakdown,
      }
      : null,
    categories: categoriesPayload((categories ?? []) as DailyScoreRow[]),
  })
})

app.get('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: profile } = await supabase.from('users').select('timezone').eq('id', userId).single()
  const to = c.req.query('to') ?? localToday(profile?.timezone ?? 'UTC')
  const from = c.req.query('from') ?? shiftDate(to, -13)

  const [{ data: auras, error: auraError }, { data: dailies, error: dailyError }] = await Promise.all([
    supabase.from('aura_scores').select('local_date, score, breakdown')
      .eq('user_id', userId).gte('local_date', from).lte('local_date', to)
      .order('local_date', { ascending: true }),
    supabase.from('daily_scores')
      .select('local_date, category, raw_value, baseline, normalized_score, is_capped')
      .eq('user_id', userId).gte('local_date', from).lte('local_date', to)
      .order('local_date', { ascending: true }),
  ])
  if (auraError || dailyError) {
    return errorResponse(400, 'query_failed', (auraError ?? dailyError)!.message)
  }

  const byDate = new Map<string, { aura: object | null; categories: DailyScoreRow[] }>()
  for (const aura of (auras ?? []) as AuraRow[]) {
    byDate.set(aura.local_date, {
      aura: { score: aura.score, breakdown: aura.breakdown },
      categories: [],
    })
  }
  for (const row of (dailies ?? []) as DailyScoreRow[]) {
    const day = byDate.get(row.local_date) ?? { aura: null, categories: [] }
    day.categories.push(row)
    byDate.set(row.local_date, day)
  }

  const days = [...byDate.entries()]
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([localDate, day]) => ({
      local_date: localDate,
      aura: day.aura,
      categories: categoriesPayload(day.categories),
    }))

  return json({ from, to, days })
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
