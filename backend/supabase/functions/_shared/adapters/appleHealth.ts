// Translates HealthKit samples (as read by the iOS app) into the canonical
// event model. This is the one place that knows HealthKit's type-identifier
// vocabulary — nothing downstream should ever see an HK* string (§6.1).
import { AdapterError, localDateInTimezone, type NormalizedEvent } from './types.ts'

export interface RawAppleHealthSample {
  type_identifier: string
  uuid: string
  start_date: string
  end_date?: string
  value?: number
  unit?: string
  timezone: string
  metadata?: Record<string, unknown>
}

// Deliberately closed: an unmapped identifier is rejected loudly rather than
// silently miscategorized (see B1 architecture note in README.md).
const TYPE_MAP: Record<string, string> = {
  HKQuantityTypeIdentifierStepCount: 'activity',
  HKQuantityTypeIdentifierDistanceWalkingRunning: 'activity',
  HKQuantityTypeIdentifierActiveEnergyBurned: 'activity',
  HKQuantityTypeIdentifierAppleExerciseTime: 'activity',
  HKWorkoutTypeIdentifier: 'activity',
  HKQuantityTypeIdentifierHeartRate: 'heart',
  HKQuantityTypeIdentifierRestingHeartRate: 'heart',
  HKQuantityTypeIdentifierHeartRateVariabilitySDNN: 'recovery',
  HKQuantityTypeIdentifierVO2Max: 'recovery',
  HKCategoryTypeIdentifierSleepAnalysis: 'sleep',
  HKQuantityTypeIdentifierBodyMass: 'body',
  HKQuantityTypeIdentifierBodyFatPercentage: 'body',
  HKQuantityTypeIdentifierHeight: 'body',
  HKQuantityTypeIdentifierDietaryEnergyConsumed: 'meal',
  HKQuantityTypeIdentifierDietaryProtein: 'meal',
}

export function appleHealthAdapter(raw: RawAppleHealthSample): NormalizedEvent {
  const type = TYPE_MAP[raw.type_identifier]
  if (!type) {
    throw new AdapterError(`Unmapped HealthKit type_identifier: ${raw.type_identifier}`)
  }
  if (!raw.uuid) throw new AdapterError('Apple Health sample missing uuid.')
  if (!raw.start_date) throw new AdapterError('Apple Health sample missing start_date.')
  if (!raw.timezone) throw new AdapterError('Apple Health sample missing timezone.')

  // §6.5 category-specific midnight rule: sleep counts toward the day you
  // wake up, so an overnight session (23:15 → 06:45) buckets to end_date's
  // local day. Everything else buckets by start.
  const bucketInstant = type === 'sleep' && raw.end_date ? raw.end_date : raw.start_date

  return {
    source: 'apple_health',
    type,
    start_at: raw.start_date,
    end_at: raw.end_date ?? null,
    value: raw.value ?? null,
    unit: raw.unit ?? null,
    metadata: { ...raw.metadata, type_identifier: raw.type_identifier },
    local_date: localDateInTimezone(bucketInstant, raw.timezone),
    timezone_at_event: raw.timezone,
    // HealthKit sample UUIDs are stable and per-source-unique, so this alone
    // makes re-syncs idempotent (§6.2). Cross-source mirror dedupe against a
    // direct provider (e.g. WHOOP writing back to HealthKit) needs a second
    // source's adapter to compare against — not implemented until one exists.
    source_external_id: raw.uuid,
    is_manual: false,
    dedupe_key: null,
  }
}
