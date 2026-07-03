// POST /devices — register an APNs token. DELETE /devices — unregister
// (not in backend-plan.md §5 verbatim, which only lists POST, but sign-out
// should stop pushing to a device — added since there's no other way to do
// that).
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'

const app = new Hono().basePath('/devices')

app.post('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  let body: { token?: string; platform?: string }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }
  if (!body.token) return errorResponse(400, 'missing_token', 'token is required.')

  const supabase = createUserClient(c.req.raw)
  // register_device() upserts on the token, not (user_id, token) — the same
  // physical device's token gets reassigned when a different account signs
  // in on it (see the migration comment on device_tokens).
  const { data, error } = await supabase.rpc('register_device', {
    p_token: body.token,
    p_platform: body.platform ?? 'apns',
  })
  if (error) return errorResponse(400, 'register_failed', error.message)
  return json(data, 201)
})

app.delete('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  let body: { token?: string }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }
  if (!body.token) return errorResponse(400, 'missing_token', 'token is required.')

  const supabase = createUserClient(c.req.raw)
  const { error } = await supabase
    .from('device_tokens')
    .delete()
    .eq('user_id', userId)
    .eq('token', body.token)
  if (error) return errorResponse(400, 'unregister_failed', error.message)
  return new Response(null, { status: 204 })
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
