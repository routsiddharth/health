-- Per-member daily aura totals for the circle "race chart" (iOS Arena ·
-- Circle detail): every member's week as an overlaid line, one color per
-- member. Same privacy tier as standings points and the duel gap sparkline
-- (aura totals only — never categories or raw metrics), and only readable
-- by members of that league.
create or replace function public.league_week_series(p_league_id uuid, p_season_id uuid)
returns table (user_id uuid, local_date date, score integer)
language sql
security definer
set search_path = ''
as $$
  select s.user_id, s.local_date, sum(s.score)::integer as score
  from public.aura_scores s
  join public.league_members m
    on m.user_id = s.user_id and m.league_id = p_league_id
  join public.seasons se
    on se.id = p_season_id and se.league_id = p_league_id
  where s.local_date between (se.starts_at at time zone 'UTC')::date
                         and (se.ends_at at time zone 'UTC')::date
    and exists (
      select 1 from public.league_members me
      where me.league_id = p_league_id and me.user_id = auth.uid()
    )
  group by s.user_id, s.local_date
  order by s.user_id, s.local_date;
$$;

revoke execute on function public.league_week_series(uuid, uuid) from public;
grant execute on function public.league_week_series(uuid, uuid) to authenticated;
