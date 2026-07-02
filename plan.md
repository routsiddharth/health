# Integrated Health Platform Technical Plan

## Summary

Build an iOS-first health platform that aggregates Apple Health, Screen Time, diet, WHOOP, and other health signals into one private normalized timeline. V1 should prioritize low-friction data capture and reliable sync over social features.

Use SwiftUI for the iOS app and a small backend for account sync, OAuth integrations, food analysis, consent records, and normalized health data storage.

## Data Collection Priorities

- Apple Health is the default ingestion hub.
  - Use HealthKit for steps, workouts, sleep, heart rate, HRV, resting heart rate, active energy, weight/body metrics, and nutrition where available.
  - Request permissions in phases instead of asking for every HealthKit type at once.
  - Use observer queries, anchored queries, and background delivery for low-friction sync.

- Screen Time is a parallel feasibility track.
  - Use Apple's Screen Time frameworks: `FamilyControls`, `DeviceActivity`, and `ManagedSettings`.
  - Request the required Family Controls entitlement early.
  - Treat the API as privacy-preserving and constrained; do not assume arbitrary raw app usage logs are available.
  - Add screenshot/OCR or manual weekly check-ins as a fallback if entitlement or data access is too limited.

- Diet should be captured with the least typing possible.
  - V1: photo upload or camera capture, AI meal estimate, user correction, save.
  - Also support text/voice meal entry, barcode scan, saved frequent meals, and nutrition imported from Apple Health.
  - Store original food photos only with explicit user consent; otherwise store derived nutrition data.

- WHOOP should be the first direct wearable integration outside Apple Health.
  - Use OAuth.
  - Pull recovery, cycles/strain, sleep, workouts, profile, and body measurements.
  - Normalize WHOOP data into the same health event model as Apple Health.

- Additional providers should use the same adapter model.
  - Add Oura, Garmin, Fitbit, Withings, Dexcom/CGM, labs, and clinical records later.
  - Consider Terra or a similar aggregator only if broad wearable coverage becomes more important than direct API control.

## Core Product Flows

- Onboarding:
  - Sign in with Apple.
  - Connect Apple Health with a minimal first permission bundle.
  - Ask for diet/photo permissions only when the user logs their first meal.
  - Offer WHOOP connect after initial setup.
  - Explain Screen Time as experimental if entitlement/API limitations are still unresolved.

- Health timeline:
  - Show daily sleep, activity, recovery, meals, screen usage, and body metrics in one view.
  - Make each metric traceable to its source.
  - Highlight missing sources without nagging.

- Meal logging:
  - Camera/photo picker.
  - AI estimate for foods, calories, protein, carbs, fat, and confidence.
  - Fast correction UI.
  - Save to backend and optionally write nutrition back to Apple Health.

- Data controls:
  - Per-source connect/disconnect.
  - Per-category consent records.
  - Delete account and delete source data flows.
  - No health data sent to ad or marketing SDKs.

## Backend Model

- Store users, source connections, OAuth tokens, consent records, sync cursors, and normalized events.
- Normalize all data into a health event model:
  - `source`: `apple_health`, `screen_time`, `food_log`, `whoop`, `oura`, `garmin`, `fitbit`, `withings`, `clinical_record`
  - `type`: `sleep`, `recovery`, `activity`, `heart`, `screen_usage`, `meal`, `body`, `lab`, `medication`
  - `start_at`, `end_at`, `value`, `unit`, `metadata`, `source_external_id`
- Use idempotent ingestion so duplicate events from Apple Health and direct provider APIs do not corrupt the timeline.

## Product Positioning

Position the app as personal health tracking, behavior insight, recovery awareness, and lifestyle journaling. Do not pitch it as diagnosis, treatment, or medical advice.

Avoid monetization that depends on sensitive health data. Apple's guidelines restrict using HealthKit, health, fitness, and medical data for advertising, marketing, or data mining.

## Test Plan

- On-device iOS tests:
  - HealthKit permission request, denial, partial permission, phased permission expansion, and re-sync.
  - HealthKit background delivery and anchored query behavior.
  - Screen Time entitlement availability, authorization, report rendering, and fallback UX.
  - Food photo upload, AI estimate, user correction, save, delete, and optional Apple Health write-back.
  - WHOOP OAuth connect, token refresh, disconnect, and re-connect.

- Data tests:
  - Duplicate prevention across Apple Health, WHOOP, and manually logged data.
  - Unit normalization.
  - Time-zone handling.
  - Missing data windows.
  - Provider disconnect behavior.
  - Sync cursor recovery after app reinstall or backend retry.

- Privacy tests:
  - Delete account removes backend health data.
  - Revoke integration stops sync.
  - Consent screen lists exactly what each source reads and writes.
  - Food photos are deleted or never stored according to user setting.
  - No health data is sent to analytics, ads, or marketing SDKs.

## Assumptions

- The repo is currently empty, so implementation should start from a new native iOS app plus backend.
- V1 excludes social features and iMessage extension.
- Use direct integrations for Apple Health, Screen Time, WHOOP, and food first.
- Treat Screen Time as a risky dependency until entitlement and on-device API behavior are validated.

## Research Notes

- Apple HealthKit is the right native source for iPhone/Apple Watch health data: https://developer.apple.com/documentation/healthkit
- HealthKit requires fine-grained user authorization per data type: https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data
- Screen Time requires Apple's Screen Time frameworks and Family Controls entitlement: https://developer.apple.com/documentation/screentimeapidocumentation
- WHOOP exposes OAuth scopes for recovery, strain/cycles, workouts, sleep, profile, and body measurements: https://developer.whoop.com/api/
- Apple restricts advertising/marketing/data mining with HealthKit and health data: https://developer.apple.com/app-store/review/guidelines/
- Terra offers a broad unified health data API, useful later if fast multi-wearable coverage matters: https://tryterra.co/
