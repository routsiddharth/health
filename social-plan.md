# Social Health League Plan

## Summary

Add social health competition after the technical data layer is working. The core social loop is a 1v1 health matchup where two friends compete across sleep, activity, diet consistency, recovery, and screen-time behavior. Matchups roll into leagues, streaks, rankings, and shareable results.

The social product should feel competitive, private, and lightweight. Users should be able to challenge a friend in seconds without exposing raw sensitive health data.

## Core Game Loop

- 1v1 challenge:
  - User challenges a friend for a daily, weekly, or monthly matchup.
  - Both users choose what categories count before the challenge starts.
  - The app computes a normalized health score from connected data sources.
  - Each day has a live score, momentum indicator, and final result.

- Health league:
  - Groups of friends form a league.
  - Each user has scheduled 1v1 matchups against other league members.
  - League table tracks wins, losses, streaks, total points, and category strengths.
  - Seasons reset weekly or monthly with badges and recap cards.

- Privacy-first scoring:
  - Share scores, deltas, badges, and category wins by default.
  - Do not expose raw sleep times, calories, weight, heart data, food photos, or screen-time app names unless a user explicitly shares them.
  - Let users hide categories they do not want included.

## Scoring Model

- Use category scores instead of raw metric comparison:
  - Sleep: consistency, duration target, sleep debt reduction.
  - Activity: steps, workouts, active calories, training consistency.
  - Recovery: HRV, resting heart rate, WHOOP/Oura readiness where available.
  - Diet: meal logging consistency, protein target, whole-food score, hydration if tracked.
  - Screen Time: lower distraction time, lower late-night usage, fewer pickups, focus streaks.

- Make scoring personalized:
  - Compete against each user's own baseline, not absolute raw numbers.
  - This keeps challenges fair between different fitness levels, body types, schedules, and devices.
  - Award points for improvement, consistency, and hitting self-selected goals.

- Prevent gaming:
  - Cap daily points by category.
  - Mark manually entered data differently from verified synced data.
  - Detect suspicious edits or late entries.
  - Require both players to connect enough sources before ranked matchups count.

## Viral Features

- Instant challenge links:
  - Send a friend a link by Messages, WhatsApp, Instagram DM, or iMessage.
  - Recipient sees a preview: "Sidd challenged you to a 7-day health duel."
  - Joining creates the matchup immediately after onboarding.

- Shareable recap cards:
  - Daily and weekly cards showing score, comeback, category wins, and league rank.
  - Designed for iMessage, Instagram Stories, TikTok screenshots, and X.
  - Never include sensitive raw health data by default.

- Comeback moments:
  - Push notifications when a friend overtakes you.
  - "You are 8 points behind. A 20-minute walk or clean dinner can flip today."
  - Generate lightweight suggestions based on missing category opportunities.

- Rivalry streaks:
  - Track head-to-head record.
  - Show "3-match win streak," "revenge match," and "best of 7" prompts.
  - Encourage rematches at the end of every challenge.

- League drama:
  - Weekly bracket or round-robin schedule.
  - Promotion/relegation between friend leagues.
  - Playoff week for top users.
  - Underdog bonuses for beating a higher-ranked friend.

- Food battle moments:
  - Friends can send meal photos into a challenge.
  - Other player can react, but not see calories/macros unless shared.
  - "Cleanest meal of the day" and "protein clutch" awards.

- Screen-time dares:
  - Challenge a friend to beat late-night scrolling, pickups, or app category usage.
  - If Screen Time API access is limited, allow screenshot verification or honesty-mode check-ins.

- Team challenges:
  - Pairs or small squads compete against another squad.
  - Helps convert one invite into multiple new users.

- Public invite modes:
  - "Beat my week" links let creators or friends post a challenge publicly.
  - New users compete against a snapshot of the original user's prior week.
  - Good for TikTok/Instagram distribution without needing real-time friend approval.

## UX and Notifications

- Keep the home screen matchup-first:
  - Current opponent.
  - Score.
  - Time left.
  - Category breakdown.
  - One recommended action to catch up.

- Notifications should be specific and actionable:
  - "Maya passed you in recovery."
  - "You can win activity with 1,200 more steps."
  - "Dinner logged. You took the diet category."

- Social reactions:
  - Quick reactions only: fire, respect, excuses, rematch, good meal, locked in.
  - Avoid open comment feeds in V1.

## Safety and Fairness

- Do not create weight-loss competitions by default.
- Do not rank users by body weight, body fat, calories eaten, or medical metrics.
- Allow users to disable diet, recovery, or screen-time categories.
- Provide private mode for all sensitive details.
- Make blocking, reporting, and leaving leagues obvious.
- Avoid shame-heavy copy. Competition should be about momentum, not humiliation.

## Implementation Dependencies

- Requires the technical platform from `plan.md`:
  - Normalized health events.
  - Source reliability flags.
  - Consent controls.
  - Food logging.
  - Screen Time or fallback screen-time collection.

- Add social backend entities:
  - Friends.
  - Challenges.
  - Leagues.
  - Seasons.
  - Matchups.
  - Scores.
  - Recap cards.
  - Invites.

- Add privacy controls:
  - Per-challenge category visibility.
  - Raw-data sharing toggle.
  - Public share-card redaction.

## V1 Social Scope

- Ship only:
  - 1v1 challenge links.
  - Weekly matchup.
  - Five category scores.
  - Friend league leaderboard.
  - Shareable recap cards.
  - Basic push notifications.
  - Privacy-safe score sharing.

- Defer:
  - Open feeds.
  - Public profiles.
  - Creator challenges.
  - Team leagues.
  - Comments.
  - Betting, wagers, or money pools.
  - Complex moderation tooling beyond block/report.

## Test Plan

- Challenge lifecycle:
  - Create, invite, accept, decline, expire, cancel, complete, rematch.
  - Both users with full data, partial data, no data, and mismatched integrations.

- Scoring:
  - Baseline scoring is fair for users with different fitness levels.
  - Manual entries are capped and labeled.
  - Missing data does not produce absurd scores.
  - Late-arriving HealthKit/WHOOP data updates scores without duplicate points.

- Privacy:
  - Share cards do not leak raw health, diet, weight, or screen-time details.
  - Hidden categories stay hidden from opponents and leagues.
  - Blocked users cannot challenge, message, or view private matchup details.

- Viral flows:
  - Invite links survive app install and onboarding.
  - Shared recap cards render correctly in Messages and social apps.
  - Push notifications deep-link to the correct matchup state.
