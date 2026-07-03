-- §4.5 Leagues (B5) — leagues, seasons, precomputed standings, trophies.
--
-- Same trust model as B3/B4: standings and trophies are derived data, written
-- only by definer functions; clients read. Members see league data through
-- membership-scoped RLS and user_public — never each other's raw health rows.

create table public.leagues (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  owner_id uuid not null references public.users (id) on delete cascade,
  type text not null default 'round_robin' check (type in ('round_robin', 'bracket')),
  settings jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger set_updated_at
  before update on public.leagues
  for each row execute function public.set_updated_at();

create table public.league_members (
  id uuid primary key default gen_random_uuid(),
  league_id uuid not null references public.leagues (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'member')),
  joined_at timestamptz not null default now(),
  unique (league_id, user_id)
);

create table public.seasons (
  id uuid primary key default gen_random_uuid(),
  league_id uuid not null references public.leagues (id) on delete cascade,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status text not null default 'active' check (status in ('active', 'completed')),
  created_at timestamptz not null default now()
);

create index seasons_league_idx on public.seasons (league_id, status);

-- Precomputed league table (§7 read path: leaderboards never scan raw data).
create table public.standings (
  id uuid primary key default gen_random_uuid(),
  league_id uuid not null references public.leagues (id) on delete cascade,
  season_id uuid not null references public.seasons (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  wins integer not null default 0,
  losses integer not null default 0,
  streak integer not null default 0,
  points integer not null default 0,
  rank integer not null default 0,
  updated_at timestamptz not null default now(),
  unique (league_id, season_id, user_id)
);

create table public.trophies (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  kind text not null,
  awarded_at timestamptz not null default now(),
  metadata jsonb not null default '{}'::jsonb,
  unique (user_id, kind)
);

-- Challenges can now belong to a league season.
alter table public.challenges
  add constraint challenges_league_fk
    foreign key (league_id) references public.leagues (id) on delete set null,
  add constraint challenges_season_fk
    foreign key (season_id) references public.seasons (id) on delete set null;

alter table public.leagues enable row level security;
alter table public.league_members enable row level security;
alter table public.seasons enable row level security;
alter table public.standings enable row level security;
alter table public.trophies enable row level security;

-- Membership-scoped visibility. league_members needs a definer helper to
-- avoid the classic self-referencing-policy recursion.
create or replace function public.is_league_member(p_league_id uuid)
returns boolean
language sql
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.league_members
    where league_id = p_league_id and user_id = auth.uid()
  );
$$;
revoke execute on function public.is_league_member(uuid) from public;
grant execute on function public.is_league_member(uuid) to authenticated;

-- Owner-visibility is explicit (not just via membership): INSERT…RETURNING
-- checks the SELECT policy on the new row, and at creation time the owner's
-- membership row doesn't exist yet. Ditto seeing your own membership row.
create policy "leagues members read" on public.leagues
  for select to authenticated
  using (owner_id = auth.uid() or public.is_league_member(id));
create policy "leagues owner insert" on public.leagues
  for insert to authenticated
  with check (owner_id = auth.uid());

create policy "league_members members read" on public.league_members
  for select to authenticated
  using (user_id = auth.uid() or public.is_league_member(league_id));
create policy "league_members join self" on public.league_members
  for insert to authenticated
  with check (user_id = auth.uid());

create policy "seasons members read" on public.seasons
  for select to authenticated
  using (public.is_league_member(league_id));
create policy "seasons owner insert" on public.seasons
  for insert to authenticated
  with check (exists (
    select 1 from public.leagues l where l.id = league_id and l.owner_id = auth.uid()
  ));

create policy "standings members read" on public.standings
  for select to authenticated
  using (public.is_league_member(league_id));

create policy "trophies owner read" on public.trophies
  for select to authenticated
  using (user_id = auth.uid());

grant select, insert on public.leagues to authenticated;
grant select, insert on public.league_members to authenticated;
grant select, insert on public.seasons to authenticated;
grant select on public.standings to authenticated;   -- writes: definer only
grant select on public.trophies to authenticated;    -- writes: definer only

-- Rebuild one season's league table. Points = sum of each member's aura over
-- the season window (privacy-safe: aura only, no raw metrics); win/loss from
-- completed challenges between members inside the window; streak = the
-- member's consecutive-day scoring run ending today/yesterday.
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
    -- Consecutive-day scoring run ending today or yesterday: count rows
    -- where the Nth-newest day is exactly N-1 days before the newest.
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

-- Privacy-safe cross-member aggregate for the all-time league table:
-- total aura + duel wins are exactly the "shareable" tier (§9 — scores,
-- deltas, badges), and only visible to someone who shares a league with
-- the target. Raw events/daily breakdowns stay owner-only.
create or replace function public.all_time_stats(p_user_id uuid)
returns table (points integer, wins integer)
language sql
security definer
set search_path = ''
as $$
  select
    coalesce((select sum(score)::integer from public.aura_scores where user_id = p_user_id), 0),
    coalesce((select count(*)::integer from public.challenges
              where winner_id = p_user_id and status = 'completed'), 0)
  where p_user_id = auth.uid()
     or exists (
       select 1
       from public.league_members mine
       join public.league_members theirs on theirs.league_id = mine.league_id
       where mine.user_id = auth.uid() and theirs.user_id = p_user_id
     );
$$;
revoke execute on function public.all_time_stats(uuid) from public;
grant execute on function public.all_time_stats(uuid) to authenticated;

-- Trophy catalog — earned from verifiable facts, idempotent (unique
-- user_id+kind). Called lazily from GET /me/trophies and after settlement
-- (which awards BOTH participants, so no self-only guard: every award below
-- derives strictly from the target user's real rows — the worst a caller
-- can do is grant someone a trophy they already earned).
create or replace function public.award_trophies(p_user_id uuid default auth.uid())
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_user_id is null then
    raise exception 'award_trophies requires a user';
  end if;

  -- duel_winner: won any completed challenge.
  insert into public.trophies (user_id, kind)
  select p_user_id, 'duel_winner'
  where exists (select 1 from public.challenges where winner_id = p_user_id and status = 'completed')
  on conflict do nothing;

  -- sleep_king: any perfect sleep day.
  insert into public.trophies (user_id, kind)
  select p_user_id, 'sleep_king'
  where exists (
    select 1 from public.daily_scores
    where user_id = p_user_id and category = 'sleep' and normalized_score >= 95
  )
  on conflict do nothing;

  -- clean_week: 7 distinct days with diet scores.
  insert into public.trophies (user_id, kind)
  select p_user_id, 'clean_week'
  where (select count(distinct local_date) from public.daily_scores
         where user_id = p_user_id and category = 'diet') >= 7
  on conflict do nothing;

  -- week_streak: 7 consecutive scored days.
  insert into public.trophies (user_id, kind)
  select p_user_id, 'week_streak'
  where exists (
    select 1 from (
      select local_date - (row_number() over (order by local_date))::integer as grp
      from public.aura_scores where user_id = p_user_id
    ) runs
    group by grp having count(*) >= 7
  )
  on conflict do nothing;

  -- comeback: won a challenge that was trailing at any earlier day.
  insert into public.trophies (user_id, kind)
  select p_user_id, 'comeback'
  where exists (
    select 1
    from public.challenges c
    join lateral (
      select ms.local_date,
             sum(ms.points) filter (where ms.user_id = p_user_id) as mine,
             sum(ms.points) filter (where ms.user_id <> p_user_id) as theirs
      from public.matchup_scores ms
      where ms.challenge_id = c.id and ms.local_date < (c.ends_at at time zone 'UTC')::date
      group by ms.local_date
    ) days on days.theirs > days.mine
    where c.winner_id = p_user_id and c.status = 'completed'
  )
  on conflict do nothing;
end;
$$;

revoke execute on function public.award_trophies(uuid) from public;
grant execute on function public.award_trophies(uuid) to authenticated;

-- Settlement now awards trophies to both participants of a freshly
-- completed challenge.
create or replace function public.settle_due_challenges()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_settled record;
begin
  for v_settled in
    update public.challenges c
    set status = 'completed',
        winner_id = totals.winner_id
    from (
      select
        ch.id,
        case
          when coalesce(a_pts.total, 0) > coalesce(b_pts.total, 0) then ch.a_user_id
          when coalesce(b_pts.total, 0) > coalesce(a_pts.total, 0) then ch.b_user_id
          else null
        end as winner_id
      from public.challenges ch
      left join lateral (
        select sum(points) as total from public.matchup_scores
        where challenge_id = ch.id and user_id = ch.a_user_id
      ) a_pts on true
      left join lateral (
        select sum(points) as total from public.matchup_scores
        where challenge_id = ch.id and user_id = ch.b_user_id
      ) b_pts on true
      where ch.status = 'active' and ch.ends_at < now()
    ) totals
    where c.id = totals.id
    returning c.a_user_id, c.b_user_id
  loop
    perform public.award_trophies(v_settled.a_user_id);
    perform public.award_trophies(v_settled.b_user_id);
  end loop;
end;
$$;
