// GET /friends · POST /friends · POST /friends/:id/block (§5 Social).
// Friend rows are edges; either side sees them (RLS), display data resolves
// through user_public only.
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'

const app = new Hono().basePath('/friends')

app.get('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: edges, error } = await supabase.from('friends').select('*')
  if (error) return errorResponse(400, 'query_failed', error.message)

  const otherIds = [...new Set(
    (edges ?? []).map((e) => (e.user_id === userId ? e.friend_id : e.user_id)),
  )]
  const { data: profiles } = otherIds.length > 0
    ? await supabase.from('user_public').select('*').in('id', otherIds)
    : { data: [] }
  const byId = new Map((profiles ?? []).map((p) => [p.id, p]))

  return json((edges ?? []).map((edge) => ({
    id: edge.id,
    status: edge.status,
    since: edge.created_at,
    friend: byId.get(edge.user_id === userId ? edge.friend_id : edge.user_id) ?? null,
  })))
})

app.post('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  let body: { user_id?: string }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }
  if (!body.user_id) return errorResponse(400, 'missing_user_id', 'user_id is required.')

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase
    .from('friends')
    .insert({ user_id: userId, friend_id: body.user_id, status: 'pending' })
    .select('*')
    .single()
  if (error) return errorResponse(400, 'request_failed', error.message)
  return json(data, 201)
})

app.post('/:id/block', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data, error } = await supabase
    .from('friends')
    .update({ status: 'blocked' })
    .eq('id', c.req.param('id'))
    .select('*')
    .maybeSingle()
  if (error) return errorResponse(400, 'update_failed', error.message)
  if (!data) return errorResponse(404, 'not_found', 'No such friendship.')
  return json(data)
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
