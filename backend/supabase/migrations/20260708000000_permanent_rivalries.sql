-- Duels become permanent 1v1 rivalries. A new 'rivalry' type is created with a
-- far-future ends_at, so it never settles (settle_due_challenges only touches
-- rows whose ends_at < now) and recompute_scores mirrors every scored day into
-- it. matchup_scores therefore accumulate indefinitely, letting the duel screen
-- range over full history (W / M / 3M / 6M) instead of a fixed 7-day box.

alter table public.challenges drop constraint challenges_type_check;
alter table public.challenges add constraint challenges_type_check
  check (type in ('daily', 'weekly', 'monthly', 'rivalry'));
