// Thin WHOOP v2 REST client: OAuth token exchange/refresh (encrypted at
// rest via _shared/crypto.ts, per §9) plus the handful of GET endpoints
// WhoopAdapter needs. Base URL and token endpoint confirmed against WHOOP's
// current API docs (developer.whoop.com/api) — verify against the
// dashboard/docs before relying on this against production WHOOP.
import { createAdminClient } from './supabase-clients.ts'
import { encryptToken, decryptToken } from './crypto.ts'

const API_BASE = 'https://api.prod.whoop.com/developer/v2'
const TOKEN_URL = 'https://api.prod.whoop.com/oauth/oauth2/token'
export const WHOOP_AUTHORIZE_URL = 'https://api.prod.whoop.com/oauth/oauth2/auth'
export const WHOOP_SCOPES = [
  'read:recovery', 'read:cycles', 'read:workout',
  'read:sleep', 'read:profile', 'read:body_measurement',
  'offline', // required for WHOOP to issue a refresh_token
].join(' ')

interface TokenResponse {
  access_token: string
  refresh_token?: string
  expires_in: number
  token_type: string
}

async function tokenRequest(body: URLSearchParams): Promise<TokenResponse> {
  const res = await fetch(TOKEN_URL, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body,
  })
  if (!res.ok) throw new Error(`WHOOP token request failed: ${res.status} ${await res.text()}`)
  return res.json()
}

export function exchangeCodeForTokens(code: string): Promise<TokenResponse> {
  return tokenRequest(new URLSearchParams({
    grant_type: 'authorization_code',
    code,
    client_id: Deno.env.get('WHOOP_CLIENT_ID')!,
    client_secret: Deno.env.get('WHOOP_CLIENT_SECRET')!,
    redirect_uri: Deno.env.get('WHOOP_REDIRECT_URI')!,
  }))
}

function refreshTokens(refreshToken: string): Promise<TokenResponse> {
  return tokenRequest(new URLSearchParams({
    grant_type: 'refresh_token',
    refresh_token: refreshToken,
    client_id: Deno.env.get('WHOOP_CLIENT_ID')!,
    client_secret: Deno.env.get('WHOOP_CLIENT_SECRET')!,
    scope: 'offline',
  }))
}

// WHOOP may omit refresh_token on a refresh response (some providers only
// send it once) — keep the prior one when that happens.
export async function storeTokens(
  connectionId: string, tokens: TokenResponse, priorRefreshToken?: string,
): Promise<void> {
  const refreshToken = tokens.refresh_token ?? priorRefreshToken
  if (!refreshToken) throw new Error('No refresh_token to store (missing offline scope?).')

  const admin = createAdminClient()
  await admin.from('oauth_tokens').upsert({
    connection_id: connectionId,
    access_token_ciphertext: await encryptToken(tokens.access_token),
    refresh_token_ciphertext: await encryptToken(refreshToken),
    expires_at: new Date(Date.now() + tokens.expires_in * 1000).toISOString(),
    scopes: WHOOP_SCOPES.split(' '),
  }, { onConflict: 'connection_id' })
}

const REFRESH_BUFFER_MS = 60_000

// Refreshes inline if the stored token is expired/near-expiry — no separate
// scheduled job, same lazy shape as the rest of this project (§13 B7 lists a
// "token refresh job", but there's no queue to run it in; doing it on demand
// is equivalent and simpler for V1).
export async function getValidAccessToken(connectionId: string): Promise<string> {
  const admin = createAdminClient()
  const { data: row, error } = await admin
    .from('oauth_tokens')
    .select('access_token_ciphertext, refresh_token_ciphertext, expires_at')
    .eq('connection_id', connectionId)
    .single()
  if (error || !row) throw new Error('No stored WHOOP tokens for this connection.')

  const expiresAt = row.expires_at ? Date.parse(row.expires_at) : 0
  if (Date.now() < expiresAt - REFRESH_BUFFER_MS) {
    return decryptToken(row.access_token_ciphertext)
  }

  const refreshToken = await decryptToken(row.refresh_token_ciphertext)
  const refreshed = await refreshTokens(refreshToken)
  await storeTokens(connectionId, refreshed, refreshToken)
  return refreshed.access_token
}

async function whoopGet<T>(accessToken: string, path: string): Promise<T> {
  const res = await fetch(`${API_BASE}${path}`, { headers: { Authorization: `Bearer ${accessToken}` } })
  if (!res.ok) throw new Error(`WHOOP API ${path} failed: ${res.status} ${await res.text()}`)
  return res.json()
}

export function fetchProfile(accessToken: string) {
  return whoopGet<{ user_id: number; email: string; first_name: string; last_name: string }>(
    accessToken, '/user/profile/basic',
  )
}

export function fetchBodyMeasurement(accessToken: string) {
  return whoopGet<{ height_meter?: number; weight_kilogram?: number; max_heart_rate?: number }>(
    accessToken, '/user/measurement/body',
  )
}

interface Collection<T> { records: T[]; next_token?: string }

function fetchCollection<T>(accessToken: string, resource: string, start?: string, end?: string) {
  const query = new URLSearchParams()
  if (start) query.set('start', start)
  if (end) query.set('end', end)
  const qs = query.toString() ? `?${query}` : ''
  return whoopGet<Collection<T>>(accessToken, `/${resource}${qs}`)
}

export const fetchRecoveryCollection = <T>(accessToken: string, start?: string, end?: string) =>
  fetchCollection<T>(accessToken, 'recovery', start, end)

export const fetchSleepCollection = <T>(accessToken: string, start?: string, end?: string) =>
  fetchCollection<T>(accessToken, 'activity/sleep', start, end)

export const fetchWorkoutCollection = <T>(accessToken: string, start?: string, end?: string) =>
  fetchCollection<T>(accessToken, 'activity/workout', start, end)

export function fetchSleepById<T>(accessToken: string, id: string) {
  return whoopGet<T>(accessToken, `/activity/sleep/${id}`)
}

export function fetchWorkoutById<T>(accessToken: string, id: string) {
  return whoopGet<T>(accessToken, `/activity/workout/${id}`)
}
