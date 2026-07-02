import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2'

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!
const SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!

// Scoped to the caller's JWT: every query goes through RLS as that user.
// This is the client every handler should use unless it specifically needs
// to bypass RLS (see createAdminClient below).
export function createUserClient(req: Request): SupabaseClient {
  const authHeader = req.headers.get('Authorization') ?? ''
  return createClient(SUPABASE_URL, ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  })
}

// No caller identity yet — used only for the sign-in call itself
// (auth.signInWithIdToken), before we have a session to forward.
export function createAnonClient(): SupabaseClient {
  return createClient(SUPABASE_URL, ANON_KEY, { auth: { persistSession: false } })
}

// Bypasses RLS. Only for: provisioning during signup, account deletion via
// the admin API, webhook/service-to-service writes, and reading
// service_role-only tables like oauth_tokens. Never construct this from
// data the caller controls.
export function createAdminClient(): SupabaseClient {
  return createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
    auth: { persistSession: false },
  })
}

export async function getAuthedUserId(req: Request): Promise<string | null> {
  const client = createUserClient(req)
  const { data, error } = await client.auth.getUser()
  if (error || !data.user) return null
  return data.user.id
}
