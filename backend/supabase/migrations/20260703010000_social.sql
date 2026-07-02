-- §4.5 Social V1 (B4) — friends, invites, 1v1 challenges, matchup scoring.
--
-- Privacy in the schema: opponents see each other ONLY through the
-- user_public view (display fields, nothing else) and through matchup
-- POINTS — never each other's raw health_events/daily_scores rows (those
-- stay owner-only, §9). Matchup points are derived data written exclusively
-- by the scoring/settlement definer functions, same trust model as B3.

-- Public display projection of a user. The view runs with owner rights
-- (NOT security_invoker) precisely so any authenticated user can resolve
-- display data for opponents/inviters — it exposes these four columns and
-- nothing else.
create view public.user_public as
  select id, display_name, handle, avatar_url from public.users;
grant select on public.user_public to authenticated;

-- Friendships. One row per edge; treated as symmetric once accepted.
create table public.friends (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  friend_id uuid not null references public.users (id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'blocked')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, friend_id),
  check (user_id <> friend_id)
);

create trigger set_updated_at
  before update on public.friends
  for each row execute function public.set_updated_at();

alter table public.friends enable row level security;

create policy "friends visible to either side" on public.friends
  for select to authenticated
  using (user_id = auth.uid() or friend_id = auth.uid());
create policy "friends insert own edge" on public.friends
  for insert to authenticated
  with check (user_id = auth.uid());
create policy "friends update either side" on public.friends
  for update to authenticated
  using (user_id = auth.uid() or friend_id = auth.uid())
  with check (user_id = auth.uid() or friend_id = auth.uid());

grant select, insert, update on public.friends to authenticated;

-- Invites — opaque short codes powering deferred deep links (§9: the code
-- is the ONLY thing that ever travels through third-party channels).
-- No anon grants: the unauth preview endpoint reads via the service role
-- and returns a redacted shape.
create table public.invites (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  inviter_id uuid not null references public.users (id) on delete cascade,
  type text not null default 'duel' check (type in ('duel', 'league')),
  payload jsonb not null default '{}'::jsonb,
  expires_at timestamptz not null,
  redeemed_by uuid references public.users (id) on delete set null,
  redeemed_at timestamptz,
  created_at timestamptz not null default now()
);

alter table public.invites enable row level security;

create policy "invites inviter rw" on public.invites
  for all to authenticated
  using (inviter_id = auth.uid())
  with check (inviter_id = auth.uid());

grant select, insert on public.invites to authenticated;

-- 1v1 challenges (matchups).
create table public.challenges (
  id uuid primary key default gen_random_uuid(),
  type text not null default 'weekly' check (type in ('daily', 'weekly', 'monthly')),
  a_user_id uuid not null references public.users (id) on delete cascade,
  b_user_id uuid not null references public.users (id) on delete cascade,
  categories text[] not null default '{sleep,activity,recovery,diet,screen}',
  starts_at timestamptz not null default now(),
  ends_at timestamptz not null,
  status text not null default 'active'
    check (status in ('pending', 'active', 'completed', 'cancelled', 'expired')),
  winner_id uuid references public.users (id) on delete set null,
  -- FKs land with B5 (leagues/seasons tables don't exist yet).
  league_id uuid,
  season_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (a_user_id <> b_user_id)
);

create trigger set_updated_at
  before update on public.challenges
  for each row execute function public.set_updated_at();

create index challenges_participant_idx on public.challenges (a_user_id, status);
create index challenges_participant_b_idx on public.challenges (b_user_id, status);

alter table public.challenges enable row level security;

create policy "challenges participants read" on public.challenges
  for select to authenticated
  using (a_user_id = auth.uid() or b_user_id = auth.uid());
create policy "challenges create as a" on public.challenges
  for insert to authenticated
  with check (a_user_id = auth.uid());
create policy "challenges participants update" on public.challenges
  for update to authenticated
  using (a_user_id = auth.uid() or b_user_id = auth.uid())
  with check (a_user_id = auth.uid() or b_user_id = auth.uid());

grant select, insert, update on public.challenges to authenticated;

-- Matchup scoring — precomputed per (challenge, user, day, category) so
-- duel reads never scan raw events (§7 read path). Written only by
-- recompute_scores/settlement (definer); participants read both sides'
-- POINTS (that's the deal of a duel) but never the underlying raw data.
create table public.matchup_scores (
  id uuid primary key default gen_random_uuid(),
  challenge_id uuid not null references public.challenges (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  local_date date not null,
  category text not null check (category in ('sleep', 'activity', 'recovery', 'diet', 'screen')),
  points integer not null default 0,
  momentum integer not null default 0,
  computed_at timestamptz not null default now(),
  unique (challenge_id, user_id, local_date, category)
);

create index matchup_scores_challenge_idx on public.matchup_scores (challenge_id, local_date);

alter table public.matchup_scores enable row level security;

create policy "matchup_scores participants read" on public.matchup_scores
  for select to authenticated
  using (exists (
    select 1 from public.challenges c
    where c.id = challenge_id
      and (c.a_user_id = auth.uid() or c.b_user_id = auth.uid())
  ));

grant select on public.matchup_scores to authenticated;

-- The invites function's admin client powers the unauth preview + redeem
-- path. service_role gets NO default table privileges in this project
-- (grants are always explicit, like authenticated's), so grant exactly what
-- that path touches — nothing more.
grant select, update on public.invites to service_role;
grant select, insert, update on public.friends to service_role;
grant select, insert on public.challenges to service_role;
grant select on public.user_public to service_role;

-- Feed matchup points from daily scoring: recompute_scores() gains a final
-- step that mirrors the caller's category scores into any of their active
-- challenges covering that day. Replace the function wholesale (same body
-- as 20260703000000 plus the matchup step).
create or replace function public.recompute_scores(p_local_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'recompute_scores requires an authenticated user';
  end if;

  create temp table _daily_raws on commit drop as
  with window_events as (
    select local_date, type, value, metadata
    from public.health_events
    where user_id = v_user_id
      and local_date between p_local_date - 13 and p_local_date
  )
  select local_date, 'sleep'::text as category,
         coalesce(
           nullif(sum(value) filter (
             where coalesce(metadata->>'stage', 'asleepUnspecified') like 'asleep%'
           ), 0),
           sum(value)
         ) as raw
    from window_events where type = 'sleep' group by local_date
  union all
  select local_date, 'activity',
         sum(value) filter (
           where metadata->>'type_identifier' = 'HKQuantityTypeIdentifierStepCount'
         )
    from window_events where type = 'activity' group by local_date
  union all
  select local_date, 'recovery',
         avg(value) filter (
           where metadata->>'type_identifier' = 'HKQuantityTypeIdentifierHeartRateVariabilitySDNN'
         )
    from window_events where type = 'recovery' group by local_date
  union all
  select local_date, 'diet', count(*)::numeric
    from window_events where type = 'meal' group by local_date
  union all
  select local_date, 'screen', sum(value)
    from window_events where type = 'screen_usage' group by local_date;

  delete from _daily_raws where raw is null;

  insert into public.baselines (user_id, category, "window", mean, stddev)
  select v_user_id, category, '14d', avg(raw), coalesce(stddev_samp(raw), 0)
  from _daily_raws
  group by category
  having count(*) >= 3
  on conflict (user_id, category, "window") do update set
    mean = excluded.mean,
    stddev = excluded.stddev,
    updated_at = now();

  insert into public.daily_scores
    (user_id, local_date, category, raw_value, baseline, normalized_score, is_capped, computed_at)
  select
    v_user_id,
    p_local_date,
    d.category,
    d.raw,
    b.mean,
    greatest(0, least(100, round(50 + 25 * z.capped)))::integer,
    z.raw_z is distinct from z.capped,
    now()
  from _daily_raws d
  cross join lateral (
    select
      coalesce(b0.mean, def.mean) as mean,
      coalesce(nullif(b0.stddev, 0), def.stddev) as stddev
    from (values
      ('sleep', 25200.0, 3600.0),
      ('activity', 8000.0, 3000.0),
      ('recovery', 50.0, 20.0),
      ('diet', 2.0, 1.0),
      ('screen', 240.0, 90.0)
    ) as def (category, mean, stddev)
    left join public.baselines b0
      on b0.user_id = v_user_id and b0.category = d.category and b0."window" = '14d'
    where def.category = d.category
  ) b
  cross join lateral (
    select raw_z, greatest(-2, least(2, raw_z)) as capped
    from (
      select case when d.category = 'screen'
        then -((d.raw - b.mean) / b.stddev)
        else  ((d.raw - b.mean) / b.stddev)
      end as raw_z
    ) _
  ) z
  where d.local_date = p_local_date
  on conflict (user_id, local_date, category) do update set
    raw_value = excluded.raw_value,
    baseline = excluded.baseline,
    normalized_score = excluded.normalized_score,
    is_capped = excluded.is_capped,
    computed_at = excluded.computed_at;

  delete from public.daily_scores ds
  where ds.user_id = v_user_id and ds.local_date = p_local_date
    and not exists (
      select 1 from _daily_raws d
      where d.local_date = p_local_date and d.category = ds.category
    );

  insert into public.aura_scores (user_id, local_date, score, breakdown, computed_at)
  select
    v_user_id,
    p_local_date,
    round(10 * sum(ds.normalized_score * w.weight) / sum(w.weight))::integer,
    jsonb_object_agg(ds.category, ds.normalized_score),
    now()
  from public.daily_scores ds
  join (values
    ('sleep', 0.25), ('activity', 0.25), ('recovery', 0.20),
    ('diet', 0.15), ('screen', 0.15)
  ) as w (category, weight) on w.category = ds.category
  where ds.user_id = v_user_id and ds.local_date = p_local_date
  group by ds.user_id
  on conflict (user_id, local_date) do update set
    score = excluded.score,
    breakdown = excluded.breakdown,
    computed_at = excluded.computed_at;

  delete from public.aura_scores a
  where a.user_id = v_user_id and a.local_date = p_local_date
    and not exists (
      select 1 from public.daily_scores ds
      where ds.user_id = v_user_id and ds.local_date = p_local_date
    );

  -- B4: mirror this day's category scores into active matchups covering it.
  -- Points = the day's normalized category score (only categories the
  -- challenge counts); momentum = day-over-day delta.
  insert into public.matchup_scores
    (challenge_id, user_id, local_date, category, points, momentum, computed_at)
  select
    c.id,
    v_user_id,
    p_local_date,
    ds.category,
    ds.normalized_score,
    ds.normalized_score - coalesce(prev.points, ds.normalized_score),
    now()
  from public.challenges c
  join public.daily_scores ds
    on ds.user_id = v_user_id and ds.local_date = p_local_date
   and ds.category = any (c.categories)
  left join public.matchup_scores prev
    on prev.challenge_id = c.id and prev.user_id = v_user_id
   and prev.category = ds.category and prev.local_date = p_local_date - 1
  where (c.a_user_id = v_user_id or c.b_user_id = v_user_id)
    and c.status = 'active'
    and p_local_date between (c.starts_at at time zone 'UTC')::date
                         and (c.ends_at at time zone 'UTC')::date
  on conflict (challenge_id, user_id, local_date, category) do update set
    points = excluded.points,
    momentum = excluded.momentum,
    computed_at = excluded.computed_at;

  drop table if exists _daily_raws;
end;
$$;

revoke execute on function public.recompute_scores(date) from public;
grant execute on function public.recompute_scores(date) to authenticated;

-- Settlement (§7 consistency): matchups settle lazily-but-atomically — any
-- challenge read first sweeps due actives. Winner is computed ONCE from
-- total matchup points and frozen; ties leave winner_id null.
create or replace function public.settle_due_challenges()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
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
  where c.id = totals.id;
end;
$$;

revoke execute on function public.settle_due_challenges() from public;
grant execute on function public.settle_due_challenges() to authenticated;
