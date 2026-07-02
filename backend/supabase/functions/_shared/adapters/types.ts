// The canonical shape every adapter produces — matches the
// ingest_health_event() RPC params 1:1 (see migrations/20260702120200_health_events.sql).
export interface NormalizedEvent {
  source: string
  type: string
  start_at: string
  end_at: string | null
  value: number | null
  unit: string | null
  metadata: Record<string, unknown>
  local_date: string
  timezone_at_event: string
  source_external_id: string | null
  is_manual: boolean
  dedupe_key: string | null
}

export class AdapterError extends Error {}

// Local-day bucket for a UTC instant, in a given IANA timezone (§6.5).
// Deliberately computed once at ingestion time and stored, not re-derived
// from start_at at query time — that would silently shift under DST/travel.
export function localDateInTimezone(isoInstant: string, timezone: string): string {
  const formatter = new Intl.DateTimeFormat('en-CA', {
    timeZone: timezone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  })
  return formatter.format(new Date(isoInstant))
}
