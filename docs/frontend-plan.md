# Health League — Frontend (iOS) Build Plan

> Scope: the native iOS app only. The server is planned separately in `backend-plan.md`.
> We are intentionally **not** wiring the two together yet — this plan builds the app
> against a **local mock API / seed data**, so the UI, HealthKit, and Screen Time work
> can proceed and be tested in isolation. Real networking is swapped in later.

---

## 1. Why Native iOS

Two core features are iOS-only, native-only:

- **HealthKit** — passive sync of steps, sleep, HRV, workouts, heart, body metrics.
- **Screen Time** — `FamilyControls` / `DeviceActivity` / `ManagedSettings`; usage data can *only* be read inside a sandboxed `DeviceActivityReport` extension.

Neither is viable through React Native/Flutter without writing this exact Swift anyway, and V1 is iOS-only — so **SwiftUI native** is the choice.

---

## 2. Tech Stack

| Concern | Choice | Notes |
|---|---|---|
| UI | **SwiftUI** (iOS 17+) | Matches the Aura prototype 1:1 |
| Concurrency | **Swift Concurrency** (async/await, actors) | Sync, networking, background work |
| Local store | **SwiftData** (or GRDB if we want raw SQL) | Offline-first cache of timeline + scores |
| Architecture | **MVVM** with an app-wide store; feature modules | Simple, testable; TCA optional later |
| Health | **HealthKit** + background delivery | Phased permissions |
| Screen Time | **FamilyControls / DeviceActivity / ManagedSettings** + report extension | Feasibility-gated; fallback path required |
| Auth | **Sign in with Apple** | Required by Apple |
| Push | **APNs** via `UNUserNotificationCenter` | Deep-links into matchups |
| Deep links | **Universal Links first; Branch only if needed** | Deferred invites use opaque codes only |
| Realtime | Supabase Realtime client (websocket) | Live duel scores (behind an interface) |
| Networking | Custom `APIClient` over `URLSession` | Mock and live clients conform to shared OpenAPI/JSON Schema |
| Meal AI | **Stubbed `MealAnalyzer`** | Not implemented (see §9) |

---

## 3. App Architecture & Module Layout

```
HealthLeagueApp
├── App/                 app entry, routing, deep-link handling, environment
├── DesignSystem/        Aura tokens, components, Orb, typography (see §4)
├── Core/
│   ├── Networking/      APIClient protocol + Live + Mock impls
│   ├── Persistence/     SwiftData models, sync/reconcile
│   ├── Health/          HealthKit manager, adapters, permission flows
│   ├── ScreenTime/      FamilyControls auth + DeviceActivity report extension
│   ├── Auth/            Sign in with Apple
│   ├── Push/            APNs registration + notification routing
│   ├── DeepLink/        invite/universal-link resolution
│   └── Meal/            MealAnalyzer protocol + Stub impl (§9)
├── Features/
│   ├── Onboarding/      Welcome, Connect, Invite
│   ├── Today/           home (aura orb, timeline, one action)
│   ├── Duel/            1v1 matchup detail
│   ├── Circle/          league / leaderboard / chat-lite
│   ├── You/             profile, trophies, settings, consent
│   ├── Meal/            camera/photo logging (stubbed analysis)
│   └── Recap/           weekly recap + shareable card
└── Shared/              ViewModels base, formatters, utilities
```

**Principle: program to interfaces.** `APIClient`, `MealAnalyzer`, `HealthProvider`, and `Realtime` are all protocols with a **Live** and a **Mock/Stub** implementation. V1 runs entirely on mocks/seed data generated from the shared OpenAPI/JSON Schema contract; swapping to Live later should touch only DI wiring because request/response models are already locked.

---

## 4. Design System — Aura

From the chosen direction and the built prototype (`Aura/Aura Prototype.html`):

- **Colors:** bg `#F1EADD`, card `#FBF7EF`, ink `#2B2622`, accent terracotta `#CE6D45`, sage `#7FA98A`.
- **Type:** Hanken Grotesk (UI) + Cormorant Garamond italic (serif accents/headlines).
- **Signature element:** the **Orb** — a periwinkle→peach→mauve radial-gradient sphere representing the daily aura score. Reusable animated SwiftUI component.
- **Chrome:** custom `StatusBar`, `PushHeader` (in-app push preview), `TabBar` (Today · Duel · Circle · You).
- Port tokens into a `DesignSystem` module (Color/Font/Spacing/Radius) and build the shared components once.

---

## 5. Screen Inventory

Mapped from the prototype. **Tab bar:** Today · Duel · Circle · You.

**Onboarding (pre-auth / first run)**
- **Welcome** — intro, Sign in with Apple.
- **Connect** — connect data sources (Apple Health first, phased permissions; WHOOP later; Screen Time as experimental).
- **Invite** — accept an incoming duel invite / create one.

**Main tabs**
- **Today** (home) — the aura Orb, today's category breakdown, timeline of sleep/activity/recovery/meals/screen, and **one recommended action**. Matchup-first if a duel is active.
- **Duel** — current opponent, live score, momentum, time left, category breakdown, catch-up action, rematch prompt.
- **Circle** — league table (wins/losses/streaks/rank), members, lightweight reactions (fire/respect/rematch), league drama (promotion/relegation, playoffs).
- **You** — profile, trophies, streaks, settings, **consent & privacy controls**, per-source connect/disconnect.

**Flows reached from tabs**
- **Meal** — camera/photo picker + manual entry (analysis **stubbed**, §9).
- **Recap** — weekly recap + **shareable card** (redacted; no raw health data), export to Messages/Instagram/TikTok.
- **Sleep / metric detail** — drill-down for a single category, traceable to its source.

---

## 6. HealthKit Integration

- **Phased permissions** — request a minimal first bundle at Connect; expand later when a feature needs it (don't ask for everything at once).
- **Read set:** steps, workouts, sleep, heart rate, HRV, resting HR, active energy, body metrics, nutrition where available.
- **Low-friction sync:** observer queries + anchored queries + **background delivery**; persist the **anchor as the sync cursor**.
- **Normalize on device** into the same event shape the backend expects, then hand to the (mock) ingestion client.
- **Handle:** denial, partial permission, phased expansion, re-sync after reinstall.
- **Optional write-back:** nutrition to Apple Health (consent-gated).

---

## 7. Screen Time Integration (risky dependency)

- Request the **Family Controls entitlement** early (gating dependency) and treat approval/behavior as a go/no-go milestone.
- Authorize via `FamilyControls`; render usage via a **`DeviceActivityReport` SwiftUI extension** (separate sandboxed target with heavy constraints — treat as its own mini-app).
- First spike: prove which aggregate signals can be computed and exported compliantly. Do not assume raw app usage, pickups, or late-night usage can leave the report extension.
- If validated, produce only consented aggregate `screen_usage` signals; never expose app names or raw usage logs to the host app, backend, opponents, share cards, or notifications.
- **Fallback path** if entitlement/data is too limited: honesty-mode weekly check-ins. Screenshot/OCR is allowed only after privacy review and must not upload app names by default.
- Surface as **experimental** in onboarding until validated on-device, and keep Screen Time optional/unranked until the backend marks it eligible.

---

## 8. Data, Sync & Offline

- **Offline-first:** SwiftData holds the timeline, scores, and matchup state; UI reads local, reconciles with server later.
- **Consistency:** local view is **eventually consistent** — show cached data instantly, refresh in background, reconcile.
- **Sync engine:** collects HealthKit/validated Screen Time/manual events → normalizes with `local_date` and `timezone_at_event` → queues for ingestion (idempotent on the server side) → advances cursor.
- In V1 the "server" is the **Mock APIClient** backed by contract-generated seed JSON, so the whole sync/reconcile loop is exercisable without a backend while preserving backend response shapes.

---

## 9. Meal Logging — STUBBED (not implemented yet)

> **NOT IMPLEMENTED IN V1.** Photo → nutrition estimation is deferred.

- The **Meal** screen and camera/photo/manual capture UI are built normally.
- Analysis goes through a `MealAnalyzer` protocol; V1 ships a **`StubMealAnalyzer`** that returns an empty/placeholder estimate and marks the entry `stubbed`.
- The correction/save UI can be built against the placeholder shape.
- Leave a clear `// TODO: real meal analysis (Claude vision)` marker at the stub; swapping in the real analyzer later touches exactly one file.

---

## 10. Auth, Push, Deep Links, Realtime, Share Cards

- **Auth:** Sign in with Apple → session token held in Keychain; injected into `APIClient`.
- **Push:** register APNs token, route notifications through `UNUserNotificationCenter`, **deep-link to the exact matchup** in the payload.
- **Deep links / invites:** Universal Links are the first-party default. If Branch is needed for deferred deep linking, it receives only an opaque invite code, never health data, scores, source details, opponent metadata, or social graph context. Persist the pending intent and resolve details from the backend after onboarding.
- **Realtime:** live duel scores via a `Realtime` protocol (Supabase client behind it); mock emits scripted score changes in V1.
- **Share cards:** render weekly recap to an image for Messages/Instagram/TikTok. **Redaction is enforced** — never render raw sleep/calories/weight/heart/screen-app names; only scores, deltas, badges, rank.

---

## 11. Navigation & State

- Root router driven by auth + deep-link state (Welcome → Connect → main tabs).
- App-wide store (observable) for session, connections, today's scores, active matchup; feature ViewModels subscribe.
- Matchup-first home: if an active duel exists, Today leads with it.

---

## 12. Accessibility & Polish

- Dynamic Type, VoiceOver labels (esp. the Orb → announce the aura score), sufficient contrast on warm-paper palette, reduced-motion variant for Orb animation, haptics for score/catch-up moments.
- Avoid shame-heavy copy — momentum, not humiliation (per `social-plan.md`).

---

## 13. Testing

- **Unit:** ViewModels, scoring display, normalization, local-date/timezone bucketing, deep-link resolution, redaction logic.
- **Contract:** Mock `APIClient` fixtures validate against the shared OpenAPI/JSON Schema used by backend handlers.
- **HealthKit (on-device):** permission request/denial/partial/phased expansion/re-sync; background delivery + anchored queries.
- **Screen Time (on-device):** entitlement availability, authorization, report rendering, compliant aggregate export feasibility, optional/unranked fallback UX.
- **Meal:** capture → placeholder estimate → correct → save → delete (analysis stubbed).
- **UI tests:** onboarding, invite redeem, matchup flow, recap share.
- **Viral/privacy:** invite survives install + onboarding using opaque codes only; push deep-links to correct matchup state; share cards render correctly in Messages/social without raw health or app-name leakage.
- All runnable against the **Mock APIClient** — no backend required in V1.

---

## 14. Milestones

- **F0 — Foundations:** Xcode project, module skeleton, DesignSystem (Aura tokens + Orb + TabBar chrome), Mock `APIClient` + contract-generated seed data.
- **F1 — Onboarding:** Welcome + Sign in with Apple, Connect (phased Apple Health permissions), Invite accept.
- **F2 — HealthKit sync:** managers, anchored queries + background delivery, normalization, offline SwiftData cache, sync/reconcile loop.
- **F3 — Today:** Orb + aura score, timeline, category breakdown, recommended action, source-traceable detail screens.
- **F4 — Duel:** matchup detail, live score (mock realtime), momentum, catch-up action, rematch.
- **F5 — Circle:** league table, standings, reactions, league drama states.
- **F6 — You:** profile, trophies, settings, consent & privacy controls, per-source connect/disconnect.
- **F7 — Meal (stub) + Recap:** capture UI with stubbed analyzer; weekly recap + redacted shareable card + export.
- **F8 — Push + deep links:** APNs registration + notification routing; Universal Links first; Branch only with opaque-code privacy boundary.
- **F9 — Screen Time feasibility:** Family Controls entitlement, DeviceActivity report extension, compliant aggregate export spike, fallback check-ins (experimental/unranked).

Later: swap Mock → Live `APIClient` + real Realtime (integration phase), real meal analysis, additional providers.
