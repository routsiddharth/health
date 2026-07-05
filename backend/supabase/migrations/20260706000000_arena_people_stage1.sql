-- arena-pulse-plan.md Stage 1 — Arena/People backend plumbing:
-- rank delta on standings, suggested rivals, a shared rate limiter (also
-- reused by Stage 2's Pulse write paths), and friend-request accept/decline.

-- §6.6: are_blocked is pulled forward from Stage 2 because suggested_rivals
-- needs to exclude blocked users too (SECURITY DEFINER — same recursion-
-- avoidance technique as is_league_member).
create or replace function public.are_blocked(a uuid, b uuid)
returns boolean
language sql
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.friends
    where status = 'blocked'
      and ((user_id = a and friend_id = b) or (user_id = b and friend_id = a))
  );
$$;
revoke execute on function public.are_blocked(uuid, uuid) from public;
grant execute on function public.are_blocked(uuid, uuid) to authenticated;

-- §6.6: shared rate limiter — definer-only, no authenticated policies (RLS
-- default-denies direct reads/writes; check_rate_limit is the only door in).
create table public.rate_limits (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  action text not null,
  window_start timestamptz not null,
  count integer not null default 0,
  unique (user_id, action, window_start)
);
alter table public.rate_limits enable row level security;
grant select on public.rate_limits to service_role;

create or replace function public.check_rate_limit(p_action text, p_limit int, p_window interval)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_window_start timestamptz;
  v_count integer;
begin
  if v_user is null then
    raise exception 'check_rate_limit requires an authenticated caller';
  end if;

  -- Fixed-window bucketing: aligns window_start to epoch multiples of
  -- p_window, so concurrent callers in the same window race safely into the
  -- same row via the unique constraint + upsert below.
  v_window_start := to_timestamp(
    floor(extract(epoch from now()) / extract(epoch from p_window)) * extract(epoch from p_window)
  );

  insert into public.rate_limits (user_id, action, window_start, count)
  values (v_user, p_action, v_window_start, 1)
  on conflict (user_id, action, window_start) do update set count = rate_limits.count + 1
  returning count into v_count;

  return v_count <= p_limit;
end;
$$;
revoke execute on function public.check_rate_limit(text, int, interval) from public;
grant execute on function public.check_rate_limit(text, int, interval) to authenticated;

-- §6.2: rank delta for the enriched GET /leagues. There's no weekly-rollover
-- cron in this codebase yet (each league has one rolling active season), so
-- "last week's rank" is approximated as "rank as of the previous recompute"
-- — captured via the upsert's pre-update row, which is exactly as fresh as
-- the standings table already promises elsewhere (§7: never scan raw data
-- on read).
alter table public.standings
  add column previous_rank integer;

create or replace function public.recompute_standings(p_league_id uuid, p_season_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_start date;
  v_end date;
begin
  select (starts_at at time zone 'UTC')::date, (ends_at at time zone 'UTC')::date
    into v_start, v_end
    from public.seasons where id = p_season_id and league_id = p_league_id;
  if v_start is null then
    raise exception 'no such season';
  end if;

  insert into public.standings (league_id, season_id, user_id, wins, losses, streak, points, rank)
  select
    p_league_id,
    p_season_id,
    m.user_id,
    coalesce(w.wins, 0),
    coalesce(l.losses, 0),
    coalesce(s.streak, 0),
    coalesce(p.points, 0),
    rank() over (order by coalesce(p.points, 0) desc, coalesce(w.wins, 0) desc)
  from public.league_members m
  left join lateral (
    select sum(score)::integer as points from public.aura_scores
    where user_id = m.user_id and local_date between v_start and v_end
  ) p on true
  left join lateral (
    select count(*)::integer as wins from public.challenges c
    where c.winner_id = m.user_id and c.status = 'completed'
      and (c.a_user_id = m.user_id or c.b_user_id = m.user_id)
      and c.ends_at >= (v_start::timestamptz)
  ) w on true
  left join lateral (
    select count(*)::integer as losses from public.challenges c
    where c.status = 'completed' and c.winner_id is not null and c.winner_id <> m.user_id
      and (c.a_user_id = m.user_id or c.b_user_id = m.user_id)
      and c.ends_at >= (v_start::timestamptz)
  ) l on true
  left join lateral (
    with days as (
      select local_date, row_number() over (order by local_date desc) as rn
      from public.aura_scores
      where user_id = m.user_id and local_date <= current_date
    )
    select count(*)::integer as streak
    from days
    where exists (select 1 from days d0 where d0.rn = 1 and d0.local_date >= current_date - 1)
      and local_date = (select local_date from days where rn = 1) - (rn - 1)::integer
  ) s on true
  where m.league_id = p_league_id
  on conflict (league_id, season_id, user_id) do update set
    previous_rank = standings.rank,
    wins = excluded.wins,
    losses = excluded.losses,
    streak = excluded.streak,
    points = excluded.points,
    rank = excluded.rank,
    updated_at = now();
end;
$$;

revoke execute on function public.recompute_standings(uuid, uuid) from public;
grant execute on function public.recompute_standings(uuid, uuid) to authenticated;

-- §5: suggested_rivals — friends-not-currently-dueling, shared-league
-- members, same connected score-eligible source, past opponents. Self- and
-- blocked-excluded; capped for a rail, not a full directory.
create or replace function public.suggested_rivals(p_user uuid default auth.uid())
returns table (
  id uuid, display_name text, handle text, avatar_url text, orb_hue integer, reason text
)
language sql
security definer
set search_path = ''
as $$
  with mine_leagues as (
    select league_id from public.league_members where user_id = p_user
  ),
  mutual_leagues as (
    select lm.user_id, count(*)::int as n
    from public.league_members lm
    where lm.league_id in (select league_id from mine_leagues)
      and lm.user_id <> p_user
    group by lm.user_id
  ),
  past_opponents as (
    select
      case when a_user_id = p_user then b_user_id else a_user_id end as user_id,
      bool_or(winner_id = p_user) as i_won
    from public.challenges
    where (a_user_id = p_user or b_user_id = p_user) and status = 'completed'
    group by 1
  ),
  same_source as (
    select sc2.user_id
    from public.source_connections sc1
    join public.source_connections sc2
      on sc2.source = sc1.source and sc2.status = 'connected' and sc2.user_id <> p_user
    where sc1.user_id = p_user and sc1.status = 'connected' and sc1.source = 'apple_health'
  ),
  current_opponents as (
    select case when a_user_id = p_user then b_user_id else a_user_id end as user_id
    from public.challenges
    where (a_user_id = p_user or b_user_id = p_user) and status in ('pending', 'active')
  ),
  friend_ids as (
    select case when user_id = p_user then friend_id else user_id end as user_id
    from public.friends
    where (user_id = p_user or friend_id = p_user) and status = 'accepted'
  ),
  candidates as (
    select user_id from friend_ids
    union select user_id from mutual_leagues
    union select user_id from past_opponents
    union select user_id from same_source
  ),
  reasoned as (
    select
      c.user_id,
      case
        when po.user_id is not null and po.i_won is false then 'Beat you last season'
        when ml.n >= 2 then ml.n || ' mutual circles'
        when ml.n = 1 then '1 mutual circle'
        when ss.user_id is not null then 'Also on Apple Health'
        when po.user_id is not null then 'Past opponent'
        else 'Suggested'
      end as reason
    from candidates c
    left join mutual_leagues ml on ml.user_id = c.user_id
    left join past_opponents po on po.user_id = c.user_id
    left join same_source ss on ss.user_id = c.user_id
  )
  select u.id, u.display_name, u.handle, u.avatar_url, u.orb_hue, r.reason
  from reasoned r
  join public.user_public u on u.id = r.user_id
  where r.user_id <> p_user
    and r.user_id not in (select user_id from current_opponents)
    and not public.are_blocked(p_user, r.user_id)
  limit 12;
$$;
revoke execute on function public.suggested_rivals(uuid) from public;
grant execute on function public.suggested_rivals(uuid) to authenticated;

-- §6.2: POST /friends/:id/accept|decline need a delete path for decline
-- (removing a pending inbound edge) — only update+insert existed before.
create policy "friends delete either side" on public.friends
  for delete to authenticated
  using (user_id = auth.uid() or friend_id = auth.uid());
grant delete on public.friends to authenticated;
