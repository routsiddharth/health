// GET /timeline?from&to — normalized events for the caller, bucketed by
// local_date (§4.2), not UTC start_at.
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'

const app = new Hono().basePath('/timeline')
const MAX_ROWS = 1000
const DEFAULT_WINDOW_DAYS = 14

app.get('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  const to = c.req.query('to') ?? new Date().toISOString().slice(0, 10)
  const from = c.req.query('from') ??
    new Date(Date.parse(to) - DEFAULT_WINDOW_DAYS * 86_400_000).toISOString().slice(0, 10)

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase
    .from('health_events')
    .select('*')
    .eq('user_id', userId)
    .gte('local_date', from)
    .lte('local_date', to)
    .order('start_at', { ascending: false })
    .limit(MAX_ROWS)

  if (error) return errorResponse(400, 'query_failed', error.message)
  return json({ from, to, events: data })
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
