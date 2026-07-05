# Health League Backend

Server side only — see `../docs/backend-plan.md` for the full plan and
`../docs/frontend-plan.md` for the (separately built) SwiftUI app. Not wired
together yet; the join point is `contracts/openapi.yaml` +
`contracts/fixtures/`.

## Stack

Supabase (Postgres + Auth + Storage + Realtime + Edge Functions), per
backend-plan.md §2. Local dev only for now — no cloud project provisioned.

## Running locally

Requires Docker running, plus the Supabase CLI (invoked here via `npx
supabase`, no global install needed).

```sh
cd backend
npx supabase start      # first run pulls images; prints local keys/URLs
./scripts/smoke-test.sh # exercises the running stack end-to-end
npx supabase stop       # when done
```

`npx supabase db reset` reapplies all migrations from scratch (drops local
data — never run against anything but the local stack).

**Added a new `supabase/functions/<name>/` directory?** `db reset` and a
plain container restart are not enough — the edge-runtime container is
handed its function manifest at CLI-orchestration time, not by scanning the
directory live. Run `npx supabase stop && npx supabase start` (a plain
`docker restart supabase_edge_runtime_backend` reuses the *stale* manifest
from whenever the stack last fully started, including functions that no
longer exist). Editing an *existing* function's own `index.ts` does
hot-reload fine — but **edits to `_shared/` modules do NOT reliably
hot-reload** (workers cache imports); after touching `_shared/`, run
`docker restart supabase_edge_runtime_backend` (safe for code changes —
only new/removed function *dirs* need the full stop/start).

Studio (table editor, logs, auth users): http://127.0.0.1:54323

## Layout

```
supabase/
  migrations/     versioned schema, one file per logical change, applied in order
  functions/      Edge Functions, one directory per API domain (see below)
    _shared/      cors, Supabase client factories, response/crypto/state helpers
    .env.example  template for functions/.env (gitignored) — secrets read via
                  Deno.env.get() inside functions (WHOOP creds, encryption/state
                  keys); a DIFFERENT mechanism from supabase/.env below, confirmed
                  empirically (see git history) — don't conflate the two.
  config.toml     local dev config (ports, auth providers, per-function JWT verification)
  .env.example    template for supabase/.env (gitignored) — secrets used by env(VAR) in config.toml
contracts/
  openapi.yaml    the API contract — grows one milestone at a time, never speculative
  fixtures/       generated from openapi.yaml examples; regenerate with `npm run fixtures`
scripts/
  generate-fixtures.mjs
  smoke-test.sh   curl-based integration test against the local stack, grows per milestone
```

## Architecture decisions worth knowing before extending this

**Edge Functions own the whole path, one function per API domain.**
Supabase Edge Functions are always served at `/functions/v1/<function-dir-name>/...`
— the function's directory name is an unavoidable first path segment. So
domains are named to match the first segment of their paths in
backend-plan.md §5 (`auth`, `me`, `connections`, `timeline`, `scores`, ...),
each using Hono with `basePath('/<name>')` internally. With the client's base
URL set to `{SUPABASE_URL}/functions/v1`, the resulting paths match §5
exactly. This was chosen over calling PostgREST directly (`/rest/v1/<table>`)
so the contract stays table-shape-independent and stable as internals change.

**RLS is necessary but not sufficient — tables also need explicit GRANTs.**
This CLI version defaults `auto_expose_new_tables` to off, matching the new
cloud default: a table with RLS enabled and correct policies but no
`GRANT ... TO authenticated` is invisible to that role, full stop. Every
migration that adds a table the API touches must include the matching
`GRANT` (see `20260702120100_identity_and_connections.sql` for the pattern).
Found by the smoke test, not by reading the docs — worth staying paranoid
about on every new table.

**Handlers use a request-scoped client by default, not the service role.**
`_shared/supabase-clients.ts` → `createUserClient(req)` forwards the caller's
`Authorization` header, so every query runs through RLS exactly as it would
via direct PostgREST access. `createAdminClient()` (service role, bypasses
RLS) is reserved for: provisioning on signup (trigger, not a handler),
account deletion via the auth admin API, webhook/service-to-service writes,
and reading service-role-only tables like `oauth_tokens`.

**Native Sign in with Apple, not the OAuth redirect flow.**
The iOS app gets an identity token on-device via `AuthenticationServices` and
POSTs it to `/auth/apple`, which calls `supabase.auth.signInWithIdToken`
server-side — GoTrue does the actual JWKS verification. No client secret is
needed for this flow (see `config.toml`'s `[auth.external.apple]` comment).
Apple only ever sends the user's name on the *first* authorization, and it's
never in the identity token's claims — the client must forward
`given_name`/`family_name` explicitly on that first call, which
`handle_new_user()` picks up from `raw_user_meta_data` to seed
`public.users.display_name`.

**`oauth_tokens` never gets a GRANT to `anon`/`authenticated`.**
It's service-role-only by construction (no policies + no grants = default
deny for those roles). Tokens are also AES-256-GCM encrypted at the
application layer (`_shared/crypto.ts`) before they ever reach the table —
belt-and-suspenders, not redundant, since a future bug that granted the
table wouldn't also decrypt it. Don't add a policy to this table without a
strong reason.

**A provider's OAuth callback/webhook has no Supabase session — plan for
that from the start, not as a patch.** `ingest_health_event()` and
`recompute_scores()` (B1/B3) are `SECURITY INVOKER` and hard-require
`auth.uid()`, which is fine for client-initiated writes but breaks the
moment the *backend itself* needs to write data for a user with no live
session (WHOOP's OAuth callback and its webhook are both server-to-server).
Rather than bolt on a workaround, B7 extracted the shared bodies into
`_impl` functions parameterized by an explicit `p_user_id`, with
`ingest_health_event_as`/`recompute_scores_as` as thin, `service_role`-only
wrappers (`revoke all ... from public, authenticated` — an explicit
`p_user_id` param with no ownership check would otherwise let any
authenticated client write as anyone). The `auth.uid()`-based originals are
unchanged for every client-initiated write. Same pattern for consent: the
callback inserts into `consent_records` directly via the admin client
instead of calling `grant_consent()` (which is `auth.uid()`-scoped) — the
one deliberate exception to "consent writes go through the RPC."

**`smoke-test.sh` sections share one user and one 14-day scoring window —
test dates need deliberate isolation.** `recompute_scores()` looks back 13
days from whatever `local_date` it's given. Any two sections that ingest
activity/sleep/etc. for the *same user* within 14 days of each other feed the
same baseline computation, and crossing the `count(*) >= 3` distinct-days
threshold flips scoring from population defaults to a real (and, with only a
couple of synthetic points, badly skewed) personal baseline — silently
changing an *earlier* section's expected numbers. When adding a new
ingest-and-check block to the smoke test, either reuse an existing section's
exact dates or pick one far outside 14 days of every other section's dates
(B2's privacy-toggle probe event uses 2026-01-01 for exactly this reason).

## Milestones

Tracked against `../docs/backend-plan.md` §13 (B0–B8). Current state:
- **B0 done** — auth, `/me`, schema/migrations/RLS baseline, contract + fixtures.
- **B1 done** — `health_events`, idempotent `/ingest/events`, cursors, `/timeline`.
  Adapters apply the §6.5 midnight rule: sleep buckets to the **wake day**.
- **B3 done** — `baselines`/`daily_scores`/`aura_scores`, `recompute_scores()`
  (SECURITY DEFINER; tables are SELECT-only to clients so scores can't be
  forged), recompute inline on ingest per touched `local_date` + lazily from
  `GET /scores/today`, `/scores` endpoints. "Today" is bucketed by
  `users.timezone` (the iOS app keeps it synced to the device). Score
  eligibility is source-gated in `recompute_scores()`: only `apple_health`
  and `screen_time` events feed baselines, daily category scores, Aura,
  matchup points, standings, trophies, or score-triggered pushes. Other
  ingested sources can remain on the timeline but do not affect competition.
- **B4 done** — friends, invites (opaque codes; unauth preview is redacted
  and served via the admin client — note service_role needs explicit GRANTs
  in this project, nothing is default-granted), 1v1 challenges,
  `matchup_scores` fed from `recompute_scores()`, lazy-atomic settlement
  (`settle_due_challenges()` swept on challenge reads). Opponents resolve
  through the `user_public` view only. Chat is deliberately NOT built
  (stays mocked in the app; not in plan §5).
- **B5 done** — leagues/league_members/seasons, precomputed `standings`
  (recomputed on read; queue-able later), trophies (fact-derived, awarded
  lazily + on settlement), `GET /leagues/:id/standings`,
  `GET /seasons/:id/recap`, `GET /me/stats`, `GET /me/trophies`.
  Cross-member numbers go through `all_time_stats()` (league-mates only)
  and the standings table — the §9 shareable tier (scores/wins/badges),
  never raw health rows.
- **B2 done** — `privacy_settings` (one row/user, seeded by `handle_new_user()`)
  and `consent_records` (append-only in practice: no UPDATE grant at all —
  the only way to set `revoked_at` is `revoke_consent()`). `recompute_scores()`
  drops `hidden_categories` before they ever reach `daily_scores`/
  `aura_scores`/`matchup_scores` — enforced in the function, not just the API.
  Connecting a source (`POST /connections/:source`) auto-grants read consent;
  disconnecting and `POST /consent/:source/revoke` both funnel through
  `revoke_consent()`, which is the one place that flips `source_connections`
  to `revoked` and drops `oauth_tokens` (§9). `PATCH /consent/settings` isn't
  in backend-plan.md §5 verbatim — added since `privacy_settings` needs a
  mutation path and the plan doesn't give it one.
- **B6 done** — `device_tokens` (unique on `token`, not `(user_id, token)`,
  since the same physical device gets reassigned to a different account on
  sign-out/sign-in; registration goes through `register_device()` rather
  than a raw upsert because RLS's `UPDATE ... using` clause checks the row's
  *current* owner, which would block exactly that reassignment) and
  `push_outbox`, drained inline by whichever edge-function handler already
  calls the RPC that triggered the event (`recompute_scores` for the
  lead-change/"comeback" trigger, `settle_due_challenges` for the duel
  result) — no queue/worker, same "lazy, not a real job runner" shape as
  everything else in this project. `PushSender` is a stubbed interface
  (`_shared/push.ts`, same pattern as the planned Meal Analyzer, §11) — swap
  the no-op for a real APNs sender once there's a signing team; the
  trigger/payload logic is real today, only delivery is stubbed.
  `POST/DELETE /devices`; `DELETE` isn't in backend-plan.md §5 verbatim but
  sign-out needs a way to stop pushing to a device. Realtime: the four
  tables a live UI would subscribe to (`aura_scores`, `matchup_scores`,
  `standings`, `challenges`) are added to the `supabase_realtime`
  publication — Postgres Changes filters each subscriber's broadcast through
  the same RLS policies already in force, so this is backend-complete with
  no separate authorization layer to build. No client consumes it yet (iOS
  still uses `PollingRealtimeClient`).
- **B7 done** — WHOOP OAuth (authorization-code + refresh, `offline` scope
  required for a refresh token per WHOOP's docs), `WhoopAdapter`
  (`_shared/adapters/whoop.ts`), webhook (`POST /webhooks/whoop`, HMAC-SHA256
  per WHOOP's documented scheme), token refresh done lazily on next use
  rather than a scheduled job. `oauth_tokens` are AES-256-GCM encrypted
  (`_shared/crypto.ts`, `TOKEN_ENCRYPTION_KEY`). See "OAuth callback/webhook
  run with no Supabase session" below for the two service-role-only
  functions this required. **Untested against real WHOOP** — no developer
  credentials in this environment; `supabase/functions/.env.example`
  documents the four vars needed (`WHOOP_CLIENT_ID/SECRET/REDIRECT_URI`,
  plus the encryption/state-signing keys), and the smoke test covers
  everything reachable without them (state sign/tamper-reject, webhook
  signature verify, adapter mapping correctness via a throwaway probe
  function — see git history for how that was run). The callback currently
  returns JSON instead of redirecting to an app deep link; fine for testing,
  not for shipping (see the `TODO` in `connections/index.ts`).
- **B8 done** — `meals` (owner full-CRUD, unlike the definer-write-only
  scoring tables — this is user-authored content) + a private,
  per-user-folder `meal-photos` Storage bucket (client uploads directly
  under its own RLS-scoped folder; the edge function only touches Storage
  via the admin client to delete-on-write when
  `privacy_settings.retain_meal_photos` is off — §9 data minimization,
  verified: the object is actually gone, not just hidden). `MealAnalyzer` is
  a stubbed interface (`_shared/meal-analyzer.ts`) — `estimate` is always
  the empty shape; `POST /meals` also writes a `health_events` row
  (`type=meal`) for timeline/history, but manual meal logs are no longer
  score-eligible while scoring is limited to Apple Health + Screen Time.
  `ScreenTimeAdapter`
  accepts a daily on-device DeviceActivity aggregate (one total-minutes
  number, `metadata: {}` — never per-app data, matching §9's "fallback
  entries never expose app names"); real on-device collection is iOS-side
  work, out of scope here. **Backend-plan.md B0–B8 all done** — see the
  per-milestone entries above; B7 is the one exception not fully verified
  against a real external provider (no WHOOP developer credentials in this
  environment).
- **117 checks pass** (`scripts/smoke-test.sh`), spanning every milestone.

`scripts/seed-dev.sh` seeds the iOS dev-login user with a week of events
across all five categories — run it before demoing the app locally.

The iOS app is now wired to this backend (see `../ios/`): its DEBUG builds
default to this local stack, and `../ios/HealthLeagueTests` decodes
`contracts/fixtures/*.json` to lock the Swift DTOs to the contract —
regenerate fixtures after any openapi.yaml change or those tests fail.
