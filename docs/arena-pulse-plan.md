# Health League — Arena · Pulse · Profile Restructure Plan

> Scope: a coordinated **frontend + backend** change set that (1) collapses competition into a single **Arena** tab (Duels / Circles switcher, with "Challenge a friend" kept first-class), (2) adds a new **Pulse** social feed as the daily-return + kudos loop, and (3) redesigns the **Duel**, **Circle**, and **You** surfaces. Because the stated goal is a *viral* launch, this plan also covers the launch-readiness surface the raw redesign omits: **cold-start / empty states (§4.7), a friend-management surface (§4.8), instrumentation (§6.7), deep-linked notifications (§6.4), feed freshness/pagination (§6.5), and anti-abuse (§6.6).** The visual spec is `Aura - Duel, Circle, Profile (reference).html` at the repo root; the seven net-new screens are specced in `docs/new-screens-design-brief.md`. This plan extends the existing `frontend-plan.md` (F0-F9) and `backend-plan.md` (B0-B8); it does not replace them. It is complemented by `docs/data-source-and-scoring-plan.md`, which owns Apple Health, Screen Time, scoring freshness, and source eligibility. Where the reference asks for something already built, we **reuse**; where it needs new plumbing, we **add**, and we say which is which. The client stays untrusted input; privacy stays enforced in the schema (§7). A dedicated section (§8) evaluates the proposed system design and reconciles it with what is actually built.
>
> Naming caveat: "Arena" was previously a *rejected design direction* name (`health-league-aura-direction` memory). The reference re-appropriates it as the competition tab. We adopt it, but the name is cheap to change late — it is a single `AppTab` case + a few strings.

---

## 1. Goals & non-goals

**Goals.**
- One competition tab (**Arena**) with a `Duels | Circles` segmented switcher; the 1v1 **Challenge a friend** invite stays a hero action so the strongest viral hook is never buried.
- A **Pulse** feed: friends'/circle moments (aura, recovery, duel updates, trophies) with one-tap **reactions/kudos**, plus a composer.
- Redesigned **Duel detail** (the "battlefront": lead number, week-long gap sparkline, five-dimension comparison), **Circle detail** (full standings, this-week / all-time), and **You** (editorial header, 30-day aura trend, grouped Highlights + Settings).
- Keep the **weekly Recap** shareable and reachable from both You and Pulse — the out-of-app viral artifact.
- **Launch-ready, not just feature-complete:** every new surface has a designed *empty state* (§4.7); the viral loop is *instrumented* (§6.7); kudos/duel pushes *deep-link* to the exact object (§6.4); the feed *paginates and refreshes* (§6.5); the social layer has *anti-abuse* controls beyond content moderation (§6.6).

**Non-goals (V1 of this plan).**
- No fully-public global feed. Pulse visibility is **friends + shared-circle only** (§7). Public posts are a later toggle.
- No chat rework — chat stays mocked (`ChatView`), as today.
- No provider plumbing. Apple Health foreground/background sync, Family Controls, DeviceActivity, Screen Time aggregate upload, score freshness, and source cleanup are owned by `docs/data-source-and-scoring-plan.md`. Arena/Pulse consumes the resulting `scores`, `daily_scores`, `aura_scores`, `matchup_scores`, and source-state fields.
- No fan-out-on-write feed table. Start fan-out-**on-read** (§8); denormalize only if read latency demands it.
- No referral/subscription system. The "both get a free month" copy (Circle detail) implies billing that does not exist — it is **placeholder copy** and a separate product decision (§12), not built here.

---

## 2. Target information architecture

**Tab bar changes.** `AppTab` today is `today · duel · circle · you`. It becomes:

| Tab | Case | SF Symbol (today) | Title | Root view |
|---|---|---|---|---|
| Today | `.today` | `house` | Today | `TodayView` (**one nav rewire — §4.6**) |
| Arena | `.arena` | `target` | Arena | **`ArenaView`** (new) |
| Pulse | `.pulse` | `sparkles` | Pulse | **`PulseView`** (new) |
| You | `.you` | `person` | You | `YouView` (redesigned) |

`duel` and `circle` are removed as **tab** cases; their content moves *into* Arena and *into pushed detail screens*. Icons in the reference: Arena = the trophy/target glyph, Pulse = the four-point sparkle. Map to `target` and `sparkles` (already in the SF catalog) to avoid custom assets in V1.

**Screen map (before → after).**

```
BEFORE                              AFTER
Today  (tab)                        Today  (tab; jump-to-duel button rewired)
Duel   (tab)  ─┐                    Arena  (tab, new)
Circle (tab)  ─┼─ merge ───────────►  ├─ segment: Duels   (empty state §4.7)
You    (tab)                          │    ├─ active-duel hero  → Duel detail (push)
                                      │    ├─ "Challenge a friend" (hero → People·Find)
Sleep   (push from Today)            │    └─ Suggested rivals
Meal    (push from Today)            └─ segment: Circles  (empty state §4.7)
Chat    (push from Duel)                   ├─ circle card       → Circle detail (push)
Invite  (push from Circle)                 └─ "Start or join a circle"
Recap   (push from Circle/You)      Pulse  (tab, new) → composer + feed (empty state §4.7)
Trophies(push from You)             You    (tab, redesigned)
                                    NEW screens (§4.8, design brief):
                                      People (push)   — Friends / Requests / Find
                                      Compose (sheet) — "Share a win"
                                      Post detail (push) — deep-link + reaction list
                                    Duel detail  (push from Arena·Duels)
                                    Circle detail(push from Arena·Circles)
                                    Sleep / Meal (push from Today, unchanged)
                                    Chat (push from Duel detail, unchanged)
                                    Invite (push from People + Circle detail)
                                    Recap (push from You + Pulse)
                                    Trophies (push from You, unchanged)
```

**`Route` enum** (`App/RootView.swift`) today: `sleep, meal, chat, invite, recap, trophies`. Add:
- `case duelDetail(challengeID: String)` — the battlefront, pushed from an Arena·Duels hero or a Pulse duel post.
- `case circleDetail(leagueID: String)` — full standings, pushed from an Arena·Circles card.
- `case people(segment: PeopleSegment = .friends)` — friend management (§4.8); friend-request pushes open it on `.requests`.
- `case pulsePost(postID: String)` — single-post detail (§4.8), the deep-link target for reaction pushes.

`Compose` is a **modal sheet** (`.sheet`), not a `Route` push — presented from the Pulse composer and from any "share" affordance. `chat` stays but is now pushed from `DuelDetailView`. `Route` keeps its `Hashable` conformance (associated `String`/enum values are fine). `MainShell.destination(for:)` gains the four new push cases.

**`-screen` / `-tab` launch args** (`AppStore.applyLaunchArguments`, screenshot workflow) — match the reference's own screen names plus the new screens:

| `-screen` value | Effect |
|---|---|
| `arena` / `arena-duels` | `.main`, `tab = .arena`, Duels segment |
| `arena-circles` | `.main`, `tab = .arena`, Circles segment |
| `pulse` | `.main`, `tab = .pulse` |
| `duel` | `.main`, `tab = .arena`, `initialRoute = .duelDetail(mockID)` |
| `circle` | `.main`, `tab = .arena`, `initialRoute = .circleDetail(mockID)` |
| `people` | `.main`, `tab = .arena`, `initialRoute = .people(.friends)` |
| `requests` | `.main`, `tab = .arena`, `initialRoute = .people(.requests)` |
| `compose` | `.main`, `tab = .pulse`, presents the Compose sheet |
| `post` | `.main`, `tab = .pulse`, `initialRoute = .pulsePost(mockID)` |
| `you` | `.main`, `tab = .you` |
| `sleep`/`meal`/`chat`/`invite`/`recap`/`trophies` | unchanged targets (chat now via duel detail) |

**New `-empty` flag** (DEBUG): makes `MockAPIClient` return empty datasets (no duels, no circles, no friends, no posts), so **any** `-screen` renders its zero-state variant for screenshots — e.g. `-screen pulse -empty`. This is how the §4.7 empty states get captured in the shots workflow without a special build.

`-tab` valid values become `today · arena · pulse · you`. The old `duel`/`circle` values are **aliased** (`duel → arena` Duels, `circle → arena` Circles) so existing scripts/`shots/` don't break silently — log a deprecation note.

---

## 3. Design system — reuse vs. new

**Canonical orb system (`aura-orb.js`).** The root-level `aura-orb.js` custom element is the canonical behavior/visual spec for the app's identity primitive: one stored `hue` per user drives every personal orb, with `initials` or `value`, optional `shape="fill"`, and `animate` only for hero surfaces. SwiftUI's existing `DesignSystem/Orb.swift` should be brought into parity with this model rather than continuing as a separate fixed-gradient treatment. This plan uses that orb everywhere a person, Aura score, or empty-state identity appears: Today hero, Duel face-off, Arena rival rows, People rows, Pulse authors/reactions, Compose moment cards, Post detail, You header, invite links, and share cards. No new screen should introduce ad hoc circular avatar styling unless it is a real user photo layered above/inside the same orb frame.

**Reuse as-is, after orb parity** (`DesignSystem/`): `AuraScreen`, `PushHeader`, `KickerText`, `SectionLabel`, `AuraSegmented` (2-option: `Duels | Circles`, `This week | All-time`), `InitialAvatar`, `ProfileFace`, `StatStrip`, `SettingRow`, `CTABanner`, `Orb`, `MetricRing`, `RetryCard`, `Aura.*` tokens, `AvatarPalette`, `Haptics`, `.tapScale`. The reference's palette/type is already our token set (`Aura.terra` = you, `Aura.sleep`/periwinkle `#8B93D6` = rival, `Aura.sage` = gain).

**New components** (add under `DesignSystem/`):
- **`Sparkline`** — the reference leans on line charts everywhere (duel gap, Pulse post trend, You 30-day aura). There is **no reusable chart helper today** (sparklines are inline SVG in the HTML). Build one `Sparkline(points:[Double], stroke:Color, fill:Bool, showEnd:Bool)` view backed by SwiftUI `Path`/`Canvas`. Ships with an **accessibility summary** (`accessibilityValue` = start→end + trend, §4.9). The single most-reused new primitive — build it first.
- **`AvatarStack`** — overlapping `aura-orb.js`-equivalent orb pile (`.avstack` / `.pile`) for circle members and reaction piles.
- **`MovementBadge`** — `▲2 / ▼1 / — / new` rank-delta chip (sage up, terracotta-muted down).
- **`ComparisonBar`** — the centered two-sided duel dimension bar (`you` fill from center-left in `Aura.terra`, rival fill from center-right in periwinkle) with `yv`/`jv` numerals. Generalizes the `.track/.fill` idea from `CircleView`.
- **`ReactionButton` / `ReactionBar`** — the `🔥 👏 😤` kudos row with on/off state + optimistic toggle (§6.5).
- **`PostComposer`** — the "Share a win…" row with camera affordance (opens the Compose sheet).
- **`ChallengeHero`** — the ink-filled "Challenge a friend" card (first-class 1v1 CTA).
- **`EmptyState`** — a reusable zero-state: dim `aura-orb.js`-equivalent orb / faded orb cluster + serif headline + muted subcopy + primary CTA + optional ghost link. Replaces the bespoke empty view currently hand-rolled in `DuelView`. Used by all §4.7 states.
- **`SegmentedTriple`** — a **3-option** variant of `AuraSegmented` (People: `Friends | Requests | Find`). The existing control is 2-option only.
- **`CountBadge`** — small terracotta count pill for the pending friend-requests indicator (§4.8).
- **`AudiencePicker`** + **`MomentPicker`** — Compose-only: the "to Friends ▾" audience chip and the selectable "pick a moment" cards (§4.8).

**Refactors of existing feature-local components:** `StandingRow` (currently in `CircleView.swift`) moves to `DesignSystem/` and is reused by Circle detail. The Duel tab's face-off + category scoreboard move into `DuelDetailView` and are re-skinned to the reference's `d-lead` / `dim2` layout using `Sparkline` + `ComparisonBar`.

---

## 4. Frontend changes, screen by screen

Each screen names the store data it reads and the `APIClient` method behind it. New `APIClient` methods are defined in §6.1; every one must be implemented in **both** `MockAPIClient` (so `-screen` screenshots keep working, incl. `-empty`) and `LiveAPIClient`.

### 4.1 Arena — root (`ArenaView`, new tab root)
Segmented `Duels | Circles` (`AuraSegmented`, `@State segment`). Header: `KickerText` season line + serif "Arena" title. Reads a new `store.arena: ArenaOverview?` via `loadArena()`.

**Duels segment.**
- **Active-duel hero** (`a-hero`): for each active challenge — you/opponent avatars + scores, "You +35" lead tag, a thin total-gap `track`, "Open duel →" → `push(.duelDetail(id))`. Data: reuse `GET /challenges?status=active` (already returns `totals.a/b`).
- **`ChallengeHero`** ("Challenge a friend", ink card) → `push(.people(.find))` (the search/invite surface, §4.8).
- **Suggested rivals** list (`riv` rows): avatar, name, a *reason* subtitle ("Also on Apple Health", "2 mutual circles", "Beat you last season"), a `Duel` button that calls `POST /challenges` (friend) or mints an invite. Data: new `GET /rivals/suggested` (§6.2).
- States: `RetryCard` on `loadFailures.contains(.arena)`; **empty →** the Arena·Duels empty state (§4.7).

**Circles segment.**
- List of **circle cards** (`circle-card`), one per league the user belongs to (**multi-league already supported** — `GET /leagues` returns an array): serif rank (`#1`, lead-colored if 1st), name, `MovementBadge`, "N members · you lead by X / X behind 1st", `AvatarStack`, total score, chevron → `push(.circleDetail(id))`.
- "Start or join a circle" ghost row → create/join sheet (`POST /leagues`, join by invite).
- **Empty →** the Arena·Circles empty state (§4.7).
- Data: **extended** `GET /leagues` (adds per-league `me` rank/delta/points + member avatars — §6.2) so the list renders in one call instead of N standings fetches.

### 4.2 Circle detail (`CircleDetailView`, push — replaces the old Circle tab body)
`PushHeader(circle.name)` + overflow menu. `AuraSegmented(["This week","All-time"])`. Full standings rows (`row` / `row.me`): rank, avatar, name, `MovementBadge`, per-member subtitle ("12-day streak · best sleep"), a progress `bar` (share of leader), score. Foot row "Invite a rival" → `push(.invite)`. (The "free month" sub-copy is placeholder — §1, §12.)
Data: reuse `GET /leagues/{id}/standings` (already returns `this_week` + `all_time`, `is_me`, `week_number`). New method `circleDetail(leagueID:)`. The old `CircleView`/`circleStandings()` is retired (its content is now this detail).

### 4.3 Duel detail (`DuelDetailView`, push — replaces the old Duel tab body)
`PushHeader("Weekly Duel")` + chat affordance → `push(.chat)`. Body:
- `d-kick` "Day 3 of 7 · pride only" (from `challenge.type` + dates), `d-lead` big "You're ahead by **35**" (from `totals`).
- Players row (You / opponent totals).
- **Gap sparkline** ("The gap · all week") — `Sparkline` over the per-day cumulative lead. **Needs new data**: `GET /challenges/{id}` gains a `series` array (§6.2), computed from `matchup_scores` (which already stores per-day per-category points).
- **By-dimension comparison** — five `ComparisonBar`s (Sleep, Activity, Recovery, Diet, Screen time) with `+12 / −10` margins. Data: `challenge.today[]` per-category a/b. **Screen time has no ingestion until B8** → that bar renders a muted "No data yet" state, not a fake 0 (§12).
Data method: `duelDetail(challengeID:)` → `GET /challenges/{id}` (enriched).

### 4.4 Pulse (`PulseView`, new tab root)
Header ("Today · your people" + serif "Pulse"). **`PostComposer`** ("Share a win…") → **Compose sheet** (§4.8). Feed of **posts**, each a `post` block:
- Header: author avatar + name + relative time; tap → `push(.pulsePost(id))`.
- Body text + an optional **metric** (big serif number + label, e.g. `94 recovery`, `847 aura`), an optional **`Sparkline`**, an optional **`duelmini`** (You 847 · Jordan 812 · gap +35 → tap opens `duelDetail`), or a **`trophychip`** (🏆 7-Day Streak).
- **`ReactionBar`** (optimistic, §6.5) + **`AvatarStack`** reaction pile ("You, Kai +10").
Post kinds: `aura`, `category`, `duel`, `trophy`, `streak`, `text`. Reactions: `fire · clap · muscle` (`🔥 👏 😤`).
Data: `pulseFeed(cursor:)` (paginated, §6.5), `react/unreact`, `createPost`. **Freshness:** pull-to-refresh + refetch-on-foreground (§6.5). **Empty →** the Pulse empty state (§4.7) — the #1 acquisition surface.
The `store.pulse: PulseFeed?` cache + `loadPulse()`; a per-post row context menu offers **Report / Hide** (§6.6).

### 4.5 You (redesigned `YouView`)
- **Editorial header** (`p-head`): `ProfileFace`, serif name, "Recovery Club · Rank #1" role line (top league + rank).
- **Stats** (`p-stats`): Streak / Duels won / Trophies — reuse `GET /me/stats`.
- **30-day aura trend** (`p-trend`): `Sparkline` + "↗ +14%". **New light data**: `GET /me/trend` (§6.2) or reuse `GET /scores?from&to`.
- **Highlights** group (`list`): "Trophy case · 14 of 30" → `push(.trophies)`; "Weekly recap · Ready" → `push(.recap)`.
- **Settings** group: Connected sources (`GET /connections` count), Notifications, Privacy & sharing, Help & support; DEBUG Sign out. Add a **People / Friends** entry → `push(.people)` (a second route in besides Arena).
Reads `store.profile` (extended with `trend`).

### 4.6 Navigation & store wiring
- **Today nav rewire (correctness fix).** `TodayView`'s orb delta / "you lead Jordan by 35" button currently jumps to the **`.duel` tab, which this plan deletes.** Rewire it: if there's an active duel → `push(.duelDetail(id))`; else → `tab = .arena` (Duels segment). **Grep the codebase for every `.duel` / `.circle` `AppTab` reference and every `-tab duel|circle` usage before merge** — `TodayView` is the known one; confirm there are no others (timeline `Destination` cases route to `.sleep`/`.meal` and are safe).
- `AppStore`: add `.arena`, `.pulse` to `AppTab`; extend `DataDomain` with `.arena`, `.pulse` (retire/repurpose `.duel`/`.standings`); add `arena`, `pulse` caches + `loadArena()`, `loadPulse()`; update `applyLaunchArguments` per §2 (incl. `-empty`).
- `MainShell.destination(for:)`: add `.duelDetail`, `.circleDetail`, `.people`, `.pulsePost`; present Compose as a `.sheet`.
- **Deep-link entry:** add `AppStore.handle(_ deeplink: Deeplink)` that maps a push/universal-link into `tab` + `initialRoute` — the same mechanism `applyLaunchArguments` already uses (§6.4).
- `FloatingTabBar`: 4 tabs unchanged in count; swap the two middle cases + symbols.
- Detail views (`DuelDetailView`, `CircleDetailView`, `PulseView`, `PeopleView`) adopt the store cache + `RetryCard` pattern rather than the current "detail views fetch into local `@State` with `try?` and no retry" — the feed, duel, and people surfaces are first-class enough to deserve loading/retry states.

### 4.7 Cold-start & empty states  *(new — the #1 gap for a viral launch)*
A viral launch means most week-1 sessions are *empty*: no friends, no circle, no duel, no feed. Each new surface gets a designed zero-state via the `EmptyState` component; full copy/layout in the design brief. All are screenshot-able with `-screen <x> -empty`.
- **Pulse empty** — composer stays; hero "Your circle's quiet." → primary **"Find people →"** (`push(.people(.find))`) + ghost "Share your invite link". This is the acquisition surface, so it converts, not just informs.
- **Arena·Duels empty** — `ChallengeHero` promoted to top; suggested rivals below; brand-new fallback (no suggestions) → "Invite from contacts / Share invite link".
- **Arena·Circles empty** — "No circles yet." → **Start a circle** card + **Join with a code** field; optional "friends' circles" suggestions.
- **People·Requests / Find empty** — "No requests right now." / suggested rivals + invite-link box (§4.8).
- **Partial empties** — has friends but no posts today ("No moves yet today — be the first"), in a circle mid-first-season, etc. Enumerated in the brief.
- **Post-onboarding nudge (optional, decision):** an optional "Find your people" step after `ConnectView` (`STEP 3 OF 3`) instead of dropping new users on Today. Ships behind a flag; default on for new installs.

### 4.8 New social screens: People · Compose · Post detail  *(new)*
Full visual specs in `docs/new-screens-design-brief.md`. Summary:
- **`PeopleView`** (`Route.people(segment:)`, push) — `SegmentedTriple` `Friends | Requests | Find`. **Friends:** searchable list, `Duel` pill per row. **Requests:** incoming (Accept/Decline) + outgoing (Pending); owns the `CountBadge`. **Find:** user search (`GET /users/search`), suggested rivals, invite-link box. Reached from Arena `ChallengeHero`, Pulse empty, You, and friend-request pushes.
- **`ComposeView`** (`.sheet`) — audience picker (Friends / a Circle), **`MomentPicker`** (Today's aura / a category high / a streak / a duel result — server fills the number so it can't be forged, §7), optional caption + photo, a live post-card preview, and a muted footnote "Only scores are shared — never your raw health data." Posts via `POST /pulse`.
- **`PostDetailView`** (`Route.pulsePost(id)`, push) — the full post card, `ReactionBar` with counts, a **"Reacted by"** list (who + which emoji), and a contextual CTA ("View duel →" / "View trophy case →"). The deep-link target for reaction pushes (§6.4). Data: `postDetail(id)` → `GET /pulse/{id}` (§6.2).

### 4.9 Accessibility
New components ship with labels/traits: `Sparkline` → `accessibilityValue` summarizing start→end + trend; `ComparisonBar` → "You 92, Jordan 80 — you win"; `ReactionBar` → per-button label + live count; `MovementBadge` → "up 2 / down 1 / new". Matches the existing `StandingRow.accessibilityLabel` discipline.

---

## 5. Data model additions

New tables live in a new migration `supabase/migrations/2026070X_pulse_and_arena.sql` (companions `..._notifications.sql` for devices, `..._platform.sql` for events + rate limits). All follow the house rules: **RLS on, default-deny, explicit GRANTs, derived/authored split, `set_updated_at` trigger.** The feed is the **social content store** (§7): posts hold *snapshots*, never foreign keys into `health_events`.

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

Indexes: `(author_id, created_at desc)`, `(league_id, created_at desc)`, and a keyset-friendly `(created_at desc, id desc) where deleted_at is null` for cursor pagination (§6.5).

**`public.reactions`** — kudos. `id`, `post_id` FK CASCADE, `user_id` FK CASCADE, `kind` text CHECK(`fire, clap, muscle, respect, rematch`), `created_at`. UNIQUE `(post_id, user_id, kind)`.

**`public.post_reports`** — moderation. `id`, `post_id` FK CASCADE, `reporter_id` FK CASCADE, `reason` text CHECK(`spam, abuse, privacy, other`), `created_at`. UNIQUE `(post_id, reporter_id)`.

**`users.orb_hue` / `user_public.orb_hue`** — identity color. Add a non-sensitive integer hue (`0-360`) generated at signup and surfaced through `user_public` plus every `UserPublicDTO`. This is the single input used by `aura-orb.js` and the SwiftUI orb port to render initials/value orbs consistently across Arena, Pulse, People, reactions, and share cards. It is identity metadata, not health data, and can be user-editable later.

**`public.device_tokens`** — APNs registration (B6). `id`, `user_id` FK CASCADE, `token` text UNIQUE, `platform` text CHECK(`apns`) default `'apns'`, `created_at`, `updated_at`. RLS: owner insert/update/delete; **service_role SELECT** (the push sender reads across users). `revoke all from anon`.

**`public.analytics_events`** — the instrumentation sink (§6.7). `id`, `user_id` FK CASCADE (nullable for pre-auth), `name` text, `props` jsonb default `{}` (**metadata only — a CHECK/handler strips anything resembling a health value**), `client_ts` timestamptz, `ingested_at` timestamptz. Insert-only for `authenticated`; **service_role SELECT** for export. (If a 3rd-party SDK is chosen instead, this table + `POST /events` are skipped; the app-side `Analytics` protocol is unchanged.)

**`public.rate_limits`** — abuse ceilings (§6.6). `id`, `user_id` FK CASCADE, `action` text (`post, react, invite, friend_request, user_search`), `window_start` timestamptz, `count` int. UNIQUE `(user_id, action, window_start)`. Written by the shared limiter; not client-writable.

**New SQL functions** (all `public`, mirroring existing definer patterns):
- `are_friends(a uuid, b uuid) returns boolean` — DEFINER symmetric *accepted*-friendship check (avoids RLS self-recursion on `friends`, as `is_league_member` does for leagues).
- `are_blocked(a uuid, b uuid) returns boolean` — DEFINER: either side has a `blocked` edge. Wired into `can_see_post` so a block hides posts/reactions both ways (§6.6).
- `can_see_post(p posts) returns boolean` — DEFINER: `NOT are_blocked(author,uid)` AND (`author=uid` OR (`visibility='friends'` AND `are_friends(author,uid)`) OR (`visibility='circle'` AND `is_league_member(league_id)`) OR `visibility='public'`).
- `create_auto_post(p_author uuid, p_kind text, p_snapshot jsonb, p_visibility text, p_league uuid)` — DEFINER: inserts an `origin='auto'` post. **Called from** `award_trophies()` (trophy posts) and `settle_due_challenges()` (duel-result posts), so derived content flows into the feed the same lazy/inline way scores already do — no new worker tier (§8).
- `suggested_rivals(p_user uuid default auth.uid()) returns setof (user user_public, reason text)` — DEFINER: friends-not-currently-dueling, shared-league members, same connected `source`, past opponents; capped, self-excluded, blocked-excluded.
- `check_rate_limit(p_action text, p_limit int, p_window interval) returns boolean` — DEFINER: increments/reads `rate_limits`, returns allow/deny (§6.6).

---

## 6. Backend changes & the full endpoint surface

### 6.1 iOS `APIClient` protocol additions
New view-model methods (both mock + live), following the existing "return a UI struct, not a DTO" convention (`Core/Networking/APIClient.swift`, mapping in `Mapping.swift`):

| Method | Returns | Backend |
|---|---|---|
| `arenaOverview()` | `ArenaOverview` (active duels + circle summaries + suggested rivals) | `GET /challenges?status=active`, extended `GET /leagues`, `GET /rivals/suggested` |
| `duelDetail(challengeID:)` | `DuelDetail` (lead, gap series, five dims) | extended `GET /challenges/{id}` |
| `circleDetail(leagueID:)` | `CircleStandings` (reused shape) | `GET /leagues/{id}/standings` |
| `people(segment:)` | `PeopleList` (friends / requests / suggestions) | `GET /friends`, `GET /rivals/suggested` |
| `searchUsers(_ q:)` | `[UserPublicVM]` | `GET /users/search` |
| `acceptFriend(id:)` / `declineFriend(id:)` | `Void` | `POST /friends/{id}/accept` · `/decline` |
| `challenge(userID:)` | `DuelState` | `POST /challenges` |
| `pulseFeed(cursor:)` | `PulseFeed` (items + `nextCursor`) | `GET /pulse` |
| `postDetail(id:)` | `PulsePost` (+ reactor list) | `GET /pulse/{id}` |
| `createPost(_:)` | `PulsePost` | `POST /pulse` |
| `react(postID:kind:)` / `unreact(...)` | `PulsePost` | `POST`/`DELETE /pulse/{id}/reactions` |
| `reportPost(postID:reason:)` | `Void` | `POST /pulse/{id}/report` |
| `registerDevice(token:)` / `unregisterDevice` | `Void` | `POST`/`DELETE /devices` |
| `profileTrend()` | `[Double]` (30-day aura) | `GET /me/trend` or `GET /scores` |

Cross-cutting: an **`Analytics` protocol** (`track(_ event: AnalyticsEvent)`) sits alongside `APIClient` with `LiveAnalytics` + `NoOpAnalytics` (§6.7), injected into `AppStore` like the other services. `circleStandings()` → `circleDetail(leagueID:)`; `duelState()` superseded by `arenaOverview()` + `duelDetail()`. Keep old methods until the new screens land, then delete (and drop their fixtures/tests).

### 6.2 Backend endpoints — reuse / extend / new

**Reuse unchanged** (already contract-locked): `POST /auth/apple`, `GET|PATCH|DELETE /me`, `GET /me/stats`, `GET /me/trophies`, `GET /connections` + connect/disconnect, `POST /ingest/events`, `GET /timeline`, sync cursors, `GET /scores/today`, `GET /scores`, `POST /invites` + preview + redeem, `GET /friends`, `POST /friends`, `POST /friends/{id}/block`, `GET /challenges` + `POST /challenges` + accept/decline/rematch, `POST /leagues`, `GET /leagues/{id}`, `POST /leagues/{id}/join`, `GET /leagues/{id}/standings`, `GET /seasons/{id}/recap`.

**Extend (change response shape → regenerate fixtures + bump DTOs):**
- `GET /leagues` — add per-league `me: {rank, delta, points, lead_or_gap}` and `member_avatars: [UserPublic]`. Compute in **one batched pass** across the caller's leagues (not N recomputes — §6.6 perf note); `delta` = this-week vs last-week rank.
- `GET /challenges/{id}` — add `series: [{local_date, a_cumulative, b_cumulative, gap}]` for the gap sparkline, from `matchup_scores`. Keep `totals` + `today[]`.
- (optional) `GET /me/trend?window=30d → {points:[{local_date, aura}]}` — thin aura-only series for the You trend, to avoid overfetching `GET /scores`.

**New (Arena / friends plumbing — the documented gaps):**
- `GET /users/search?q=` — handle / display-name prefix search → `[UserPublic]`. **Fills a real gap** (no user lookup exists today). Rate-limited (§6.6); `user_public` projection only.
- `GET /rivals/suggested` — `suggested_rivals()` → `[{user:UserPublic, reason}]`.
- `POST /friends/{id}/accept` · `POST /friends/{id}/decline` — recipient transitions a `pending` inbound edge to `accepted` / removes it. **Fills a gap** (today only invite-redeem reaches `accepted`). (Optionally `…/unfriend`, `…/unblock`.)

**New (Pulse — new `pulse` Edge Function directory):**
- `GET /pulse?cursor=&limit=` — **fan-out-on-read**, keyset-paginated (§6.5): `select … from posts where deleted_at is null and can_see_post(posts) order by created_at desc, id desc`, with reaction aggregates + the caller's own reactions joined (single grouped query, §6.6). Never touches `health_events`.
- `GET /pulse/{id}` — one post + its reactor list (avatars/handles + kinds) for Post detail.
- `POST /pulse` — create a post. For metric kinds the **server builds the snapshot from the caller's own derived tables** so numbers can't be forged; client sends only `kind`, optional `body`, `visibility`, `league_id`. Text passes a minimal moderation + rate-limit check (§6.6).
- `DELETE /pulse/{id}` — soft-delete own post.
- `POST /pulse/{id}/reactions {kind}` / `DELETE /pulse/{id}/reactions/{kind}` — react / un-react (idempotent via UNIQUE; rate-limited).
- `POST /pulse/{id}/report {reason}` — insert a `post_reports` row.

**New (Notifications / B6 — new `devices` function + push sender):**
- `POST /devices {token, platform}` / `DELETE /devices/{token}` — register/unregister APNs token.
- Server-side push on: reaction-to-your-post (kudos loop), duel lead-change / settle, trophy award, friend request + accept. Each push carries a **deep-link payload** (§6.4). Sent from the same definer paths that already run on read plus a reaction handler — no new queue for V1 (§8). APNs delivery sits behind an interface, **no-op until a real signing team** (like `PollingRealtimeClient`).

**New (Instrumentation — §6.7):**
- `POST /events` — batch insert `analytics_events` (or a 3rd-party SDK instead). Rate-limited; props are metadata-only.

### 6.3 RLS & GRANTs for the new tables
| Table | Policies | GRANTs |
|---|---|---|
| `posts` | `select`: `deleted_at is null AND can_see_post(posts)`; `insert` check: `author_id=auth.uid() AND origin='user'`; `update`(soft-delete) using+check `author_id=auth.uid()` | `authenticated`: SELECT, INSERT, UPDATE · `service_role`: SELECT, INSERT (auto-posts + moderation) |
| `reactions` | `select`: `exists(post where can_see_post)`; `insert` check: `user_id=auth.uid() AND can_see_post(post)`; `delete`: `user_id=auth.uid()` | `authenticated`: SELECT, INSERT, DELETE |
| `post_reports` | `insert` check: `reporter_id=auth.uid()`; no authenticated select | `authenticated`: INSERT · `service_role`: SELECT |
| `device_tokens` | `for all` (auth): `user_id=auth.uid()` | `authenticated`: SELECT, INSERT, UPDATE, DELETE · `service_role`: SELECT |
| `analytics_events` | `insert` check: `user_id=auth.uid() OR user_id is null`; no authenticated select | `authenticated`: INSERT · `service_role`: SELECT |
| `rate_limits` | RLS on, **no authenticated policies** (definer-only via `check_rate_limit`) | `service_role`: SELECT (functions bypass) |

`can_see_post` / `are_friends` / `are_blocked` are `SECURITY DEFINER` to avoid RLS recursion (same technique as `is_league_member`). **These feed-visibility predicates are the highest-risk code in the plan — concentrate test effort here (§7, §10).**

### 6.4 Deep links & notification routing  *(new)*
The app already translates external intent → a screen: `applyLaunchArguments` maps `-screen`/`initialRoute`. Generalize that into one handler used by pushes and links.
- **Payload schema** on every push: `{type, target_id}` — `reaction`→`post_id`, `duel_pass`/`duel_settled`→`challenge_id`, `trophy`→(opens Trophy case), `friend_request`→`user_id`.
- **`Deeplink` enum + `AppStore.handle(_:)`** maps each to `tab` + `initialRoute` (e.g. `reaction` → `.pulse` + `.pulsePost(id)`; `duel_pass` → `.arena` + `.duelDetail(id)`; `friend_request` → `.arena` + `.people(.requests)`), reusing the exact machinery `-screen` uses.
- **Universal Links / associated domains** for invite links (`healthleague.app/i/{code}`, which already exists as the invite artifact) → open the app straight to redeem. Requires the AASA file + entitlement (F8).
- **Notification copy** is designed alongside (e.g. "Kai reacted 🔥 to your 847 aura"). A push that opens to a generic screen breaks the loop, so the deep-link target is part of "done" for Stage 4.

### 6.5 Feed freshness, pagination & optimistic reactions  *(new)*
- **Pagination:** opaque keyset cursor (`created_at`,`id`); `PulseFeed` carries `nextCursor`; `PulseView` infinite-scrolls with a loading footer.
- **Refresh:** SwiftUI `.refreshable` pull-to-refresh; refetch feed head + your posts' reaction counts on `appBecameActive` and on Pulse-tab focus (matches the existing `PollingRealtimeClient` philosophy — no persistent socket). A "new posts" pill appears when the head advances. Real Supabase Realtime on `posts`/`reactions` is **deferred** (extend `RealtimeClient` with `pulseUpdates()` later).
- **Optimistic reactions:** tap → toggle local state + count immediately → fire `react/unreact` → reconcile; on failure roll back + light haptic. The reaction pile updates locally.

### 6.6 Anti-abuse & rate limiting  *(new — distinct from content moderation)*
Content moderation (report / block / soft-delete + a minimal text screen on `POST /pulse`) is in §5/§6.2. Beyond that:
- **Rate limits** via a shared `_shared/rateLimit.ts` + `check_rate_limit()` on write paths: `POST /pulse` (e.g. N/hour), reactions (burst), invites (N/day), friend requests, `GET /users/search`. Over-limit → `429`.
- **Block integration:** `are_blocked` folded into `can_see_post` so a block hides that user's posts *and* reactions both directions (block only covered friend edges before).
- **Report workflow:** reported posts surface to a `service_role` review path (SQL/Studio in V1); an author soft-delete or a mod action flips `deleted_at`.
- **Search/PII hygiene:** search returns only the `user_public` projection; no email/phone lookup.

### 6.7 Instrumentation & the viral funnel  *(new)*
You cannot tune virality without measuring it. Add a metadata-only analytics layer mirroring the app's protocol/mock discipline.
- **App side:** `Analytics` protocol + `LiveAnalytics` (→ `POST /events` or a 3rd-party SDK) + `NoOpAnalytics` (default in mock/screenshot builds). Injected into `AppStore`; fired at the loop's load-bearing points.
- **Event taxonomy (the deliverable spec):** the funnel — `invite_created → invite_link_shared → invite_redeemed → signup_completed → duel_created → duel_accepted → post_created → reaction_added → push_opened` — plus `feed_viewed`, `screen_view`, session/DAU. Each event's allowed `props` are enumerated and **contain no health values** (a server-side check strips/reject offenders).
- **Privacy constraint:** analytics is metadata only; it never carries scores, metrics, or `snapshot` bodies. This is a launch gate, not a nicety.
- **Cross-cutting:** instrument *as each stage is built* (§11), not as a bolt-on afterward.

---

## 7. Privacy: the sensitive / social decoupling

This is the load-bearing architectural commitment and it matches the existing "shareable vs sensitive split" (`backend-plan.md:220`).

- **Sensitive store** = `health_events` (+ `oauth_tokens`, raw `daily_scores` inputs). Strictly owner-only (`user_id = auth.uid()`), never exposed to any social read path. Unchanged.
- **Social content store** = `posts` (+ `reactions`). A post is a **snapshot taken at share time**, containing only already-shareable, redacted values (scores, deltas, badges, an opponent's public handle) — never raw metrics, never clinical media. The feed read path (`GET /pulse`) selects from `posts` and **never joins back to `health_events`**. Enforced structurally: `posts.snapshot` is jsonb with no FK into health data.
- **Server-side redaction**: snapshots for metric posts are assembled server-side from the caller's own derived tables, so the client neither forges numbers nor smuggles raw data into a post. The Compose sheet reflects this with an explicit "only scores are shared" footnote (§4.8).
- **Analytics is metadata-only** (§6.7) — the instrumentation layer is part of this boundary, not an exception to it.
- **RLS is the single authorization boundary.** Visibility (`friends` / `circle`, minus `blocked`) is expressed as RLS predicates via `can_see_post`. Endpoints add convenience, not authorization — a direct PostgREST read of `posts` would be gated identically.

---

## 8. Evaluation of the proposed system design

**Verdict: sound, and ~80% already the architecture you have — adopt it, with two corrections.** Point-by-point against what's actually built:

| Proposed | Assessment |
|---|---|
| **1. Health-sync pipeline → sensitive time-series store the social layer never touches** | ✅ **Already true.** `health_events` is owner-only RLS; derived tables (`aura_scores`, `standings`, `matchup_scores`, `trophies`) are definer-write-only projections. Keep it. |
| **2. Social content store receives snapshots when users share; sensitive/social decoupled** | ✅ **Correct and the right call.** This is exactly the `posts.snapshot` design (§5, §7). The strongest part of your proposal — endorse strongly. It generalizes the existing "shareable projections" pattern to user-authored content. |
| **3. RLS as the single authorization boundary; test effort concentrates there** | ✅ **Already the project spine**, correct to double down. Caveat: feed-visibility predicates (`can_see_post`, `are_friends`, `are_blocked`) are the hardest RLS you'll write and *must* use `SECURITY DEFINER` helpers to avoid recursion. "Single boundary" holds only if every new read path is RLS-gated (it is — even PostgREST would be). |
| **4. Mostly-stateless reads; fan-out-on-read to start; direct-to-DB PostgREST for the bulk; no backend service** | ⚠️ **Half-right — one reversal to flag.** "Stateless request/response reads" and "fan-out-on-read to start" are ✅ correct and cheap. But **direct-to-DB PostgREST contradicts a deliberate, documented decision** (`backend/README.md:68-70`: Edge Functions were chosen *over* PostgREST so the contract stays table-shape-independent). The whole iOS DTO layer + OpenAPI + fixture-lock tests depend on that stable boundary, and a fast-iterating feed makes stability *more* valuable, not less. **Recommendation: keep the thin Edge-Function contract boundary** — you still get statelessness and "no service to maintain" (near-pass-through reads of precomputed/snapshot tables). Adopt the spirit, not the letter. |
| **5. Async workers via triggers + Edge Functions for fan-out, notifications, derived content, moderation — minimal** | ⚠️ **Over-specified for V1; slightly self-contradictory.** Fan-out-**on-read** needs *no* fan-out worker — assemble the feed at read time. Derived content (trophy/duel auto-posts) rides the inline/lazy definer functions that already run on read (`settle_due_challenges`, `award_trophies`) → just call `create_auto_post` (§5). So V1 needs **zero** new worker tier. Reserve async for **notifications** (a reaction/settlement push sender) and **moderation**. If/when feed reads get slow, *then* add a fan-out-on-write feed table — not before. Op gotcha if you do add trigger→Edge-Function fan-out: new function dirs need a full stack restart and `_shared` edits need an edge-runtime restart. |
| **6. Push notifications as the freshness/engagement channel instead of persistent connections** | ✅ **Correct for friend-scale V1**, consistent with the existing `PollingRealtimeClient` abstraction. This is B6, and it's what makes the kudos loop viral — a reaction must reach the lock screen *and deep-link to the post* (§6.4). Build `POST /devices` + a push sender behind an interface; no-op until there's a signing team. |

**Three things the proposal under-weights:**
- **Moderation is not optional for a text feed.** The moment users type free text, you need report + block + soft-delete (§5/§6.2/§6.6) and a lightweight text screen on `POST /pulse`. A launch-blocker, not a worker footnote.
- **Anti-abuse ≠ moderation.** Rate limits on posting/reacting/inviting/searching (§6.6) are a separate axis the proposal folds into "workers." Needed at launch or the feed gets spammed.
- **Fan-out-on-read has a tail.** Right to *start* there, but log feed-query latency; the migration path is a denormalized `feed_entries(user_id, post_id, created_at)` populated by `create_auto_post` + fan-out. Design `posts` so that swap is additive (it is).

**Net:** decoupled stores + RLS + snapshot-on-share + push = the right backbone, most of it already yours. Drop the direct-PostgREST reversal, simplify the worker story to "inline derived content + one push sender + moderation + rate limits," and this design is good to build. §5–§7 encode exactly this.

---

## 9. Contracts, DTOs & fixtures

The app and server join at `backend/contracts/openapi.yaml` (truthful-not-aspirational: a path appears only once implemented). For each **extend/new** endpoint:
1. Add/modify the path + inline request/response `examples` in `openapi.yaml`.
2. `cd backend && npm run fixtures` → regenerates `contracts/fixtures/<operationId>.json` (mock client reads these; the iOS test target bundles them).
3. Add/adjust hand-written DTOs in `ios/HealthLeague/Core/Networking/DTOs/`: `UserPublicDTO` (+`orb_hue`), `LeagueDTO` (+`me`, `member_avatars`), `ChallengeDTO` (+`series`), new `PulsePostDTO`, `PulseReactionDTO`, `PulseFeedDTO` (+`next_cursor`), `PostDetailDTO` (reactor list), `SuggestedRivalDTO` (reuses `UserPublicDTO`), `FriendRequestDTO`, `DeviceTokenDTO`, `AnalyticsEventDTO`.
4. Add decode assertions to `HealthLeagueTests/DTOFixtureTests.swift` — the contract lock. New tests: `testGetPulseFeed`, `testGetPost`, `testCreatePost`, `testReact`, `testGetLeaguesEnriched`, `testDuelSeries`, `testSuggestedRivals`, `testSearchUsers`, `testFriendAccept`.
5. Update `Mapping.swift` for each new view-model translation.

Keep `MockAPIClient` seed data current for every new method — and add an **empty variant** honoring `-empty` (§2) — so `-screen …`/`-screen … -empty` screenshots render without a backend.

---

## 10. Testing strategy

**Backend `smoke-test.sh`** (extend the ~70 checks; add "Restructure", "Feed RLS", "Abuse" sections):
- Enriched `GET /leagues` returns caller `me.rank`/`delta`; `GET /challenges/{id}.series` is monotonic in day and matches `matchup_scores`.
- `GET /users/search` returns only `user_public` fields. `POST /friends/{id}/accept` transitions `pending→accepted`; `/decline` removes it; non-recipient gets 403/409.
- **Pulse RLS (highest priority):** a `friends`-post is visible to an accepted friend, **invisible to a stranger** (0 rows), `circle`-post visible only to `is_league_member`; **a `blocked` edge hides posts + reactions both directions**. Reaction dedupe. Report inserts; soft-delete hides. **Forgery: a client-inserted `posts` row with `origin='auto'` is rejected** (WITH CHECK), like the existing `aura_scores` forgery test.
- **Abuse:** exceeding a `POST /pulse` / reaction / invite limit returns `429`; `analytics_events` rejects props carrying health-like values.
- Auto-post: settling a duel and awarding a trophy each create an `origin='auto'` post visible to friends.
- `DELETE /me` cascades `posts`, `reactions`, `device_tokens`, `analytics_events` to 0.

**iOS unit/fixture tests:** the new `DTOFixtureTests` + `Mapping` tests for `arenaOverview`, `duelDetail` (series), `pulseFeed` (cursor), `people`.

**iOS UI tests** (`SpineFlowUITests`, live local stack): extend the walk — Today → **Arena** (Duels hero + "Challenge a friend") → **Circles** (seeded circle card + rank) → tap → Circle detail → open duel → Duel detail (lead + dimension bars) → **Pulse** (seeded feed renders ≥1 post; a reaction toggles) → **People** (Find/Requests render). Add an **empty-state test**: launch `-reset-state` fresh user → assert Pulse shows "Find people", Arena·Circles shows "Start a circle". `seed-dev.sh` gains a couple of `posts` (one auto duel-result, one user aura post) + a reaction + a pending friend request, so feeds/inboxes aren't empty.

---

## 11. Milestones (staged, dependency-ordered)

Each stage is independently shippable and maps to the existing F/B tracks. Frontend-only stages need no backend deploy. **Instrumentation (§6.7) is cross-cutting: scaffold the `Analytics` protocol in Stage 0 and fire each stage's funnel events as that stage is built.**

- **Stage 0 — Tab restructure + nav fix + orb parity (frontend only; extends F-track).** Rename `AppTab` to `today · arena · pulse · you`; `ArenaView` wraps the *existing* Duel + Circle bodies behind `AuraSegmented`; `PulseView` ships as a styled placeholder. **Rewire the Today jump-to-duel button (§4.6) and grep out all stale `.duel`/`.circle` tab refs.** New `Route` cases + `-screen`/`-tab` remap + `-empty` flag (aliases for old values). Port `aura-orb.js` semantics into SwiftUI `Orb` (hue, initials/value, fill shape, hero-only animation, reduced motion), add `EmptyState` + `Analytics`(NoOp) scaffolds, and replace new ad hoc avatar circles with the orb component. Ship the new 4-tab shell with zero backend change; update `shots/` + memory workflow.
- **Stage 1 — Arena live + People + detail redesigns (F + B).** Backend: extend `GET /leagues` (rank/delta/avatars, batched), `GET /challenges/{id}` (series), add `GET /users/search`, `GET /rivals/suggested`, `POST /friends/{id}/accept|decline`. Frontend: `Sparkline`, `ComparisonBar`, `AvatarStack`, `MovementBadge`, `ChallengeHero`, `SegmentedTriple`, `CountBadge`; `DuelDetailView`, `CircleDetailView`, Arena·Duels/Circles (+ **empty states §4.7**), **`PeopleView`** (§4.8). Instrument invite/challenge funnel events.
- **Stage 2 — Pulse feed + social screens + abuse controls (F + B; the big one).** `posts`/`reactions`/`post_reports`/`rate_limits` tables + RLS + `are_friends`/`are_blocked`/`can_see_post`/`create_auto_post`/`check_rate_limit`; `pulse` Edge Function (feed/post/create/react/report) with **keyset pagination (§6.5)**; auto-posts wired into `settle_due_challenges` + `award_trophies`; **moderation + rate limits (§6.6)**. Frontend: `PulseView` (+ **empty state**, pull-to-refresh, optimistic reactions), `PostComposer`, **`ComposeView`**, **`PostDetailView`**, `ReactionBar`. Instrument post/reaction events.
- **Stage 3 — You redesign + trend (F, small B).** Editorial header, 30-day `Sparkline` trend (`GET /me/trend`), grouped Highlights + Settings, People entry. Recap reachable from Pulse.
- **Stage 4 — Notifications + deep links + live analytics (B6, F8).** `device_tokens` + `POST/DELETE /devices`; push senders on reactions/duel/trophy/friend behind a no-op-until-signed interface; **deep-link routing + universal links (§6.4)**; iOS APNs registration; turn on the live `POST /events` sink + `push_opened` events. Closes the viral kudos loop end to end.
- **Later:** fan-out-on-write `feed_entries` (only if latency demands), public-visibility posts, real Supabase Realtime feed, per-day-per-dimension duel series, richer moderation, the "find your people" onboarding step (§4.7) if not shipped in Stage 1.

**Cross-cutting done-criteria:** `smoke-test.sh` green (incl. new RLS/forgery/abuse checks), `DTOFixtureTests` green (contract locked), UI tests green (incl. empty-state test), and `-screen`/`-screen … -empty` screenshots for all reference + new screens match the spec.

---

## 12. Risks & callouts

- **"Arena" name** carries prior baggage as a rejected design-direction; confirm the label before it ships into analytics/deep-links (cheap now, expensive later).
- **IA break:** removing the `duel`/`circle` tabs changes deep-link / `-screen` targets **and breaks Today's jump-to-duel button (§4.6)**. Alias old values (§2), grep `shots/`, UI tests, and `AppTab` references before merge.
- **Feed-visibility RLS is the top correctness risk.** A wrong `can_see_post` predicate leaks health-adjacent social content. Heaviest smoke-test coverage; `SECURITY DEFINER` helpers to avoid recursion; block + visibility both covered.
- **Moderation *and* anti-abuse are launch-blockers** for a text feed (§6.6) — not deferrable to "later".
- **Analytics must stay metadata-only (§6.7)** — a health value in an event prop is a privacy incident. Enforce server-side; it's a launch gate.
- **Deep-link targets are part of "done" for pushes (§6.4)** — a kudos push that opens to a generic screen kills the loop.
- **Empty states are the week-1 product (§4.7)**, not an edge case — a viral influx lands mostly on empty Arena/Pulse. Design and test them as first-class.
- **Snapshot redaction must be server-side** — never trust client-supplied numbers or let raw metrics/photos into `posts`.
- **APNs needs a real signing team;** keep the push sender behind an interface (like `PollingRealtimeClient`) so Stages 0–3 don't block on it.
- **"Free month" referral copy** implies a subscription/entitlement system that does not exist — decide to remove the copy or scope a referral subsystem separately (§1).
- **Don't reverse the Edge-Function contract boundary** (§8) — the whole contract/fixture/DTO-lock pipeline rests on it.
- **Performance:** the enriched `GET /leagues` must batch standings (not N recomputes) and `GET /pulse` must aggregate reactions in one grouped query — otherwise both are N+1 (§6.6).
- **New component: `SegmentedTriple`** — the existing `AuraSegmented` is 2-option; People needs a 3-option variant, so don't assume the current control drops in.
- **Orb drift risk:** `aura-orb.js` is the source of truth for orb identity. Keep SwiftUI `Orb`, web prototypes, screenshots, and share-card rendering visually aligned; otherwise the app loses its main brand primitive across surfaces.
