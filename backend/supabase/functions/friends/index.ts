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
    // Which side of a pending edge the caller is on — the People screen's
    // Requests segment buckets by this (incoming = needs my decision).
    direction: edge.user_id === userId ? 'outgoing' : 'incoming',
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

// §6.2: only the recipient (friend_id) of a still-pending request may
// accept/decline it — today only invite-redeem reaches 'accepted'; this
// fills the gap for direct friend requests raised via People·Find.
app.post('/:id/accept', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: edge } = await supabase.from('friends').select('*').eq('id', c.req.param('id')).maybeSingle()
  if (!edge) return errorResponse(404, 'not_found', 'No such friend request.')
  if (edge.status !== 'pending' || edge.friend_id !== userId) {
    return errorResponse(409, 'invalid_transition', 'Only the recipient of a pending request can accept it.')
  }

  const { data, error } = await supabase
    .from('friends').update({ status: 'accepted' }).eq('id', edge.id).select('*').single()
  if (error) return errorResponse(400, 'update_failed', error.message)
  return json(data)
})

app.post('/:id/decline', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: edge } = await supabase.from('friends').select('*').eq('id', c.req.param('id')).maybeSingle()
  if (!edge) return errorResponse(404, 'not_found', 'No such friend request.')
  if (edge.status !== 'pending' || edge.friend_id !== userId) {
    return errorResponse(409, 'invalid_transition', 'Only the recipient of a pending request can decline it.')
  }

  const { error } = await supabase.from('friends').delete().eq('id', edge.id)
  if (error) return errorResponse(400, 'delete_failed', error.message)
  return new Response(null, { status: 204 })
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
