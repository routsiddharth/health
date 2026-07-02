// POST /invites · GET /invites/:code (unauth preview) · POST /invites/:code/redeem
// (§5 Social). verify_jwt is OFF for this function (config.toml) because the
// preview must work pre-onboarding from a shared link; POST/redeem enforce
// auth in-handler. The preview reads via the admin client and returns a
// REDACTED shape — inviter display fields only, never ids or health data
// (§9 third-party-link boundary).
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, createAdminClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'

const app = new Hono().basePath('/invites')

const CODE_ALPHABET = 'abcdefghjkmnpqrstuvwxyz23456789' // no 0/O/1/l/i
function generateCode(length = 8): string {
  const bytes = crypto.getRandomValues(new Uint8Array(length))
  return [...bytes].map((b) => CODE_ALPHABET[b % CODE_ALPHABET.length]).join('')
}

const DEFAULT_CATEGORIES = ['sleep', 'activity', 'recovery', 'diet', 'screen']

app.post('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  let body: { type?: string; payload?: Record<string, unknown> } = {}
  try {
    if (c.req.header('content-length') !== '0') body = await c.req.json()
  } catch {
    // empty body is fine — defaults apply
  }
  const type = body.type ?? 'duel'
  if (!['duel', 'league'].includes(type)) {
    return errorResponse(400, 'invalid_type', 'type must be duel or league.')
  }

  const supabase = createUserClient(c.req.raw)
  const { data, error } = await supabase
    .from('invites')
    .insert({
      code: generateCode(),
      inviter_id: userId,
      type,
      payload: body.payload ?? {},
      expires_at: new Date(Date.now() + 7 * 24 * 3600 * 1000).toISOString(),
    })
    .select('*')
    .single()
  if (error) return errorResponse(400, 'create_failed', error.message)

  return json({ ...data, url: `healthleague.app/i/${data.code}` }, 201)
})

// Unauthenticated preview — what the recipient sees before onboarding.
app.get('/:code', async (c) => {
  const admin = createAdminClient()
  const { data: invite, error } = await admin
    .from('invites')
    .select('code, type, expires_at, redeemed_at, inviter_id')
    .eq('code', c.req.param('code'))
    .maybeSingle()
  if (error) return errorResponse(400, 'query_failed', error.message)
  if (!invite) return errorResponse(404, 'not_found', 'No such invite.')

  const { data: inviter } = await admin
    .from('user_public')
    .select('display_name, handle, avatar_url')
    .eq('id', invite.inviter_id)
    .single()

  return json({
    code: invite.code,
    type: invite.type,
    inviter: {
      display_name: inviter?.display_name ?? null,
      handle: inviter?.handle ?? null,
      avatar_url: inviter?.avatar_url ?? null,
    },
    expires_at: invite.expires_at,
    redeemed: invite.redeemed_at !== null,
  })
})

app.post('/:code/redeem', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()

  // Admin client: the redeemer isn't the inviter, so RLS would hide the
  // invite row from them — validation happens here instead.
  const admin = createAdminClient()
  const { data: invite, error: inviteError } = await admin
    .from('invites')
    .select('*')
    .eq('code', c.req.param('code'))
    .maybeSingle()

  if (inviteError) return errorResponse(400, 'query_failed', inviteError.message)
  if (!invite) return errorResponse(404, 'not_found', 'No such invite.')
  if (invite.redeemed_at) return errorResponse(409, 'already_redeemed', 'This invite was already used.')
  if (new Date(invite.expires_at) < new Date()) {
    return errorResponse(410, 'expired', 'This invite has expired.')
  }
  if (invite.inviter_id === userId) {
    return errorResponse(400, 'self_redeem', "You can't redeem your own invite.")
  }

  // Friendship (accepted immediately — redeeming a shared link IS consent).
  const { error: friendError } = await admin
    .from('friends')
    .upsert(
      { user_id: invite.inviter_id, friend_id: userId, status: 'accepted' },
      { onConflict: 'user_id,friend_id' },
    )
  if (friendError) return errorResponse(400, 'redeem_failed', friendError.message)

  // Duel invites start the matchup right away (social-plan: "joining
  // creates the matchup immediately after onboarding").
  let challenge = null
  if (invite.type === 'duel') {
    const payload = invite.payload as { type?: string; categories?: string[] }
    const days = payload.type === 'daily' ? 1 : payload.type === 'monthly' ? 30 : 7
    const { data, error } = await admin
      .from('challenges')
      .insert({
        type: payload.type && ['daily', 'weekly', 'monthly'].includes(payload.type)
          ? payload.type
          : 'weekly',
        a_user_id: invite.inviter_id,
        b_user_id: userId,
        categories: payload.categories ?? DEFAULT_CATEGORIES,
        starts_at: new Date().toISOString(),
        ends_at: new Date(Date.now() + days * 24 * 3600 * 1000).toISOString(),
        status: 'active',
      })
      .select('*')
      .single()
    if (error) return errorResponse(400, 'redeem_failed', error.message)
    challenge = data
  }

  await admin
    .from('invites')
    .update({ redeemed_by: userId, redeemed_at: new Date().toISOString() })
    .eq('id', invite.id)

  return json({ challenge, friend_status: 'accepted' })
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
