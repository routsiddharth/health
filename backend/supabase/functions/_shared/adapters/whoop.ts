// Translates WHOOP v2 API responses into the canonical event model (§6.1,
// §10). WHOOP gives a numeric UTC offset (sleep/workout) or nothing at all
// (recovery/body measurement) — not an IANA zone — so callers pass the
// connection owner's `users.timezone` explicitly, same convention as
// ManualAdapter.
//
// Reuses the exact `metadata.type_identifier`/`metadata.stage` sentinels
// AppleHealthAdapter uses, because recompute_scores() (B3) filters recovery/
// sleep raw values by those exact strings — this is what "adding a provider
// doesn't change downstream" (§6.1) means in practice for the categories
// where the shapes line up.
//
// Known, deliberate gap: WHOOP has no step count — 'activity' here is
// strain-based (metadata.type_identifier = 'WhoopStrain'), which the B3
// scoring formula does NOT recognize (it's step-count-only). The event
// ingests correctly and appears on the timeline; making the activity score
// recognize strain as an alternate signal is scoring-model work, out of
// scope for B7 (see README).
import { localDateInTimezone, type NormalizedEvent } from './types.ts'

export interface WhoopRecovery {
  updated_at: string
  score?: { hrv_rmssd_milli?: number; resting_heart_rate?: number; recovery_score?: number }
}

export function whoopRecoveryAdapter(raw: WhoopRecovery, timezone: string): NormalizedEvent | null {
  const hrv = raw.score?.hrv_rmssd_milli
  if (hrv == null) return null // unscored cycle (score_state != 'SCORED') — nothing to ingest yet
  return {
    source: 'whoop',
    type: 'recovery',
    start_at: raw.updated_at,
    end_at: null,
    value: hrv,
    unit: 'ms',
    metadata: {
      type_identifier: 'HKQuantityTypeIdentifierHeartRateVariabilitySDNN',
      recovery_score: raw.score?.recovery_score ?? null,
      resting_heart_rate: raw.score?.resting_heart_rate ?? null,
    },
    local_date: localDateInTimezone(raw.updated_at, timezone),
    timezone_at_event: timezone,
    source_external_id: null,
    is_manual: false,
    dedupe_key: null,
  }
}

export interface WhoopSleep {
  id: string
  start: string
  end: string
  score?: {
    stage_summary?: {
      total_light_sleep_time_milli?: number
      total_slow_wave_sleep_time_milli?: number
      total_rem_sleep_time_milli?: number
    }
  }
}

export function whoopSleepAdapter(raw: WhoopSleep, timezone: string): NormalizedEvent | null {
  const stages = raw.score?.stage_summary
  if (!stages) return null
  const asleepMilli =
    (stages.total_light_sleep_time_milli ?? 0) +
    (stages.total_slow_wave_sleep_time_milli ?? 0) +
    (stages.total_rem_sleep_time_milli ?? 0)
  if (asleepMilli <= 0) return null

  return {
    source: 'whoop',
    type: 'sleep',
    start_at: raw.start,
    end_at: raw.end,
    value: asleepMilli / 1000,
    unit: 's',
    // 'asleepWhoop' deliberately starts with "asleep" — recompute_scores'
    // `like 'asleep%'` filter matches it the same way it matches Apple
    // Health's `asleepCore`/`asleepDeep`/`asleepREM`.
    metadata: { stage: 'asleepWhoop' },
    local_date: localDateInTimezone(raw.end, timezone),
    timezone_at_event: timezone,
    source_external_id: raw.id,
    is_manual: false,
    dedupe_key: null,
  }
}

export interface WhoopWorkout {
  id: string
  start: string
  end: string
  score?: { strain?: number; average_heart_rate?: number }
}

export function whoopWorkoutAdapter(raw: WhoopWorkout, timezone: string): NormalizedEvent[] {
  if (!raw.score) return []
  const events: NormalizedEvent[] = []

  if (raw.score.strain != null) {
    events.push({
      source: 'whoop',
      type: 'activity',
      start_at: raw.start,
      end_at: raw.end,
      value: raw.score.strain,
      unit: 'strain',
      metadata: { type_identifier: 'WhoopStrain' },
      local_date: localDateInTimezone(raw.start, timezone),
      timezone_at_event: timezone,
      source_external_id: raw.id,
      is_manual: false,
      dedupe_key: null,
    })
  }

  if (raw.score.average_heart_rate != null) {
    events.push({
      source: 'whoop',
      type: 'heart',
      start_at: raw.start,
      end_at: raw.end,
      value: raw.score.average_heart_rate,
      unit: 'bpm',
      metadata: { type_identifier: 'HKQuantityTypeIdentifierHeartRate' },
      local_date: localDateInTimezone(raw.start, timezone),
      timezone_at_event: timezone,
      source_external_id: `${raw.id}-hr`,
      is_manual: false,
      dedupe_key: null,
    })
  }

  return events
}

export interface WhoopBodyMeasurement {
  height_meter?: number
  weight_kilogram?: number
}

// Not time-series — WHOOP only exposes the current snapshot, so this
// ingests at pull time (`fetchedAt`), same treatment Apple Health's
// BodyMass/Height get when read from a single HealthKit query.
export function whoopBodyMeasurementAdapter(
  raw: WhoopBodyMeasurement, timezone: string, fetchedAt: string,
): NormalizedEvent[] {
  const events: NormalizedEvent[] = []
  const localDate = localDateInTimezone(fetchedAt, timezone)

  if (raw.height_meter != null) {
    events.push({
      source: 'whoop', type: 'body', start_at: fetchedAt, end_at: null,
      value: raw.height_meter, unit: 'm',
      metadata: { type_identifier: 'HKQuantityTypeIdentifierHeight' },
      local_date: localDate, timezone_at_event: timezone,
      source_external_id: `whoop-height-${localDate}`, is_manual: false, dedupe_key: null,
    })
  }
  if (raw.weight_kilogram != null) {
    events.push({
      source: 'whoop', type: 'body', start_at: fetchedAt, end_at: null,
      value: raw.weight_kilogram, unit: 'kg',
      metadata: { type_identifier: 'HKQuantityTypeIdentifierBodyMass' },
      local_date: localDate, timezone_at_event: timezone,
      source_external_id: `whoop-weight-${localDate}`, is_manual: false, dedupe_key: null,
    })
  }
  return events
}
