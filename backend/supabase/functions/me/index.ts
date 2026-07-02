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
  if (Object.keys(patch).length === 0) {
    return errorResponse(400, 'empty_patch', `Provide at least one of: ${PATCHABLE_FIELDS.join(', ')}.`)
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
