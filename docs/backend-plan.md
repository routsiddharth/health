# Health League — Backend Build Plan

> Scope: the server side only. The iOS app is planned separately in `frontend-plan.md`.
> We are intentionally **not** wiring the two together yet — this plan defines the
> backend's own contracts, data model, and milestones so it can be built and tested
> in isolation (via seed data + API tests).

---

## 1. Responsibilities

The backend is the **source of truth** for everything that must be trusted or shared:

- Accounts, sessions, and identity (Sign in with Apple).
- Source connections + OAuth tokens for external providers (WHOOP first).
- Ingestion of health data from all sources into **one normalized event model**.
- **Scoring** — turning raw events into category scores, the daily aura score, and matchup results. (Scores are computed here, never trusted from the client.)
- Social graph: friends, invites, challenges/matchups, leagues, seasons, standings.
- Consent records + privacy enforcement (what is shareable vs sensitive).
- Shared API contract + seed fixtures consumed by the iOS mock client.
- Async work: scoring jobs, provider webhooks, push notifications.
- Meal analysis **interface** (stubbed for now — see §11).

The client is treated as **untrusted input**. Anything that affects a competition outcome is decided server-side.

---

## 2. Tech Stack

| Concern | Choice | Notes |
|---|---|---|
| Datastore | **Postgres** | Relational fit for events, leagues, standings, consent |
| Platform (V1) | **Supabase** | Postgres + Auth + Storage + Realtime + Edge Functions + RLS |
| Server logic | **Edge Functions (TypeScript)** initially | OAuth exchange, webhooks, scoring triggers |
| Dedicated service (later) | **Fastify (TypeScript) on Fly.io** | Peel off when scoring/jobs outgrow edge functions |
| Job queue | **pg-boss / pg_cron** first, then BullMQ (Redis) | Scoring, notifications, webhook processing |
| Auth | **Sign in with Apple** → Supabase Auth | Apple requires it anyway |
| Storage | **Supabase Storage** | Meal photos (consent-gated), share-card assets |
| Push | **APNs** (direct, via server) | Comeback/notification loop |
| Meal AI (later) | **Claude vision** behind an interface | Stubbed in V1 |

Rationale for Supabase and the alternatives considered are documented in the design discussion; the key property is **it's just Postgres underneath**, so nothing here is locked in.

---

## 3. Architecture Layers

```
                 ┌──────────────────────────────────────┐
   HTTPS  ─────▶ │  API layer (REST)                     │
   (client,      │   auth · ingestion · social · consent │
    webhooks)    └───────────┬───────────────┬───────────┘
                             │               │
                    ┌────────▼──────┐  ┌──────▼───────┐
                    │  Domain logic │  │  Job queue    │
                    │  adapters ·   │  │  scoring ·    │
                    │  scoring ·    │  │  notifs ·     │
                    │  privacy      │  │  webhooks     │
                    └────────┬──────┘  └──────┬───────┘
                             │                │
                    ┌────────▼────────────────▼───────┐
                    │  Postgres (RLS)  ·  Storage      │
                    └──────────────────────────────────┘
                             │
                    ┌────────▼─────────┐
                    │ Provider APIs     │  WHOOP OAuth + webhooks
                    │ + APNs            │  (Oura/Garmin later)
                    └───────────────────┘
```

---

## 4. Data Model

Grouped by concern. All tables have `id (uuid)`, `created_at`, `updated_at` unless noted.

### 4.1 Identity & connections
- **users** — `apple_sub` (unique), `display_name`, `avatar_url`, `handle` (unique), `timezone`, `settings (jsonb)`.
- **source_connections** — `user_id`, `source` (`apple_health` | `whoop` | `screen_time` | `manual` | ...), `status` (`connected` | `revoked` | `error`), `connected_at`, `last_synced_at`. One row per user per source.
- **oauth_tokens** — `connection_id`, `access_token` (encrypted), `refresh_token` (encrypted), `expires_at`, `scopes[]`. Encrypted at rest; never returned to clients.
- **sync_cursors** — `connection_id`, `data_type`, `cursor` (opaque anchor from provider/HealthKit), `updated_at`. Enables incremental sync.

### 4.2 Normalized health data (the core)
- **health_events** — the canonical model everything ingests into:
  - `user_id`, `source`, `type` (`sleep` | `recovery` | `activity` | `heart` | `screen_usage` | `meal` | `body` | `lab` | `medication`)
  - `start_at`, `end_at`, `value (numeric)`, `unit`, `metadata (jsonb)`
  - `local_date`, `timezone_at_event` — fixed local-day bucket used for scoring and timelines.
  - `source_external_id`, `is_manual (bool)`, `ingested_at`
  - `dedupe_key` — stable hash for known mirrored/cross-source duplicates when a provider event is visible through more than one source.
  - **Unique partial index on `(user_id, source, source_external_id)` where `source_external_id is not null`** → per-user idempotent ingestion (see §6).
  - **Unique partial index on `(user_id, dedupe_key)` where `dedupe_key is not null`** → cross-source duplicate suppression for trusted mirrored events.
  - Partitioned by month on `start_at` once volume grows.

### 4.3 Consent & privacy
- **consent_records** — `user_id`, `source`, `category`, `scope` (`read` | `write`), `granted (bool)`, `granted_at`, `revoked_at`. Append-only audit trail (see §9).
- **privacy_settings** — per-user toggles: which categories count, raw-data sharing on/off, photo retention on/off.

### 4.4 Scoring (derived data — recomputable)
- **daily_scores** — `user_id`, `local_date`, `category`, `raw_value`, `baseline`, `normalized_score`, `is_capped`, `computed_at`. One row per user/local_date/category.
- **aura_scores** — `user_id`, `local_date`, `score`, `breakdown (jsonb)`, `computed_at`. The single daily number.
- **baselines** — `user_id`, `category`, `window`, `mean`, `stddev`, `updated_at`. Personalization: compete vs your own baseline.

### 4.5 Social
- **friends** — `user_id`, `friend_id`, `status` (`pending` | `accepted` | `blocked`), `created_at`.
- **invites** — `code` (unique, short), `inviter_id`, `type` (`duel` | `league`), `payload (jsonb)`, `expires_at`, `redeemed_by`, `redeemed_at`. Powers deferred deep links.
- **challenges** (matchups) — `type` (`daily` | `weekly` | `monthly`), `a_user_id`, `b_user_id`, `categories[]`, `starts_at`, `ends_at`, `status` (`pending` | `active` | `completed` | `cancelled` | `expired`), `winner_id`, `league_id?`, `season_id?`.
- **matchup_scores** — `challenge_id`, `user_id`, `local_date`, `category`, `points`, `momentum`. Precomputed for fast reads.
- **leagues** — `name`, `owner_id`, `type` (`round_robin` | `bracket`), `settings (jsonb)`.
- **league_members** — `league_id`, `user_id`, `joined_at`, `role`.
- **seasons** — `league_id`, `starts_at`, `ends_at`, `status`.
- **standings** — `league_id`, `season_id`, `user_id`, `wins`, `losses`, `streak`, `points`, `rank`, `updated_at`. Materialized/precomputed (see §7 read path).
- **trophies** — `user_id`, `kind`, `awarded_at`, `metadata (jsonb)`.

### 4.6 Meal (stubbed)
- **meals** — `user_id`, `photo_path?`, `logged_at`, `estimate (jsonb)`, `analysis_status` (`pending` | `stubbed` | `done`), `is_manual`. In V1 the estimate is empty/placeholder (see §11).

---

## 5. API Surface (REST)

Grouped; auth required except where noted. Exact request/response shapes are defined in a versioned OpenAPI/JSON Schema contract during B0, and the iOS mock API must use fixtures generated from that contract before feature work depends on it.

**Auth & account**
- `POST /auth/apple` — exchange Apple identity token → session.
- `GET /me` · `PATCH /me` · `DELETE /me` (full account + data deletion).

**Connections & sync**
- `GET /connections` · `POST /connections/:source` · `DELETE /connections/:source`.
- `GET /connections/whoop/oauth/start` · `GET /connections/whoop/oauth/callback`.
- `POST /ingest/events` — batch upsert of normalized events (idempotent).
- `GET /sync/cursors` · `PUT /sync/cursors/:connection/:type`.

**Timeline & scores**
- `GET /timeline?from&to` — normalized events for the user.
- `GET /scores/today` · `GET /scores?from&to` — aura + category breakdown.

**Social**
- `POST /invites` · `GET /invites/:code` (unauth preview) · `POST /invites/:code/redeem`.
- `GET /friends` · `POST /friends` · `POST /friends/:id/block`.
- `POST /challenges` · `GET /challenges/:id` · `POST /challenges/:id/accept|decline|rematch`.
- `GET /leagues/:id` · `POST /leagues` · `POST /leagues/:id/join`.
- `GET /leagues/:id/standings` · `GET /seasons/:id/recap`.

**Meals (stubbed)**
- `POST /meals` — accepts photo/manual entry, returns a **placeholder** estimate + `analysis_status: "stubbed"`.
- `GET /meals?from&to`.

**Webhooks (unauth, signature-verified)**
- `POST /webhooks/whoop`.

**Push**
- `POST /devices` — register APNs token.

**Consent**
- `GET /consent` · `POST /consent` · `POST /consent/:source/revoke`.

---

## 6. Ingestion Pipeline

The reliability backbone. Principles: **canonical model + adapters + idempotency + cursors**.

1. **Adapters** — one per source (`AppleHealthAdapter`, `WhoopAdapter`, `ScreenTimeAdapter`, `ManualAdapter`). Each translates provider payloads → `health_events`. Adding a provider = one adapter, nothing downstream changes.
2. **Idempotent upsert** — write via `INSERT ... ON CONFLICT (user_id, source, source_external_id) DO UPDATE` when the provider has a durable external id. Re-syncs are safe per user and source.
3. **Cross-source dedupe** — when Apple Health mirrors direct-provider data, adapters produce a conservative `dedupe_key` from trusted identifiers or a tight source/type/time/value fingerprint. Only high-confidence duplicates merge; ambiguous overlaps are preserved and flagged.
4. **Cursors** — each sync sends "events since cursor X", we ingest, then advance the cursor. Lost cursor (reinstall) → safe full re-sync because ingestion is idempotent.
5. **Local-day bucketing** — ingestion computes `local_date` using the user's timezone at event time. Events spanning midnight are split or allocated by category-specific rules before scoring.
6. **Late/out-of-order data** — allowed; whenever events land for a past `local_date`, enqueue a **recompute** for that date (see §7).
7. **Manual vs verified** — `is_manual` flag preserved end-to-end for anti-cheat.

---

## 7. Scoring Pipeline

Scores are **derived data** — always recomputable from raw events.

**Write path (event lands):**
```
event ingested → enqueue scoring job (user, local_date)
   → job loads all events for that user/local_date
   → compute category scores vs personal baseline
   → apply per-category caps + manual-data rules
   → write daily_scores + aura_scores (upsert by user/local_date)
   → if part of an active matchup → update matchup_scores
   → if standings changed → enqueue standings recompute + notification check
```

**Read path (leaderboards):**
- Never scan raw events on read. Serve from precomputed `standings` / `matchup_scores` / `aura_scores`. Reads ≫ writes → precompute and cache.

**Fairness & anti-cheat:**
- Compete vs each user's own **baseline**, not absolute numbers.
- **Cap** daily points per category.
- Weight/flag **manual** entries differently from verified sync.
- Detect suspicious late edits; require enough connected sources before ranked matchups count.

**Consistency:**
- Timeline/scores may be briefly **eventually consistent** (recompute lag OK).
- Matchup **settlement** at `ends_at` is **strongly consistent** — final winner is computed once, atomically, and frozen.
- Score dates are `local_date`, not UTC dates. Timezone changes, DST, travel, and overnight events are covered by explicit category rules and tests.

---

## 8. Async Work & Notifications

Event-driven, queue-backed so slow work never blocks a request.

- **Queue** (pg-boss → BullMQ). Job types: `score.recompute`, `standings.recompute`, `webhook.whoop`, `notify.push`, `season.rollover`.
- **Notification triggers** (from scoring events, not inline): "Maya passed you in recovery", "1,200 steps to win activity", "Dinner logged — you took diet". Each is a job → APNs, with deep-link payload to the exact matchup.
- **Webhooks** → enqueue immediately, process async, verify signatures.
- **Scheduled** (pg_cron): daily score finalize, season rollover, invite expiry, token refresh sweeps.

---

## 9. Consent, Privacy & Security

Privacy is enforced in the **schema**, not just endpoints.

- **RLS everywhere** — a user can only read their own health rows; social tables scoped to membership. Default-deny.
- **Shareable vs sensitive split** — scores/deltas/badges are shareable; raw metrics + photos are sensitive. Enforced at query/serialization time; share-cards redacted **server-side**.
- **Consent as first-class data** — check `consent_records`/`privacy_settings` before any share or write-back.
- **Third-party link/analytics boundary** — invite URLs and deferred-link metadata must contain opaque invite codes only. No health, score, matchup, source, or social graph details go to third-party SDKs.
- **Least privilege / data minimization** — store derived nutrition instead of photos unless the user opts in; hidden categories never leave the server.
- **Token security** — OAuth tokens encrypted at rest, never returned to clients.
- **No health data to analytics/ads SDKs** (Apple guideline hard requirement).
- **Deletion** — `DELETE /me` removes all backend health data; revoking a source stops sync and deletes its tokens.

---

## 10. Provider Integrations

- **WHOOP (first):** OAuth connect → store encrypted tokens → pull recovery, cycles/strain, sleep, workouts, profile, body → normalize via `WhoopAdapter` → webhook for incremental updates → token refresh job.
- **Screen Time:** feasibility-gated. Apple's report extension privacy model may prevent exporting reliable raw usage signals. Until validated on-device and approved for the entitlement, backend accepts only first-party, consented aggregate `screen_usage` events or honesty-mode fallback entries, and Screen Time cannot be required for ranked scoring.
- **Later (same adapter model):** Oura, Garmin, Fitbit, Withings, CGM, labs. Consider Terra only if broad coverage beats direct control.

---

## 11. Meal Analysis — STUBBED (not implemented yet)

> **NOT IMPLEMENTED IN V1.** Meal photo → nutrition estimation is deferred.

- Define a single interface: `MealAnalyzer.analyze(photo|text) -> MealEstimate`.
- V1 implementation is a **stub** returning an empty/placeholder estimate and `analysis_status: "stubbed"`.
- `POST /meals` stores the entry (and photo if consented) but does **not** produce real macros.
- Everything downstream (diet category scoring, food-battle features) codes against the interface, so wiring in **Claude vision** later touches exactly one implementation. Leave a clear `// TODO: real meal analysis` marker at the stub.

---

## 12. Observability, Testing, Deployment

**Observability:** structured logs, request tracing, per-job metrics (queue depth, failures), scoring recompute counts, ingestion dedup rate.

**Testing (per `plan.md` + `social-plan.md`):**
- Contract: OpenAPI/JSON Schema validates handlers, generated seed fixtures, and the iOS mock API.
- Ingestion: duplicate prevention across Apple Health/WHOOP/manual, cross-user collision prevention, cross-source mirror dedupe, unit normalization, timezone/local-date handling, missing-data windows, cursor recovery after reinstall.
- Scoring: baseline fairness across fitness levels, manual caps/labels, late data updates without double-counting, no absurd scores from missing data.
- Social lifecycle: create/invite/accept/decline/expire/cancel/complete/rematch; full/partial/no-data players.
- Privacy: share-cards leak nothing raw; hidden categories stay hidden; blocked users can't challenge/view; delete removes data; revoke stops sync.
- Screen Time: entitlement denial/absence keeps the category optional and unranked; fallback entries never expose app names.
- Viral: invite survives install→onboarding; push deep-links to correct matchup state.

**Environments:** local (Supabase local dev) → staging → prod. Migrations version-controlled. Seed scripts for isolated testing without the app.

---

## 13. Milestones

- **B0 — Foundations:** Supabase project, schema + migrations, RLS baseline, Apple auth, `/me` + account deletion, versioned API contract + generated seed fixtures.
- **B1 — Ingestion core:** `health_events`, idempotent `/ingest/events`, cursors, `AppleHealthAdapter` + `ManualAdapter`, `/timeline`.
- **B2 — Consent & privacy hardening:** consent audit trail, privacy settings, redaction, third-party-link boundary, storage retention, privacy tests, security review.
- **B3 — Scoring core:** baselines, `daily_scores`/`aura_scores`, recompute jobs, local-date rules, `/scores`.
- **B4 — Social V1:** friends, invites (+ deep-link redeem), 1v1 challenges, matchup scoring, `/challenges`.
- **B5 — Leagues:** leagues, seasons, standings (precomputed), recap endpoint, trophies.
- **B6 — Notifications + realtime:** APNs registration + comeback triggers, realtime score channel.
- **B7 — WHOOP:** OAuth, `WhoopAdapter`, webhook, token refresh.
- **B8 — Meal stub + Screen Time ingestion path** (interfaces only; real analysis deferred).

Later: dedicated TS scoring service on Fly.io, additional providers, real meal analysis.
