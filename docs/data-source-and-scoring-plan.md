# Health League — Data Sources & Scoring Plan

> Scope: everything needed for the trusted Apple Health + Screen Time scoring pipeline that is **not** covered by `docs/arena-pulse-plan.md`. Arena/Pulse owns the competition/feed UI restructure, People/Pulse social surfaces, post/reaction tables, and viral-loop navigation. This plan owns source eligibility, HealthKit collection, Family Controls / DeviceActivity collection, day-bucketing semantics, score freshness, privacy wording, source-facing cleanup, and the live Aura values consumed by the shared orb system. The two plans are complementary: this plan produces trustworthy scores and freshness states; Arena/Pulse decides where those scores appear socially.

---

## 1. Current State

**Implemented.**
- Backend ingestion exists for Apple Health samples and Screen Time daily aggregate events.
- Backend scores are now source-gated: only `apple_health` and `screen_time` events feed baselines, category scores, Aura, matchups, standings, trophies, and score-triggered pushes.
- Apple Health foreground sync exists through anchored HealthKit queries.
- Apple Health sleep is bucketed to the **wake day**; other categories bucket by start time.
- Screen Time backend model supports an idempotent rolling daily total: one `screen-agg-YYYY-MM-DD` event per local day, updated as fresher totals arrive.

**Not implemented.**
- Native Family Controls authorization.
- `DeviceActivity` / `DeviceActivityReport` extension.
- On-device Screen Time aggregation and upload.
- HealthKit observer queries and background delivery.
- Product-facing cleanup that removes WHOOP/manual as scoring sources in the UI/API contract.
- Final privacy/App Review copy for HealthKit + Screen Time.

---

## 2. Product Decision

For the next build, **only two sources count toward score**:

1. **Apple Health** for sleep, move, recovery, and any Apple Health-backed diet signal we explicitly keep.
2. **Apple Screen Time** for screen usage.

Manual entries, WHOOP, Oura, Garmin, Fitbit, Withings, clinical records, and meal-photo logs may remain as timeline/debug data only if useful, but they are **not competitive inputs**.

This keeps scoring explainable, App Review defensible, and fair enough for a first launch.

---

## 3. Aura Orb Contract

`aura-orb.js` is the canonical orb implementation/spec for product identity. The native SwiftUI `Orb` should match its behavior, not diverge into a separate fixed-gradient system.

**Display contract.**
- `hue`: one stored identity hue per user (`0-360`), generated at signup and exposed on public user DTOs.
- `value`: the current Aura score when an orb represents score.
- `initials`: 1-2 letters when an orb represents a person without a score/photo.
- `shape="fill"` equivalent: used for profile/header backgrounds and share-card fills.
- `animate`: hero-only; disabled for rows, dense lists, reaction piles, and reduced-motion users.

**Data contract.**
- Today hero orb uses the freshest `aura_scores.score` for the user's local day.
- Duel face-off orbs use the latest matchup/aura values available for each participant.
- Pulse and share-card metric orbs use server-built score snapshots, never client-supplied numbers.
- Missing/stale data should change the label/state around the orb, not invent a fake score.

**Ownership split.**
- This plan owns the score value, freshness state, missing-data state, and source trust behind the orb.
- `docs/arena-pulse-plan.md` owns where orb instances appear across Arena, Pulse, People, Compose, Post detail, You, and social share surfaces.

---

## 4. Day-Bucketing Rules

Every `health_events` row has a fixed `local_date` computed at ingestion time using `timezone_at_event`. Scoring reads `local_date`, not raw UTC timestamps.

| Category | Source | Bucket rule | Raw value |
|---|---|---|---|
| Sleep | Apple Health `HKCategoryTypeIdentifierSleepAnalysis` | **Wake day** using `end_date` | asleep-stage seconds |
| Move | Apple Health step count | start day | total steps |
| Recovery | Apple Health HRV SDNN | start day | average HRV ms |
| Diet | TBD: Apple Health nutrition only, or disabled | start day | count/value depends on final decision |
| Screen | Screen Time aggregate | aggregate window start day | total minutes |

Sleep example: a session from Monday 11:15pm to Tuesday 6:45am scores on **Tuesday**.

Missing category data should remain absent, not zero-filled. Aura weights renormalize over present categories.

---

## 5. HealthKit Plan

### 5.1 Permission Phases

Initial ask should stay small:
- Sleep analysis.
- Step count.
- HRV SDNN.
- Resting heart rate / heart rate if needed for timeline.
- Workouts / exercise time if needed for timeline, not scoring.

Later asks:
- Body metrics.
- Nutrition.
- VO2 max.
- Distance / active energy if a product surface actually uses them.

### 5.2 Sync Behavior

Current foreground sync is acceptable for development, but launch needs:
- `HKObserverQuery` for changed sample types.
- `enableBackgroundDelivery` for supported HealthKit types.
- Anchored queries after each observer callback.
- Foreground refresh on app open.
- Cursor persistence via local anchors and `/sync/cursors`.

Ingestion remains idempotent by HealthKit sample UUID.

### 5.3 Sleep Without WHOOP

Sleep is computed from Apple Health sleep samples. A user does **not** need WHOOP.

Sources that can produce Apple Health sleep:
- Apple Watch sleep tracking.
- Third-party sleep apps that write `HKCategoryTypeIdentifierSleepAnalysis`.

If Apple Health has no sleep samples, the sleep category is absent for that day.

---

## 6. Screen Time Plan

### 6.1 Native Targets

Add:
- Family Controls entitlement to the app target.
- A Screen Time feature module in iOS.
- A `DeviceActivityReport` extension target.
- Shared app group storage only if needed for passing an aggregate from extension to host.

### 6.2 Authorization

Request user authorization with Family Controls:
- Use individual authorization for self-tracking.
- Store authorization state locally.
- Show denial/revoked states in Connect / Settings.

The Connect screen's Screen Time toggle must stop being local-only UI. It should trigger real authorization and connection state.

### 6.3 Aggregate Shape

The backend should continue receiving one rolling aggregate per local day:

```json
{
  "source": "screen_time",
  "start_at": "2026-07-05T00:00:00-04:00",
  "end_at": "2026-07-06T00:00:00-04:00",
  "total_minutes": 95,
  "timezone": "America/New_York"
}
```

This is "daily aggregate" storage, not "once per day" freshness. The app may upload the current total repeatedly.

### 6.4 Freshness

Target behavior:
- On app foreground: fetch/compute current day total, upload, refresh scores.
- Periodic background refresh if iOS permits it.
- End-of-day / next-morning reconciliation to correct stale totals.
- Manual pull-to-refresh on Today.

Do not promise true real-time Screen Time updates until tested on device. Treat it as **live-ish**, with the UI showing last synced time.

### 6.5 Privacy Boundary

Do not upload:
- App names.
- Bundle identifiers.
- Website domains.
- Pickups.
- Notification details.
- Per-app category breakdowns.

Upload only `total_minutes` unless a later privacy review approves more.

---

## 7. Scoring Semantics

### 7.1 Current Formula

For each local day, backend computes category raw values, then normalizes against a rolling 14-day baseline:

- `sleep`: total asleep seconds.
- `activity`: total Apple Health steps.
- `recovery`: average Apple Health HRV SDNN.
- `diet`: currently only score-eligible if sourced from Apple Health after the source gate.
- `screen`: total Screen Time minutes, inverted so lower is better.

Defaults are used until a category has at least three days in the 14-day window.

### 7.2 Same-Day Updates

Scores update whenever a score-eligible event lands for that `local_date`.

Examples:
- More steps arrive at 2pm -> activity and Aura recompute.
- Screen total changes from 42 to 95 minutes -> screen and Aura recompute.
- Sleep arrives late the next morning -> yesterday/today's wake-day score recomputes based on the sleep end date.

### 7.3 Finalization

Add a visible concept of score freshness:
- "Updated 2m ago" for live-ish days.
- "Final" for past days after a reconciliation window.
- "Waiting for sleep data" if today lacks a sleep score and HealthKit has not produced one yet.

Do not freeze active-day scores too early.

---

## 8. Backend Cleanup

Already done:
- Source gate in scoring: `apple_health` + `screen_time` only.

Still needed:
- Update OpenAPI descriptions/examples so product-facing docs do not imply WHOOP/manual scoring.
- Consider disallowing `POST /connections/whoop` in app flows, or hide WHOOP entirely.
- Keep WHOOP webhook/OAuth code only if it remains useful for future work; otherwise mark deprecated.
- Decide whether manual meal logs should remain as timeline-only or be moved behind a debug flag.
- Add a small endpoint or field that exposes source score eligibility, so the app can render "counts toward score" accurately.
- Add `orb_hue` to `users`, `user_public`, and user-facing DTOs so `aura-orb.js` / SwiftUI `Orb` can render stable identity orbs across local and social surfaces.

---

## 9. iOS UI Work Outside Arena/Pulse

Connect:
- Apple Health row: real permission/sync state.
- Screen Time row: real Family Controls authorization state.
- Remove or demote WHOOP/Google Fit/Oura rows unless explicitly planned as non-scoring "coming later" sources.

Today:
- Show category freshness and missing-data states.
- Screen category should show "Not connected", "Syncing", "Updated X min ago", or "No data yet".
- Sleep should explain wake-day bucketing in detail view copy, not on the main screen.
- Today's hero must use the `aura-orb.js`-equivalent SwiftUI orb: current Aura score as `value`, user's `orb_hue`, hero-only animation, and a visible stale/missing state outside the orb.

You / Settings:
- Source connections list.
- Revoke Apple Health / Screen Time consent.
- Privacy copy: "Scores only, no raw app names or HealthKit raw data shared."

---

## 10. Testing

Backend:
- Apple Health sleep crossing midnight scores on wake day.
- Manual sleep/meal rows do not create scores.
- WHOOP rows do not create scores.
- Screen Time repeated aggregate updates the same row and recomputes score.
- Missing categories are absent, not zero.
- Source eligibility survives delete/reingest and baseline recompute.
- `orb_hue` is generated, exposed through public user projections, and contains no health data.

iOS unit:
- HealthKit sample mapping for sleep stages, steps, HRV.
- Timezone/local-date mapping.
- Screen Time aggregate payload construction.
- Authorization denied/revoked states.
- SwiftUI `Orb` matches `aura-orb.js` semantics: hue-derived color, initials/value modes, fill mode, hero-only animation, reduced motion.

iOS integration/on-device:
- HealthKit background delivery.
- Apple Watch sleep samples.
- Family Controls authorization.
- DeviceActivity report extension returns usable aggregate.
- App foreground sync updates Today/Aura after upload.

Privacy/App Review:
- Verify permission strings.
- Verify no app names/domains leave device.
- Verify share cards and notifications never include raw sensitive data.

---

## 11. Milestones

**D0 — Source policy cleanup.**
- Update OpenAPI/docs around score-eligible sources.
- Hide/demote non-score sources in Connect.
- Add source eligibility display metadata.
- Add `orb_hue` to user/profile DTOs and align SwiftUI `Orb` with `aura-orb.js`.

**D1 — HealthKit production sync.**
- Add observer queries and background delivery.
- Harden anchored-query cursor restore.
- Add missing-data/freshness UI.

**D2 — Screen Time spike.**
- Add entitlements and extension target.
- Implement Family Controls auth.
- Prove aggregate extraction on a real device.
- Confirm App Review/privacy posture.

**D3 — Screen Time scoring integration.**
- Upload rolling daily aggregate on foreground and permitted background refresh.
- Refresh scores after upload.
- Add last-synced and no-data states.

**D4 — Score finalization semantics.**
- Add final/stale/waiting states.
- Add next-morning reconciliation.
- Confirm active duels display live-ish Aura changes correctly.

**D5 — Launch hardening.**
- Full smoke + iOS tests.
- Permission copy review.
- Data export/deletion review.
- App Store review checklist.

---

## 12. Done Criteria

- A user with Apple Health + Screen Time connected sees Aura update during the day as steps, HRV, and screen totals change.
- A user without WHOOP can still get sleep from Apple Health.
- A user without sleep data sees no fake sleep score.
- Screen Time uploads only total minutes.
- Backend competitive scores are reproducible from Apple Health + Screen Time rows only.
- App UI clearly distinguishes connected, missing, stale, and final data.
- The Aura orb is consistent across native, web/reference, and share surfaces: same hue-driven identity model, same value/initials modes, no ad hoc replacement circles.
