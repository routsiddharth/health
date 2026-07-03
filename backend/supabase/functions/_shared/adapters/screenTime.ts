// Translates an on-device DeviceActivity report-extension aggregate into
// the canonical event model (§10). Deliberately a daily TOTAL, never
// per-app data — a report extension runs sandboxed specifically so raw app
// identifiers never leave the device, and §9 requires fallback/aggregate
// entries to never expose app names either way. There is exactly one number
// here: total screen-on minutes for the window.
import { AdapterError, localDateInTimezone, type NormalizedEvent } from './types.ts'

export interface RawScreenTimeAggregate {
  start_at: string // window start (typically local midnight), client-computed
  end_at: string // window end (typically next local midnight)
  total_minutes: number
  timezone: string
}

export function screenTimeAdapter(raw: RawScreenTimeAggregate): NormalizedEvent {
  if (raw.total_minutes < 0) throw new AdapterError('total_minutes must be non-negative.')
  if (!raw.start_at) throw new AdapterError('Screen Time aggregate missing start_at.')
  if (!raw.timezone) throw new AdapterError('Screen Time aggregate missing timezone.')

  const localDate = localDateInTimezone(raw.start_at, raw.timezone)
  return {
    source: 'screen_time',
    type: 'screen_usage',
    start_at: raw.start_at,
    end_at: raw.end_at ?? null,
    value: raw.total_minutes,
    unit: 'min',
    metadata: {},
    local_date: localDate,
    timezone_at_event: raw.timezone,
    // One aggregate per local day — idempotent re-sync updates it in place
    // rather than duplicating (§6.2), same as every other source.
    source_external_id: `screen-agg-${localDate}`,
    // Device-reported, not user-typed — but also not a third-party-verified
    // API the way WHOOP/HealthKit are (§10: feasibility-gated, honesty-mode
    // fallback allowed). Not flagged is_manual: it's the DeviceActivity
    // API's own aggregate, not a self-report.
    is_manual: false,
    dedupe_key: null,
  }
}
