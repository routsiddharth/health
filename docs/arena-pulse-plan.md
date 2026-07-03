# Health League — Arena · Pulse · Profile Restructure Plan

> Scope: a coordinated **frontend + backend** change set that (1) collapses competition into a single **Arena** tab (Duels / Circles switcher, with "Challenge a friend" kept first-class), (2) adds a new **Pulse** social feed as the daily-return + kudos loop, and (3) redesigns the **Duel**, **Circle**, and **You** surfaces. The visual spec is `Aura - Duel, Circle, Profile (reference).html` at the repo root. This plan extends the existing `frontend-plan.md` (F0–F9) and `backend-plan.md` (B0–B8); it does not replace them. Where the reference asks for something already built, we **reuse**; where it needs new plumbing, we **add**, and we say which is which. The client stays untrusted input; privacy stays enforced in the schema (§7). A final section (§8) evaluates the proposed system design and reconciles it with what is actually built.
>
> Naming caveat: "Arena" was previously a *rejected design direction* name (`health-league-aura-direction` memory). The reference re-appropriates it as the competition tab. We adopt it, but the name is cheap to change late — it is a single `AppTab` case + a few strings.

---

## 1. Goals & non-goals

**Goals.**
- One competition tab (**Arena**) with a `Duels | Circles` segmented switcher; the 1v1 **Challenge a friend** invite stays a hero action so the strongest viral hook is never buried.
- A **Pulse** feed: friends'/circle moments (aura, recovery, duel updates, trophies) with one-tap **reactions/kudos**, plus a composer.
- Redesigned **Duel detail** (the "battlefront": lead number, week-long gap sparkline, five-dimension comparison), **Circle detail** (full standings, this-week / all-time), and **You** (editorial header, 30-day aura trend, grouped Highlights + Settings).
- Keep the **weekly Recap** shareable and reachable from both You and Pulse — the out-of-app viral artifact.

**Non-goals (V1 of this plan).**
- No fully-public global feed. Pulse visibility is **friends + shared-circle only** (§7). Public posts are a later toggle.
- No chat rework — chat stays mocked (`ChatView`), as today.
- No real WHOOP/Screen-Time ingestion (still B7/B8); Arena/Pulse render whatever `health_events` already holds.
- No fan-out-on-write feed table. Start fan-out-**on-read** (§8); denormalize only if read latency demands it.

---

## 2. Target information architecture

**Tab bar changes.** `AppTab` today is `today · duel · circle · you`. It becomes:

| Tab | Case | SF Symbol (today) | Title | Root view |
|---|---|---|---|---|
| Today | `.today` | `house` | Today | `TodayView` (unchanged) |
| Arena | `.arena` | `target` | Arena | **`ArenaView`** (new) |
| Pulse | `.pulse` | `sparkles` | Pulse | **`PulseView`** (new) |
| You | `.you` | `person` | You | `YouView` (redesigned) |

`duel` and `circle` are removed as **tab** cases; their content moves *into* Arena and *into pushed detail screens*. Icons in the reference: Arena = the trophy/target glyph, Pulse = the four-point sparkle. Map to `target` and `sparkles` (already in the SF catalog) to avoid custom assets in V1.

**Screen map (before → after).**

```
BEFORE                              AFTER
Today  (tab)                        Today  (tab, unchanged)
Duel   (tab)  ─┐                    Arena  (tab, new)
Circle (tab)  ─┼─ merge ───────────►  ├─ segment: Duels
You    (tab)                          │    ├─ active-duel hero  → Duel detail (push)
                                      │    ├─ "Challenge a friend" (hero action → invite/search)
Sleep   (push from Today)            │    └─ Suggested rivals
Meal    (push from Today)            └─ segment: Circles
Chat    (push from Duel)                   ├─ circle card       → Circle detail (push)
Invite  (push from Circle)                 └─ "Start or join a circle"
Recap   (push from Circle/You)      Pulse  (tab, new) → composer + feed + reactions
Trophies(push from You)             You    (tab, redesigned)
                                    Duel detail  (push from Arena·Duels)   [was the Duel tab body]
                                    Circle detail(push from Arena·Circles) [was the Circle tab body]
                                    Sleep / Meal (push from Today, unchanged)
                                    Chat (push from Duel detail, unchanged)
                                    Invite (push from Arena·Duels + Circle detail)
                                    Recap (push from You + Pulse)
                                    Trophies (push from You, unchanged)
```

**`Route` enum** (`App/RootView.swift`) today: `sleep, meal, chat, invite, recap, trophies`. Add:
- `case duelDetail(challengeID: String)` — the battlefront, pushed from an Arena·Duels hero or a Pulse duel post.
- `case circleDetail(leagueID: String)` — full standings, pushed from an Arena·Circles card.

`chat` stays but is now pushed from `DuelDetailView` (not a tab). `Route` must become `Hashable` with associated values (already `Hashable`; associated `String` ids are fine). `MainShell.destination(for:)` gains the two new cases.

**`-screen` / `-tab` launch args** (`AppStore.applyLaunchArguments`, screenshot workflow) — update to match the reference's own screen names (`arena-duels`, `arena-circles`, `circle`, `duel`, `pulse`, `you`):

| `-screen` value | Effect |
|---|---|
| `arena` / `arena-duels` | `.main`, `tab = .arena`, Duels segment |
| `arena-circles` | `.main`, `tab = .arena`, Circles segment |
| `pulse` | `.main`, `tab = .pulse` |
| `duel` | `.main`, `tab = .arena`, `initialRoute = .duelDetail(mockID)` |
| `circle` | `.main`, `tab = .arena`, `initialRoute = .circleDetail(mockID)` |
| `you` | `.main`, `tab = .you` |
| `sleep`/`meal`/`chat`/`invite`/`recap`/`trophies` | unchanged targets (chat now via duel detail) |

`-tab` valid values become `today · arena · pulse · you`. The old `duel`/`circle` values should be **aliased** (`duel → arena` Duels, `circle → arena` Circles) so existing scripts/`shots/` don't break silently — log a deprecation note.

---

## 3. Design system — reuse vs. new

**Reuse as-is** (`DesignSystem/`): `AuraScreen`, `PushHeader`, `KickerText`, `SectionLabel`, `AuraSegmented` (the `Duels | Circles` and `This week | All-time` switchers), `InitialAvatar`, `ProfileFace`, `StatStrip`, `SettingRow`, `CTABanner`, `Orb`, `MetricRing`, `RetryCard`, `Aura.*` tokens, `AvatarPalette`, `Haptics`, `.tapScale`. The reference's palette/type is already our token set (`Aura.terra` = you, `Aura.sleep`/periwinkle `#8B93D6` = rival, `Aura.sage` = gain).

**New components** (add under `DesignSystem/`):
- **`Sparkline`** — the reference leans on line charts everywhere (duel gap, Pulse post trend, You 30-day aura). There is **no reusable chart helper today** (sparklines are inline SVG in the HTML). Build one `Sparkline(points:[Double], stroke:Color, fill:Bool, showEnd:Bool)` view backed by SwiftUI `Path`/`Canvas`. This is the single most-reused new primitive — build it first.
- **`AvatarStack`** — overlapping avatar pile (`.avstack` / `.pile` in the reference) for circle members and reaction piles.
- **`MovementBadge`** — `▲2 / ▼1 / — / new` rank-delta chip (sage up, terracotta-muted down).
- **`ComparisonBar`** — the centered two-sided duel dimension bar (`you` fill from center-left in `Aura.terra`, rival fill from center-right in periwinkle) with `yv`/`jv` numerals. Generalizes the existing `.track/.fill` idea from `CircleView`.
- **`ReactionButton` / `ReactionBar`** — the `🔥 👏 😤` kudos row with on/off state.
- **`PostComposer`** — the "Share a win…" row with camera affordance.
- **`ChallengeHero`** — the ink-filled "Challenge a friend" card (first-class 1v1 CTA).

**Refactors of existing feature-local components:** `StandingRow` (currently in `CircleView.swift`) moves to `DesignSystem/` and is reused by Circle detail. The Duel tab's face-off + category scoreboard move into `DuelDetailView` and are re-skinned to the reference's `d-lead` / `dim2` layout using `Sparkline` + `ComparisonBar`.

---

## 4. Frontend changes, screen by screen

Each screen names the store data it reads and the `APIClient` method behind it. New `APIClient` methods are defined in §6.1; every one must be implemented in **both** `MockAPIClient` (so `-screen` screenshots keep working with seed data) and `LiveAPIClient`.

### 4.1 Arena — root (`ArenaView`, new tab root)
Segmented `Duels | Circles` (`AuraSegmented`, `@State segment`). Header: `KickerText` season line + serif "Arena" title. Reads a new `store.arena: ArenaOverview?` via `loadArena()`.

**Duels segment.**
- **Active-duel hero** (`a-hero`): for each active challenge — you/opponent avatars + scores, "You +35" lead tag, a thin total-gap `track`, "Open duel →" → `push(.duelDetail(id))`. Data: reuse `GET /challenges?status=active` (already returns `totals.a/b`).
- **`ChallengeHero`** ("Challenge a friend", ink card) → opens invite/search sheet (`push(.invite)` for the shareable-link path, plus an inline search field for real accounts once `GET /users/search` lands — §6.2).
- **Suggested rivals** list (`riv` rows): avatar, name, a *reason* subtitle ("Also on Apple Health", "2 mutual circles", "Beat you last season"), a `Duel` button that calls `POST /challenges` (friend) or mints an invite. Data: new `GET /rivals/suggested` (§6.2).
- States: `RetryCard` on `loadFailures.contains(.arena)`; empty duels → just the `ChallengeHero` + suggestions.

**Circles segment.**
- List of **circle cards** (`circle-card`), one per league the user belongs to (**multi-league already supported** — `GET /leagues` returns an array): serif rank (`#1`, lead-colored if 1st), name, `MovementBadge`, "N members · you lead by X / X behind 1st", `AvatarStack`, total score, chevron → `push(.circleDetail(id))`.
- "Start or join a circle" ghost row → create/join sheet (`POST /leagues`, join by invite).
- Data: **extended** `GET /leagues` (adds per-league `me` rank/delta/points + member avatars — §6.2) so the list renders in one call instead of N standings fetches.

### 4.2 Circle detail (`CircleDetailView`, push — replaces the old Circle tab body)
`PushHeader(circle.name)` + overflow menu. `AuraSegmented(["This week","All-time"])`. Full standings rows (`row` / `row.me`): rank, avatar, name, `MovementBadge`, per-member subtitle ("12-day streak · best sleep"), a progress `bar` (share of leader), score. Foot row "Invite a rival · Both get a free month" → `push(.invite)`.
Data: reuse `GET /leagues/{id}/standings` (already returns `this_week` + `all_time`, `is_me`, `week_number`). New method `circleDetail(leagueID:)`. The old `CircleView`/`circleStandings()` is retired (its content is now this detail).

### 4.3 Duel detail (`DuelDetailView`, push — replaces the old Duel tab body)
`PushHeader("Weekly Duel")` + chat affordance → `push(.chat)`. Body:
- `d-kick` "Day 3 of 7 · pride only" (from `challenge.type` + dates), `d-lead` big "You're ahead by **35**" (from `totals`).
- Players row (You / opponent totals).
- **Gap sparkline** ("The gap · all week") — `Sparkline` over the per-day cumulative lead. **Needs new data**: `GET /challenges/{id}` gains a `series` array (§6.2), computed from `matchup_scores` (which already stores per-day per-category points).
- **By-dimension comparison** — five `ComparisonBar`s (Sleep, Activity, Recovery, Diet, Screen time) with `+12 / −10` margins. Data: `challenge.today[]` already returns per-category a/b for the latest day; the reference shows *current standing per dimension*, so `today[]` suffices for V1 (full per-day-per-category series is a later enhancement).
Data method: `duelDetail(challengeID:)` → `GET /challenges/{id}` (enriched).

### 4.4 Pulse (`PulseView`, new tab root)
Header ("Today · your people" + serif "Pulse"). **`PostComposer`** ("Share a win…") → compose sheet. Feed of **posts**, each a `post` block:
- Header: author avatar + name + relative time.
- Body text + an optional **metric** (big serif number + label, e.g. `94 recovery`, `847 aura`), an optional **`Sparkline`**, an optional **`duelmini`** (You 847 · Jordan 812 · gap +35), or a **`trophychip`** (🏆 7-Day Streak).
- **`ReactionBar`** + **`AvatarStack`** reaction pile ("You, Kai +10").
Post kinds (from the reference): `recovery`/category metric, `duel`, `trophy`, `aura` (your own highlight). Reactions: `fire · clap · muscle` (`🔥 👏 😤`).
Data: new `pulseFeed(cursor:)`, `react(postID:kind:)`/`unreact`, `createPost(...)`. States: `RetryCard` on failure; empty feed → a "quiet feed, invite friends" prompt that routes to Arena·Duels challenge (the acquisition nudge, §8).
The `store.pulse: PulseFeed?` cache + `loadPulse()`; reactions update optimistically then reconcile.

### 4.5 You (redesigned `YouView`)
- **Editorial header** (`p-head`): `ProfileFace`, serif name, "Recovery Club · Rank #1" role line (top league + rank).
- **Stats** (`p-stats`): Streak / Duels won / Trophies — reuse `GET /me/stats`.
- **30-day aura trend** (`p-trend`): `Sparkline` + "↗ +14%". **New light data**: reuse `GET /scores?from&to` (already returns a range) or add `GET /me/trend` (§6.2) to avoid overfetching category detail.
- **Highlights** group (`list`): "Trophy case · 14 of 30" → `push(.trophies)`; "Weekly recap · Ready" → `push(.recap)`.
- **Settings** group: Connected sources (`GET /connections` count), Notifications, Privacy & sharing, Help & support; DEBUG Sign out.
Reads `store.profile` (extended with `trend`); method `profile()` gains the trend, or a separate `profileTrend()`.

### 4.6 Navigation & store wiring
- `AppStore`: add `.arena`, `.pulse` to `AppTab`; extend `DataDomain` with `.arena`, `.pulse` (and keep `.today`, retire `.duel`/`.standings` or repurpose to `.arena`); add `arena`, `pulse` caches + `loadArena()`, `loadPulse()`; update `applyLaunchArguments` per §2.
- `MainShell.destination(for:)`: add `.duelDetail`, `.circleDetail`.
- `FloatingTabBar`: 4 tabs unchanged in count; swap the two middle cases + symbols.
- Detail views (`DuelDetailView`, `CircleDetailView`, `PulseView` compose) should adopt the store cache + `RetryCard` pattern rather than the current "detail views fetch into local `@State` with `try?` and no retry" approach — the feed and duel detail are first-class enough to deserve loading/retry states.

---

## 5. Data model additions

New tables live in a new migration `supabase/migrations/2026070X_pulse_and_arena.sql` (and a companion `..._notifications.sql` for devices). All follow the house rules: **RLS on, default-deny, explicit GRANTs, derived/authored split, `set_updated_at` trigger.** The feed is the **social content store** (§7): posts hold *snapshots*, never foreign keys into `health_events`.

**`public.posts`** — the social content store (shareable snapshots).
| column | type | notes |
|---|---|---|
| `id` | uuid PK | |
| `author_id` | uuid NOT NULL FK→`users` CASCADE | |
| `kind` | text NOT NULL | CHECK (`aura, category, duel, trophy, streak, text`) |
| `body` | text | user caption (moderated; nullable for auto-posts) |
| `snapshot` | jsonb NOT NULL default `{}` | **redacted** numbers only — e.g. `{score, category, delta, series:[…], opponent:{handle,display_name}, gap}`. No raw metrics, no photos of clinical data. |
| `media_url` | text | optional, only for explicitly shareable images (e.g. a meal photo the user chose to share); never auto-populated from health media |
| `visibility` | text NOT NULL default `'friends'` | CHECK (`friends, circle, public`) |
| `league_id` | uuid FK→`leagues` SET NULL | set when `visibility='circle'` |
| `origin` | text NOT NULL default `'user'` | CHECK (`user, auto`) — `auto` = definer-written derived content |
| `created_at` | timestamptz | |
| `deleted_at` | timestamptz | soft-delete for moderation |

Indexes: `(author_id, created_at desc)`, `(league_id, created_at desc)`, partial `where deleted_at is null`.

**`public.reactions`** — kudos.
| column | type | notes |
|---|---|---|
| `id` | uuid PK | |
| `post_id` | uuid NOT NULL FK→`posts` CASCADE | |
| `user_id` | uuid NOT NULL FK→`users` CASCADE | |
| `kind` | text NOT NULL | CHECK (`fire, clap, muscle, respect, rematch`) |
| `created_at` | timestamptz | |
| | | UNIQUE `(post_id, user_id, kind)` |

**`public.post_reports`** — moderation.
`id`, `post_id` FK CASCADE, `reporter_id` FK CASCADE, `reason` text CHECK(`spam, abuse, privacy, other`), `created_at`. UNIQUE `(post_id, reporter_id)`.

**`public.device_tokens`** — APNs registration (B6).
`id`, `user_id` FK CASCADE, `token` text UNIQUE, `platform` text CHECK(`apns`) default `'apns'`, `created_at`, `updated_at`. RLS: owner insert/update/delete; **service_role SELECT** (the push sender reads across users). `revoke all from anon`.

**New SQL functions** (all `public`, mirroring existing definer patterns):
- `are_friends(a uuid, b uuid) returns boolean` — SECURITY DEFINER symmetric accepted-friendship check (avoids RLS self-recursion on `friends`, exactly as `is_league_member` does for leagues).
- `can_see_post(p posts) returns boolean` — DEFINER: `author=uid` OR (`visibility='friends'` AND `are_friends(author,uid)`) OR (`visibility='circle'` AND `is_league_member(league_id)`) OR `visibility='public'`.
- `create_auto_post(p_author uuid, p_kind text, p_snapshot jsonb, p_visibility text, p_league uuid) ` — DEFINER: inserts an `origin='auto'` post. **Called from** `award_trophies()` (trophy posts) and `settle_due_challenges()` (duel-result posts), so derived content flows into the feed the same lazy/inline way scores already do — no new worker tier (§8).
- `suggested_rivals(p_user uuid default auth.uid()) returns setof (user user_public, reason text)` — DEFINER: friends-not-currently-dueling, shared-league members, same connected `source`, past opponents; capped, self-excluded.

---

## 6. Backend changes & the full endpoint surface

### 6.1 iOS `APIClient` protocol additions
New view-model methods (both mock + live), following the existing "return a UI struct, not a DTO" convention (`Core/Networking/APIClient.swift`, mapping in `Mapping.swift`):

| Method | Returns | Backend |
|---|---|---|
| `arenaOverview()` | `ArenaOverview` (active duels + circle summaries + suggested rivals) | `GET /challenges?status=active`, extended `GET /leagues`, `GET /rivals/suggested` |
| `duelDetail(challengeID:)` | `DuelDetail` (lead, gap series, five dims) | extended `GET /challenges/{id}` |
| `circleDetail(leagueID:)` | `CircleStandings` (reused shape) | `GET /leagues/{id}/standings` |
| `suggestedRivals()` | `[SuggestedRival]` | `GET /rivals/suggested` |
| `searchUsers(_ q:)` | `[UserPublicVM]` | `GET /users/search` |
| `challenge(userID:)` | `DuelState` | `POST /challenges` |
| `pulseFeed(cursor:)` | `PulseFeed` | `GET /pulse` |
| `createPost(_:)` | `PulsePost` | `POST /pulse` |
| `react(postID:kind:)` / `unreact(...)` | `PulsePost` | `POST`/`DELETE /pulse/{id}/reactions` |
| `reportPost(postID:reason:)` | `Void` | `POST /pulse/{id}/report` |
| `registerDevice(token:)` / `unregisterDevice` | `Void` | `POST`/`DELETE /devices` |
| `profileTrend()` | `[Double]` (30-day aura) | `GET /me/trend` or `GET /scores` |

`circleStandings()` is repurposed into `circleDetail(leagueID:)`; `duelState()` is superseded by `arenaOverview()` + `duelDetail()`. Keep the old methods until the new screens land, then delete (and drop their fixtures/tests).

### 6.2 Backend endpoints — reuse / extend / new

**Reuse unchanged** (already contract-locked): `POST /auth/apple`, `GET|PATCH|DELETE /me`, `GET /me/stats`, `GET /me/trophies`, `GET /connections` + connect/disconnect, `POST /ingest/events`, `GET /timeline`, sync cursors, `GET /scores/today`, `GET /scores`, `POST /invites` + preview + redeem, `GET /friends`, `POST /friends`, `POST /friends/{id}/block`, `GET /challenges` + `POST /challenges` + accept/decline/rematch, `POST /leagues`, `GET /leagues/{id}`, `POST /leagues/{id}/join`, `GET /leagues/{id}/standings`, `GET /seasons/{id}/recap`.

**Extend (change response shape → regenerate fixtures + bump DTOs):**
- `GET /leagues` — add per-league `me: {rank, delta, points, lead_or_gap}` and `member_avatars: [UserPublic]` so Arena·Circles renders in one call. (Today it returns only `member_count`.) Compute via `recompute_standings` + `all_time_stats`; `delta` = this-week rank vs last-week rank.
- `GET /challenges/{id}` — add `series: [{local_date, a_cumulative, b_cumulative, gap}]` for the gap sparkline, derived from `matchup_scores` (already per-day per-category). Keep `totals` + `today[]`.
- (optional) `GET /scores` already covers the You trend; add thin `GET /me/trend?window=30d → {points:[{local_date, aura}]}` only if the range payload proves too heavy on mobile.

**New (Arena plumbing — the documented gaps):**
- `GET /users/search?q=` — handle / display-name prefix search → `[UserPublic]`. **Fills a real gap**: there is no way to look up a user today (`POST /friends` needs a raw UUID). Rate-limited; returns only `user_public` projection.
- `GET /rivals/suggested` — `suggested_rivals()` → `[{user:UserPublic, reason}]`.
- `POST /friends/{id}/accept` — transition a `pending` inbound edge to `accepted`. **Fills a gap**: today only invite-redeem reaches `accepted`. (Optionally `…/unfriend`, `…/unblock` to round out the lifecycle.)

**New (Pulse — new `pulse` Edge Function directory):**
- `GET /pulse?cursor=&limit=` — **fan-out-on-read**: `select … from posts where deleted_at is null and can_see_post(posts) order by created_at desc`, cursor-paginated, with reaction aggregates + the caller's own reactions joined. Never touches `health_events`.
- `POST /pulse` — create a post. For metric kinds, the **server builds the snapshot from the caller's own derived tables** (`aura_scores`, `daily_scores`, `matchup_scores`) so numbers can't be forged client-side; the client sends only `kind`, optional `body`, `visibility`, `league_id`. Text/PII passes a minimal moderation check (§8).
- `DELETE /pulse/{id}` — soft-delete own post.
- `POST /pulse/{id}/reactions {kind}` / `DELETE /pulse/{id}/reactions/{kind}` — react / un-react (idempotent via the UNIQUE constraint).
- `POST /pulse/{id}/report {reason}` — insert a `post_reports` row.

**New (Notifications / B6 — new `devices` function + push sender):**
- `POST /devices {token, platform}` / `DELETE /devices/{token}` — register/unregister APNs token.
- Server-side push on: reaction-to-your-post (the kudos loop), duel lead-change / settle, trophy award, friend request + accept. Sent from the same definer paths that already run on read (settlement/award) plus a reaction handler — no new queue for V1 (§8). APNs delivery sits behind an interface and is **deferred behind a real signing team**, exactly as `PollingRealtimeClient` defers realtime today; until then it's a no-op sender so the endpoints and tokens exist but nothing is dispatched.

### 6.3 RLS & GRANTs for the new tables
| Table | Policies | GRANTs |
|---|---|---|
| `posts` | `select`: `deleted_at is null AND can_see_post(posts)`; `insert` check: `author_id=auth.uid() AND origin='user'`; `update`(soft-delete) using+check `author_id=auth.uid()` | `authenticated`: SELECT, INSERT, UPDATE · `service_role`: SELECT, INSERT (auto-posts + moderation) |
| `reactions` | `select`: `exists(post where can_see_post)`; `insert` check: `user_id=auth.uid() AND can_see_post(post)`; `delete`: `user_id=auth.uid()` | `authenticated`: SELECT, INSERT, DELETE |
| `post_reports` | `insert` check: `reporter_id=auth.uid()`; no select for authenticated | `authenticated`: INSERT · `service_role`: SELECT |
| `device_tokens` | `for all` (auth): `user_id=auth.uid()` | `authenticated`: SELECT, INSERT, UPDATE, DELETE · `service_role`: SELECT |

`can_see_post` / `are_friends` are `SECURITY DEFINER` to avoid RLS recursion (same technique as `is_league_member`). **These feed-visibility predicates are the highest-risk code in the plan — concentrate test effort here (§7, §9).**

---

## 7. Privacy: the sensitive / social decoupling

This is the load-bearing architectural commitment and it matches the existing "shareable vs sensitive split" (`backend-plan.md:220`).

- **Sensitive store** = `health_events` (+ `oauth_tokens`, raw `daily_scores` inputs). Strictly owner-only (`user_id = auth.uid()`), never exposed to any social read path. Unchanged.
- **Social content store** = `posts` (+ `reactions`). A post is a **snapshot taken at share time**, containing only already-shareable, redacted values (scores, deltas, badges, an opponent's public handle) — never raw metrics, never clinical media. The feed read path (`GET /pulse`) selects from `posts` and **never joins back to `health_events`**. This is what "the social layer never touches the sensitive store directly" means in practice, and it's enforced structurally: `posts.snapshot` is jsonb with no FK into health data.
- **Server-side redaction**: snapshots for metric posts are assembled server-side from the caller's own derived tables, so the client neither forges numbers nor smuggles raw data into a post.
- **RLS is the single authorization boundary.** Visibility (`friends` / `circle`) is expressed as RLS predicates via `can_see_post`. Endpoints add convenience, not authorization — a direct PostgREST read of `posts` would be gated identically.

---

## 8. Evaluation of the proposed system design

**Verdict: sound, and ~80% already the architecture you have — adopt it, with two corrections.** Point-by-point against what's actually built:

| Proposed | Assessment |
|---|---|
| **1. Health-sync pipeline → sensitive time-series store the social layer never touches** | ✅ **Already true.** `health_events` is owner-only RLS; derived tables (`aura_scores`, `standings`, `matchup_scores`, `trophies`) are definer-write-only projections. Keep it. |
| **2. Social content store receives snapshots when users share; sensitive/social decoupled** | ✅ **Correct and the right call.** This is exactly the `posts.snapshot` design (§5, §7). It's the strongest part of your proposal — endorse strongly. It generalizes the existing "shareable projections" pattern to user-authored content. |
| **3. RLS as the single authorization boundary; test effort concentrates there** | ✅ **Already the project spine**, and correct to double down. Caveat: feed-visibility predicates (`can_see_post`, symmetric `are_friends`) are the hardest RLS you'll write and *must* use `SECURITY DEFINER` helpers to avoid recursion. "Single boundary" holds only if every new read path is RLS-gated (it is — even PostgREST would be). |
| **4. Mostly-stateless reads; fan-out-on-read to start; direct-to-DB PostgREST for the bulk; no backend service** | ⚠️ **Half-right — one reversal to flag.** "Stateless request/response reads" and "fan-out-on-read to start" are ✅ correct and cheap. But **direct-to-DB PostgREST contradicts a deliberate, documented decision** (`backend/README.md:68-70`: Edge Functions were chosen *over* PostgREST so the contract stays table-shape-independent). The entire iOS DTO layer + OpenAPI + fixture-lock tests depend on that stable boundary, and a fast-iterating feed makes stability *more* valuable, not less. **Recommendation: keep the thin Edge-Function contract boundary.** You still get statelessness and "no service to maintain" — the functions are near-pass-through reads of precomputed/snapshot tables. Adopt the spirit (stateless, serve-from-precomputed), not the letter (raw PostgREST). |
| **5. Async workers via triggers + Edge Functions for fan-out, notifications, derived content, moderation — minimal** | ⚠️ **Over-specified for V1; slightly self-contradictory.** Fan-out-**on-read** needs *no* fan-out worker at all — you assemble the feed at read time. Derived content (trophy/duel auto-posts) already has a home: the inline/lazy definer functions that run on read today (`settle_due_challenges`, `award_trophies`) — just have them call `create_auto_post` (§5). So V1 needs **zero** new worker tier. Reserve async for two things only: **notifications** (a reaction/settlement push sender) and **moderation** (see below). If/when feed reads get slow, *then* add a fan-out-on-write denormalized feed table — not before. Note the operational gotcha if you do add trigger→Edge-Function fan-out: new function dirs need a full stack restart and `_shared` edits need an edge-runtime restart. |
| **6. Push notifications as the freshness/engagement channel instead of persistent connections** | ✅ **Correct for friend-scale V1**, and consistent with the existing `PollingRealtimeClient` abstraction (no persistent tier today). This is B6. It's also what makes the kudos loop actually viral — a reaction must reach the recipient's lock screen. Build `POST /devices` + a push sender behind an interface; keep it a no-op until there's a signing team. |

**Two things the proposal under-weights:**
- **Moderation is not optional for a text feed.** The moment users type free text ("Share a win…"), you need at minimum report + block + soft-delete (all in §5/§6) and ideally a lightweight profanity/PII screen on `POST /pulse`. This is a launch-blocker, not a nice-to-have — call it out explicitly rather than folding it into "workers."
- **Fan-out-on-read has a tail.** It's right to *start* there, but log/observe feed-query latency; the migration path to fan-out-on-write is a denormalized `feed_entries(user_id, post_id, created_at)` table populated by `create_auto_post` + a friend/circle fan-out. Design `posts` so that swap is additive (it is).

**Net:** decoupled stores + RLS + snapshot-on-share + push = the right backbone, most of it already yours. Drop the direct-PostgREST reversal, simplify the worker story to "inline derived content + one push sender + moderation," and this design is good to build. §5–§7 above encode exactly this.

---

## 9. Contracts, DTOs & fixtures

The app and server join at `backend/contracts/openapi.yaml` (truthful-not-aspirational: a path appears only once implemented). For each **extend/new** endpoint:
1. Add/modify the path + inline request/response `examples` in `openapi.yaml`.
2. `cd backend && npm run fixtures` → regenerates `contracts/fixtures/<operationId>.json` (the mock client reads these; the iOS test target bundles them).
3. Add/adjust hand-written DTOs in `ios/HealthLeague/Core/Networking/DTOs/`: `LeagueDTO` (+`me`, `member_avatars`), `ChallengeDTO` (+`series`), new `PulsePostDTO`, `PulseReactionDTO`, `PulseFeedDTO`, `SuggestedRivalDTO` (reuses `UserPublicDTO`), `DeviceTokenDTO`.
4. Add decode assertions to `HealthLeagueTests/DTOFixtureTests.swift` — the contract lock. New tests: `testGetPulseFeed`, `testCreatePost`, `testReact`, `testGetLeaguesEnriched`, `testDuelSeries`, `testSuggestedRivals`, `testSearchUsers`.
5. Update `Mapping.swift` for each new view-model translation.

Keep `MockAPIClient` seed data current for every new method so the `-screen arena-duels|arena-circles|pulse|duel|circle|you` screenshots render without a backend.

---

## 10. Testing strategy

**Backend `smoke-test.sh`** (extend the ~70 checks; add a "Restructure" section):
- Enriched `GET /leagues` returns caller `me.rank`/`delta`; `GET /challenges/{id}.series` is monotonic in day and matches `matchup_scores`.
- `GET /users/search` returns only `user_public` fields; excludes nothing sensitive. `POST /friends/{id}/accept` transitions `pending→accepted`; non-recipient gets 403/409.
- **Pulse RLS (highest priority):** a `friends`-visibility post is visible to an accepted friend, **invisible to a stranger** (third party sees 0), and visible to a `circle` post only for `is_league_member`. Reaction dedupe (double-react = one row). Report inserts; author soft-delete hides the post. **Direct forgery: a client-inserted `posts` row with `origin='auto'` is rejected** (WITH CHECK), mirroring the existing `aura_scores` forgery test.
- Auto-post: settling a duel and awarding a trophy each create an `origin='auto'` post visible to friends.
- `DELETE /me` cascades `posts`, `reactions`, `device_tokens` to 0 (extend the cleanup assertions).

**iOS unit/fixture tests:** the new `DTOFixtureTests` above + `Mapping` tests for `arenaOverview`, `duelDetail` (series), `pulseFeed`.

**iOS UI tests** (`SpineFlowUITests`, against the live local stack): extend the existing walk — after Today, tap **Arena** → assert Duels segment shows the seeded active duel hero + "Challenge a friend"; switch to **Circles** → assert the seeded "Recovery Club" card with a rank; tap it → Circle detail standings render; open the duel → Duel detail shows the lead number + dimension bars; tap **Pulse** → assert the seeded feed renders at least one post and a reaction toggles. `seed-dev.sh` gains: a couple of `posts` (one auto duel-result, one user aura post) + a reaction, so the feed isn't empty.

---

## 11. Milestones (staged, dependency-ordered)

Each stage is independently shippable and maps to the existing F/B tracks. Frontend-only stages need no backend deploy.

- **Stage 0 — Tab restructure (frontend only; extends F-track).** Rename `AppTab` to `today · arena · pulse · you`; `ArenaView` wraps the *existing* Duel + Circle bodies behind `AuraSegmented`; `PulseView` ships as a styled placeholder ("coming soon" / mock feed). New `Route` cases + `-screen`/`-tab` remap (with old-value aliases). Ship the new 4-tab shell with zero backend change. Update `shots/` + memory screenshot workflow.
- **Stage 1 — Arena live + detail redesigns (F + B).** Backend: extend `GET /leagues` (rank/delta/avatars), `GET /challenges/{id}` (series), add `GET /users/search`, `GET /rivals/suggested`, `POST /friends/{id}/accept`. Frontend: `Sparkline`, `ComparisonBar`, `AvatarStack`, `MovementBadge`, `ChallengeHero`; `DuelDetailView` (gap sparkline + five dims), `CircleDetailView`, Arena·Duels (hero + challenge + suggestions), Arena·Circles (multi-league cards).
- **Stage 2 — Pulse feed (F + B; the big one).** `posts`/`reactions`/`post_reports` tables + RLS + `are_friends`/`can_see_post`/`create_auto_post`; `pulse` Edge Function (feed/create/react/report); auto-posts wired into `settle_due_challenges` + `award_trophies`; moderation (report/block/soft-delete + minimal text screen). Frontend: `PulseView`, `PostComposer`, `ReactionBar`, post-kind cells.
- **Stage 3 — You redesign + trend (F, small B).** Editorial header, 30-day `Sparkline` trend (`GET /me/trend` or reuse `/scores`), grouped Highlights + Settings. Recap reachable from Pulse.
- **Stage 4 — Notifications (B6, F8).** `device_tokens` + `POST/DELETE /devices`; push senders on reactions/duel/trophy/friend behind a no-op-until-signed interface; iOS APNs registration. This closes the viral kudos loop.
- **Later:** fan-out-on-write `feed_entries` (only if read latency demands), public-visibility posts, per-day-per-dimension duel series, richer moderation.

**Cross-cutting done-criteria:** `smoke-test.sh` green (incl. the new RLS/forgery checks), `DTOFixtureTests` green (contract locked), both UI tests green against the local stack, and `-screen` screenshots for all six reference screens match the spec.

---

## 12. Risks & callouts

- **"Arena" name** carries prior baggage as a rejected design-direction; confirm the label before it ships into analytics/deep-links (cheap to change now, expensive later).
- **IA break:** removing the `duel`/`circle` tabs changes deep-link / `-screen` targets. Alias old values (§2) and grep `shots/`, UI tests, and any deep-link handling before merge.
- **Feed-visibility RLS is the top correctness risk.** A wrong predicate leaks health-adjacent social content. It gets the heaviest smoke-test coverage and a `SECURITY DEFINER` helper to avoid recursion.
- **Moderation is a launch-blocker** for a text feed (§8) — not deferrable to "later."
- **Snapshot redaction must be server-side** — never trust client-supplied numbers or let raw metrics/photos into `posts`.
- **APNs needs a real signing team;** keep the push sender behind an interface (like `PollingRealtimeClient`) so Stages 0–3 don't block on it.
- **Don't reverse the Edge-Function contract boundary** (§8) — the whole contract/fixture/DTO-lock pipeline rests on it.
