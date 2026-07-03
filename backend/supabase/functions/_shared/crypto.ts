// AES-256-GCM for oauth_tokens ciphertext columns (§9: "OAuth tokens
// encrypted at rest, never returned to clients"). Output is
// base64(iv || ciphertext) — GCM's auth tag is already appended to the
// ciphertext by Web Crypto, so no separate tag handling is needed.
const IV_BYTES = 12

async function importKey(): Promise<CryptoKey> {
  const b64 = Deno.env.get('TOKEN_ENCRYPTION_KEY')
  if (!b64) throw new Error('TOKEN_ENCRYPTION_KEY is not set.')
  const raw = Uint8Array.from(atob(b64), (ch) => ch.charCodeAt(0))
  if (raw.length !== 32) throw new Error('TOKEN_ENCRYPTION_KEY must decode to exactly 32 bytes.')
  return crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['encrypt', 'decrypt'])
}

export async function encryptToken(plaintext: string): Promise<string> {
  const key = await importKey()
  const iv = crypto.getRandomValues(new Uint8Array(IV_BYTES))
  const ciphertext = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv },
    key,
    new TextEncoder().encode(plaintext),
  )
  const combined = new Uint8Array(iv.length + ciphertext.byteLength)
  combined.set(iv, 0)
  combined.set(new Uint8Array(ciphertext), iv.length)
  return btoa(String.fromCharCode(...combined))
}

export async function decryptToken(encoded: string): Promise<string> {
  const key = await importKey()
  const combined = Uint8Array.from(atob(encoded), (ch) => ch.charCodeAt(0))
  const iv = combined.slice(0, IV_BYTES)
  const ciphertext = combined.slice(IV_BYTES)
  const plaintext = await crypto.subtle.decrypt({ name: 'AES-GCM', iv }, key, ciphertext)
  return new TextDecoder().decode(plaintext)
}
