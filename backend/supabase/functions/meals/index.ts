// POST /meals · GET /meals?from&to (§5, §11).
// Analysis is a stub (StubMealAnalyzer) — see _shared/meal-analyzer.ts.
// Feeds health_events (type='meal') so diet-category scoring (B3) picks up
// logged meals the same way it already does for events ingested directly.
import { Hono } from 'jsr:@hono/hono@^4'
import { createAdminClient, createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'
import { mealAnalyzer } from '../_shared/meal-analyzer.ts'
import { localDateInTimezone } from '../_shared/adapters/types.ts'
import { drainPushOutbox } from '../_shared/push.ts'

const app = new Hono().basePath('/meals')

app.post('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  let body: { photo_path?: string; text?: string; logged_at?: string }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }
  if (!body.photo_path && !body.text) {
    return errorResponse(400, 'empty_meal', 'Provide at least one of photo_path or text.')
  }
  // The client uploads directly to storage under its own folder (RLS-
  // enforced there); this just guards against a caller pointing us at a
  // path they don't own, since the admin client below bypasses that RLS.
  if (body.photo_path && !body.photo_path.startsWith(`${userId}/`)) {
    return errorResponse(400, 'invalid_photo_path', 'photo_path must be under your own folder.')
  }

  const supabase = createUserClient(c.req.raw)
  const admin = createAdminClient()

  const { data: profile } = await supabase.from('users').select('timezone').eq('id', userId).single()
  const timezone = profile?.timezone ?? 'UTC'
  const loggedAt = body.logged_at ?? new Date().toISOString()

  const { data: settings } = await supabase
    .from('privacy_settings').select('retain_meal_photos').eq('user_id', userId).maybeSingle()
  const retainPhotos = settings?.retain_meal_photos ?? true

  let photoPath = body.photo_path ?? null
  if (photoPath && !retainPhotos) {
    // §9 data minimization: store derived data, not the photo, unless the
    // user opted in. Best-effort delete — a failure here shouldn't block
    // logging the meal.
    const { error: removeError } = await admin.storage.from('meal-photos').remove([photoPath])
    if (removeError) console.error(`meal photo cleanup failed: ${removeError.message}`)
    photoPath = null
  }

  const estimate = await mealAnalyzer.analyze({ photoPath: photoPath ?? undefined, text: body.text })

  const { data: meal, error: mealError } = await supabase
    .from('meals')
    .insert({
      user_id: userId,
      photo_path: photoPath,
      logged_at: loggedAt,
      estimate,
      analysis_status: 'stubbed',
      is_manual: true,
    })
    .select('*')
    .single()
  if (mealError || !meal) return errorResponse(400, 'insert_failed', mealError?.message ?? 'Could not log meal.')

  const localDate = localDateInTimezone(loggedAt, timezone)
  const { error: ingestError } = await supabase.rpc('ingest_health_event', {
    p_source: 'manual',
    p_type: 'meal',
    p_start_at: loggedAt,
    p_end_at: null,
    p_value: null,
    p_unit: null,
    p_metadata: { meal_id: meal.id },
    p_local_date: localDate,
    p_timezone_at_event: timezone,
    p_source_external_id: `meal-${meal.id}`,
    p_is_manual: true,
    p_dedupe_key: null,
  })
  if (ingestError) console.error(`meal health_events ingest failed: ${ingestError.message}`)
  else {
    const { error: recomputeError } = await supabase.rpc('recompute_scores', { p_local_date: localDate })
    if (recomputeError) console.error(`recompute_scores(${localDate}) failed: ${recomputeError.message}`)
  }

  await drainPushOutbox(admin, userId)

  return json(meal, 201)
})

app.get('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  const supabase = createUserClient(c.req.raw)
  let query = supabase.from('meals').select('*').eq('user_id', userId).order('logged_at', { ascending: false })
  const from = c.req.query('from')
  const to = c.req.query('to')
  if (from) query = query.gte('logged_at', from)
  if (to) query = query.lte('logged_at', to)

  const { data, error } = await query
  if (error) return errorResponse(400, 'query_failed', error.message)
  return json(data)
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
