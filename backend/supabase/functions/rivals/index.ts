// GET /rivals/suggested (arena-pulse-plan.md §6.2) — thin wrapper over the
// suggested_rivals() DEFINER function (friends-not-dueling, shared leagues,
// same score-eligible source, past opponents; self/blocked excluded).
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'

const app = new Hono().basePath('/rivals')

app.get('/suggested', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data, error } = await supabase.rpc('suggested_rivals')
  if (error) return errorResponse(400, 'query_failed', error.message)

  return json((data ?? []).map((row: Record<string, unknown>) => ({
    user: {
      id: row.id,
      display_name: row.display_name,
      handle: row.handle,
      avatar_url: row.avatar_url,
      orb_hue: row.orb_hue,
    },
    reason: row.reason,
  })))
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
