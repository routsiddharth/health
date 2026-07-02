// Translates user-entered data (weight, a meal note, a manual sleep log)
// into the canonical event model. Anti-cheat/fairness treats these
// differently from verified syncs (is_manual=true) — see §6.7, §7.
import { AdapterError, localDateInTimezone, type NormalizedEvent } from './types.ts'

const ALLOWED_TYPES = new Set([
  'sleep', 'recovery', 'activity', 'heart', 'screen_usage', 'meal', 'body', 'lab', 'medication',
])

export interface RawManualEntry {
  type?: string
  start_at?: string
  end_at?: string
  value?: number
  unit?: string
  timezone: string
  metadata?: Record<string, unknown>
  // Required, not optional: manual entries have no provider-issued id, so
  // this is the only idempotency key a retried submission has (§6.2).
  client_event_id?: string
}

export function manualAdapter(raw: RawManualEntry): NormalizedEvent {
  if (!raw.type || !ALLOWED_TYPES.has(raw.type)) {
    throw new AdapterError(`Invalid or missing manual entry type: ${raw.type}`)
  }
  if (!raw.start_at) throw new AdapterError('Manual entry missing start_at.')
  if (!raw.timezone) throw new AdapterError('Manual entry missing timezone.')
  if (!raw.client_event_id) throw new AdapterError('Manual entry missing client_event_id.')

  // Same §6.5 midnight rule as the Apple adapter: sleep buckets to the
  // wake day (end_at's local day) so overnight logs score correctly.
  const bucketInstant = raw.type === 'sleep' && raw.end_at ? raw.end_at : raw.start_at

  return {
    source: 'manual',
    type: raw.type,
    start_at: raw.start_at,
    end_at: raw.end_at ?? null,
    value: raw.value ?? null,
    unit: raw.unit ?? null,
    metadata: raw.metadata ?? {},
    local_date: localDateInTimezone(bucketInstant, raw.timezone),
    timezone_at_event: raw.timezone,
    source_external_id: raw.client_event_id,
    is_manual: true,
    dedupe_key: null,
  }
}
