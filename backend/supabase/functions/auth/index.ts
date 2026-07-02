// POST /auth/apple — exchange a native Sign in with Apple identity token for
// a Supabase session. See supabase/migrations/20260702120100_identity_and_connections.sql
// for how the public.users profile row gets provisioned.
import { Hono } from 'jsr:@hono/hono@^4'
import { createClient } from 'npm:@supabase/supabase-js@2'
import { createAnonClient } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse } from '../_shared/responses.ts'

const app = new Hono().basePath('/auth')

interface ApplePayload {
  identity_token?: string
  nonce?: string
  // Only present on the very first native authorization — Apple never sends
  // the name again, and it is not part of the identity token's claims.
  given_name?: string
  family_name?: string
}

app.post('/apple', async (c) => {
  let payload: ApplePayload
  try {
    payload = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }

  if (!payload.identity_token) {
    return errorResponse(400, 'missing_identity_token', 'identity_token is required.')
  }

  const supabase = createAnonClient()
  const { data, error } = await supabase.auth.signInWithIdToken({
    provider: 'apple',
    token: payload.identity_token,
    nonce: payload.nonce,
    options: {
      data: {
        given_name: payload.given_name,
        family_name: payload.family_name,
      },
    },
  })

  if (error || !data.session || !data.user) {
    return errorResponse(401, 'apple_sign_in_failed', error?.message ?? 'Apple sign-in failed.')
  }

  // Session-scoped client so this read goes through the same RLS path a
  // subsequent GET /me would use.
  const scoped = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_ANON_KEY')!,
    { global: { headers: { Authorization: `Bearer ${data.session.access_token}` } } },
  )
  const { data: profile, error: profileError } = await scoped
    .from('users')
    .select('*')
    .eq('id', data.user.id)
    .single()

  if (profileError || !profile) {
    // Trigger races are not expected (it runs synchronously on auth.users
    // insert), but fail loudly rather than returning a session with no profile.
    return errorResponse(500, 'profile_missing', 'Signed in but profile row was not found.')
  }

  return json({
    session: {
      access_token: data.session.access_token,
      refresh_token: data.session.refresh_token,
      expires_at: data.session.expires_at,
      token_type: data.session.token_type,
    },
    user: profile,
  })
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
