// GET /users/search?q= (arena-pulse-plan.md §6.2) — handle / display-name
// prefix search, user_public projection only (no email/phone lookup, §6.6).
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'

const app = new Hono().basePath('/users')

app.get('/search', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  // Strip characters meaningful to PostgREST's filter grammar (`,.()*`)
  // before interpolating into .or() — a search box has no business sending
  // those, and this keeps the filter string well-formed no matter what a
  // client sends.
  const q = (c.req.query('q') ?? '').trim().replace(/[,.()*]/g, '').slice(0, 60)
  if (q.length === 0) return json([])

  const supabase = createUserClient(c.req.raw)

  const { data: allowed, error: rateError } = await supabase
    .rpc('check_rate_limit', { p_action: 'user_search', p_limit: 30, p_window: '1 minute' })
  if (rateError) return errorResponse(400, 'rate_check_failed', rateError.message)
  if (!allowed) return errorResponse(429, 'rate_limited', 'Too many searches — try again shortly.')

  const { data, error } = await supabase
    .from('user_public')
    .select('*')
    .neq('id', userId)
    .or(`handle.ilike.${q}%,display_name.ilike.%${q}%`)
    .limit(20)
  if (error) return errorResponse(400, 'query_failed', error.message)

  return json(data ?? [])
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
