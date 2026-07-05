# Health League — New Screens Design Brief (Aura)

> Visual spec for the **seven net-new screens** introduced by `arena-pulse-plan.md` that are *not* in `Aura - Duel, Circle, Profile (reference).html`: the three empty states, **People**, **Compose**, **Post detail**, and the optional **Find your people** onboarding step. Hand any section to a design tool. Everything inherits the shared design language below, so each screen reads as one system with the reference gallery.

---

## Shared design language (apply to every screen)
- **Frame:** 300×650 iPhone, Dynamic Island, status bar left "9:41". Tab roots show the floating pill nav (4 tabs: Today `house` · Arena `target` · Pulse `sparkle` · You `person`; active = ink rounded rect). Pushed screens hide the nav and use a soft square back button + bold title (PushHeader). Sheets get a drag handle + rounded top.
- **Paper & ink:** bg `#F3EDE1`, cards `#FBF7EF`, ink `#2B2622`, muted `#9A9083`, hairline `rgba(43,38,34,.10)`.
- **Accents:** terracotta `#CE6D45` = you / primary / CTA · periwinkle `#8B93D6` = rival · sage `#7FA98A` = gain · gold `#E5B45C` = trophy · rose `#C58BA8` = screen.
- **Type:** Cormorant Garamond *italic* for display + big numerals; Hanken Grotesk for UI/labels. Kicker = 10–11px / 800 / .16em / uppercase / terracotta.
- **Signature:** periwinkle→peach→mauve soft-radial "breathing" orb.
- **Principle:** *data as object* — every number earns a shape (sparkline, ring, bar). Hairlines, generous whitespace, editorial serif scale, nothing clipped.

---

## 1. Pulse — empty state (tab root, Pulse active)
The most important growth screen — a quiet feed must sell "invite people."
- **Header:** kicker `TODAY · YOUR PEOPLE`, serif italic title **"Pulse."**
- **Composer stays** (even when empty): card row — avatar `M` + muted "Share a win, Maya…" + terracotta camera chip.
- **Empty hero** (centered in remaining space):
  - Visual: a cluster of 2–3 overlapping *faded* avatar circles (periwinkle/sage/gold) or a single dim orb.
  - Serif italic headline: **"Your circle's quiet."**
  - Sub (Hanken, muted): "Add a rival or two — their wins, streaks, and duels land here."
  - Primary CTA (terracotta pill, full width): **"Find people →"**
  - Ghost link under it: "Share your invite link"
- **Variant** (has friends, no posts today): drop the hero, keep composer, add one muted line "No moves yet today — be the first."

## 2. Arena · Duels — empty state (Arena tab, Duels segment)
- **Header:** kicker `RECOVERY SEASON · WEEK 14`, serif **"Arena."** Segmented **`Duels | Circles`** (Duels on).
- **`ChallengeHero` promoted to top:** ink-filled card, white bold **"Challenge a friend"**, sub "A 1v1 beats any leaderboard invite", terracotta **`+`** square right.
- **`SUGGESTED RIVALS`** sublabel → rivals list: avatar + name + *reason* subtitle + terracotta **`Duel`** pill. Reasons: "Also on Apple Health", "2 mutual circles", "Beat you last season".
- **Brand-new fallback** (no suggestions): replace list with a muted line + secondary CTAs "Invite from contacts" / "Share invite link".
- **Foot hint** (muted, tiny): "Duels are pride-only — best of 7 days across 5 dimensions."

## 3. Arena · Circles — empty state (Arena tab, Circles segment)
- **Header:** same, segmented on **Circles**.
- **Empty hero:** serif **"No circles yet."** + sub "Circles are your weekly leaderboard — friends, family, or your gym."
- **Two option cards, stacked:**
  - A (terracotta-tinted): **"Start a circle"** — "Invite up to 20 · resets weekly" — chevron.
  - B (card bg): **"Join with a code"** — inline field "Enter circle code" + **Join** button.
- **Optional `SUGGESTED`:** 1–2 among-friends circles ("Recovery Club · 3 friends in") + **Join** pill. (Later feature.)

## 4. People (pushed screen) — the big new one
- **PushHeader:** "People", trailing search/add icon.
- **3-way segmented** (new `SegmentedTriple`): **`Friends | Requests | Find`**.
- **Friends:** search field "Search your people" → rows: avatar + name + subtitle ("Recovery Club · 12-day streak" or muted "· dueling now") + trailing **`Duel`** pill (or muted "dueling"). Hairline dividers.
- **Requests:** `INCOMING` sublabel → rows: avatar + name + "wants to be rivals" + **Accept** (terracotta solid) & **Decline** (ghost). `OUTGOING` sublabel → rows with muted "Pending". Empty: "No requests right now." *This segment drives the tab count badge.*
- **Find:** prominent "Search by name or handle" → results with **Add** (terracotta → flips to "Requested"). When query empty: `SUGGESTED RIVALS` list + an "Invite from contacts" row + a copyable link box ("aura.app/m/maya-4f2" + **Copy**).
- Reached from: Arena "Challenge a friend", Pulse empty, You, and friend-request pushes (opens on **Requests**).

## 5. Compose — "Share a win" (bottom sheet)
- **Sheet header:** small serif "Share a win" + **Post** button top-right (terracotta, disabled until a moment is picked).
- **Author row:** ProfileFace `M` + "Maya · to **Friends ▾**" (audience selector: Friends / a specific Circle).
- **Pick a moment** (core idea — pick a snapshot, server fills the number so it can't be forged): a row/grid of selectable cards, each icon + label + live value; selected card gets a terracotta ring:
  - "Today's aura · **847**" (terra numeral) · "Recovery · **94**" (periwinkle) · "Sleep · **92**" · "7-day streak 🏆" · "Duel vs Jordan · **+35**".
- **Caption** (optional): multiline "Say something… (optional)".
- **Photo** (optional): small "+" attach tile (shareable images only, e.g. a meal).
- **Live preview** at the bottom: the exact post card friends will see (header + metric + sparkline).
- **Footnote** (muted, tiny): "Only scores are shared — never your raw health data." ← reinforces the privacy model.

## 6. Post detail (pushed) — deep-link + reaction list
- **PushHeader:** author name.
- **Full post card** (larger than in-feed): author header + body + the metric with a full-size **Sparkline** / `duelmini` / `trophychip`.
- **ReactionBar** (🔥 👏 😤) with counts.
- **"Reacted by":** AvatarStack + a list (avatar + name + which emoji) — the reaction-list surface.
- **Contextual CTA:** duel post → "View duel →" (`duelDetail`); trophy post → "View trophy case →".
- The deep-link target for reaction pushes.

## 7. Find your people — onboarding step (optional)
- Full-screen like Welcome/Connect, progress `STEP 3 OF 3`.
- Serif **"Bring your rivals."** + "Health League is better with someone to beat."
- Three stacked actions: **Invite from contacts** · **Share your link** (with copyable link box) · **Search by name**.
- Ghost "I'll do this later" at the bottom → Today.

---

## New components these introduce
- **`SegmentedTriple`** — 3-option segmented (People). The existing `AuraSegmented` is 2-option only.
- **`CountBadge`** — terracotta count pill for pending friend requests.
- **`EmptyState`** — orb/faded-avatar cluster + serif headline + muted sub + primary CTA + optional ghost link.
- **`AudiencePicker`** / **`MomentPicker`** — Compose-only (audience chip + selectable moment cards).

Everything else reuses `AuraScreen`, `PushHeader`, `InitialAvatar`, `CTABanner`, `Sparkline`, `AvatarStack`, `ReactionBar`.
