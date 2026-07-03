// Signed OAuth `state` param. A provider's callback (e.g. WHOOP redirecting
// the browser back to us) arrives with no Supabase session — state is the
// only way to recover which user started the flow. HMAC-SHA256 over a small
// JSON payload; not a JWT, since we own both ends and don't need standard
// claims or a library for this.
const STATE_TTL_MS = 10 * 60 * 1000 // 10 minutes — long enough for a real consent screen

async function hmacKey(): Promise<CryptoKey> {
  const secret = Deno.env.get('OAUTH_STATE_SECRET')
  if (!secret) throw new Error('OAUTH_STATE_SECRET is not set.')
  return crypto.subtle.importKey(
    'raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign', 'verify'],
  )
}

function toBase64Url(bytes: Uint8Array): string {
  let binary = ''
  for (const byte of bytes) binary += String.fromCharCode(byte)
  return btoa(binary).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '')
}

function fromBase64Url(value: string): Uint8Array {
  const padded = value.replaceAll('-', '+').replaceAll('_', '/')
    .padEnd(value.length + ((4 - (value.length % 4)) % 4), '=')
  return Uint8Array.from(atob(padded), (ch) => ch.charCodeAt(0))
}

export async function signOAuthState(userId: string, source: string): Promise<string> {
  const payload = JSON.stringify({ userId, source, issuedAt: Date.now() })
  const key = await hmacKey()
  const signature = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(payload))
  return `${toBase64Url(new TextEncoder().encode(payload))}.${toBase64Url(new Uint8Array(signature))}`
}

// Returns the user id if `state` is a validly signed, non-expired token for
// the expected source; null otherwise (bad signature, expired, wrong
// source, malformed).
export async function verifyOAuthState(state: string, expectedSource: string): Promise<string | null> {
  const [payloadB64, signatureB64] = state.split('.')
  if (!payloadB64 || !signatureB64) return null

  const key = await hmacKey()
  const payloadBytes = fromBase64Url(payloadB64)
  const valid = await crypto.subtle.verify(
    'HMAC', key, fromBase64Url(signatureB64), payloadBytes,
  )
  if (!valid) return null

  let parsed: { userId?: string; source?: string; issuedAt?: number }
  try {
    parsed = JSON.parse(new TextDecoder().decode(payloadBytes))
  } catch {
    return null
  }

  if (!parsed.userId || parsed.source !== expectedSource) return null
  if (typeof parsed.issuedAt !== 'number' || Date.now() - parsed.issuedAt > STATE_TTL_MS) return null

  return parsed.userId
}
