-- §8 / B6 — Notifications + realtime.
--
-- No real queue exists in this project (pg-boss/BullMQ is deferred — see
-- backend-plan.md §2 "later"); every job type so far has been handled
-- inline/lazily instead (recompute on ingest, settlement swept on read).
-- Push is the one thing that genuinely can't be lazy — a notification has to
-- fire from the event, not wait for the next read. push_outbox is the
-- smallest thing that keeps the same "no separate worker" shape: definer
-- functions that already detect notable events (settlement, lead changes)
-- write a row; the edge function that just invoked them drains it inline,
-- right after the RPC call, in the same request.

create table public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  -- Globally unique, not per-user: the same physical device's token must be
  -- reassignable when a different account signs in on it. Reassignment goes
  -- through register_device() (below), not a raw upsert, because RLS's
  -- "using" clause on UPDATE checks the row's CURRENT owner — which would
  -- block exactly the reassignment case.
  token text not null unique,
  platform text not null default 'apns' check (platform in ('apns')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger set_updated_at
  before update on public.device_tokens
  for each row execute function public.set_updated_at();

alter table public.device_tokens enable row level security;

create policy "device_tokens owner select" on public.device_tokens
  for select to authenticated using (user_id = auth.uid());
create policy "device_tokens owner delete" on public.device_tokens
  for delete to authenticated using (user_id = auth.uid());

-- No INSERT/UPDATE grant: registration only happens through
-- register_device(), never a direct client upsert.
grant select, delete on public.device_tokens to authenticated;
grant select on public.device_tokens to service_role;

create or replace function public.register_device(p_token text, p_platform text default 'apns')
returns public.device_tokens
language plpgsql
security definer set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_row public.device_tokens;
begin
  if v_user_id is null then
    raise exception 'register_device requires an authenticated user';
  end if;

  insert into public.device_tokens (user_id, token, platform)
  values (v_user_id, p_token, p_platform)
  on conflict (token) do update set
    user_id = excluded.user_id,
    platform = excluded.platform,
    updated_at = now()
  returning * into v_row;

  return v_row;
end;
$$;

grant execute on function public.register_device(text, text) to authenticated;

-- Outbox: service_role only. Drained by the edge function that triggered the
-- underlying event, using the admin client — a notification isn't "this
-- user's own data" the way health_events/daily_scores are, so it doesn't
-- belong behind the usual owner-RLS + authenticated-grant pattern.
create table public.push_outbox (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  title text not null,
  body text not null,
  deep_link jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  sent_at timestamptz
);

create index push_outbox_unsent_idx on public.push_outbox (user_id, sent_at) where sent_at is null;

alter table public.push_outbox enable row level security;
-- Deliberately zero policies for anon/authenticated: default-deny. Only
-- service_role (which bypasses RLS) touches this table.
grant select, update on public.push_outbox to service_role;

-- Called only from other SECURITY DEFINER functions below (settle_due_
-- challenges, recompute_scores) — never directly by a client, so it needs no
-- EXECUTE grant to authenticated at all.
create or replace function public.enqueue_push(p_user_id uuid, p_title text, p_body text, p_deep_link jsonb)
returns void
language plpgsql
security definer set search_path = ''
as $$
begin
  insert into public.push_outbox (user_id, title, body, deep_link)
  values (p_user_id, p_title, p_body, p_deep_link);
end;
$$;

-- Re-declare settle_due_challenges (same body as 20260703020000) with one
-- addition: enqueue a result push to both participants of a freshly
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
    returning c.id, c.a_user_id, c.b_user_id, c.winner_id
  loop
    perform public.award_trophies(v_settled.a_user_id);
    perform public.award_trophies(v_settled.b_user_id);

    perform public.enqueue_push(
      v_settled.a_user_id,
      case when v_settled.winner_id = v_settled.a_user_id then 'You won your duel!' else 'Your duel is settled' end,
      case
        when v_settled.winner_id = v_settled.a_user_id then 'Rematch to keep the streak going.'
        when v_settled.winner_id is null then 'It ended in a tie.'
        else 'Your opponent took this one — rematch?'
      end,
      jsonb_build_object('type', 'challenge', 'id', v_settled.id)
    );
    perform public.enqueue_push(
      v_settled.b_user_id,
      case when v_settled.winner_id = v_settled.b_user_id then 'You won your duel!' else 'Your duel is settled' end,
      case
        when v_settled.winner_id = v_settled.b_user_id then 'Rematch to keep the streak going.'
        when v_settled.winner_id is null then 'It ended in a tie.'
        else 'Your opponent took this one — rematch?'
      end,
      jsonb_build_object('type', 'challenge', 'id', v_settled.id)
    );
  end loop;
end;
$$;

-- Re-declare recompute_scores (same body as 20260703030000) with one
-- addition: a comeback/lead-change push (§8 "Maya passed you in recovery").
-- Scoped to one direction only — notify the OPPONENT when this recompute
-- causes the caller to newly overtake them on cumulative total for an
-- active challenge. The reverse (caller falling behind — e.g. from
-- retroactively hiding a category, §B2) is not covered; doubling this logic
-- for a much rarer case isn't worth it yet.
create or replace function public.recompute_scores(p_local_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_hidden text[];
  r record;
begin
  if v_user_id is null then
    raise exception 'recompute_scores requires an authenticated user';
  end if;

  select coalesce(hidden_categories, '{}') into v_hidden
  from public.privacy_settings where user_id = v_user_id;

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
  delete from _daily_raws where category = any (coalesce(v_hidden, '{}'));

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

  delete from public.matchup_scores ms
  using public.challenges c
  where ms.challenge_id = c.id
    and ms.user_id = v_user_id and ms.local_date = p_local_date
    and ms.category = any (coalesce(v_hidden, '{}'));

  -- Comeback trigger (§8): did this recompute just flip the cumulative lead?
  for r in
    select
      c.id as challenge_id,
      case when c.a_user_id = v_user_id then c.b_user_id else c.a_user_id end as opponent_id,
      coalesce(mine.total, 0) as mine_total,
      coalesce(theirs.total, 0) as theirs_total,
      coalesce(mine_prev.total, 0) as mine_prev_total,
      coalesce(theirs_prev.total, 0) as theirs_prev_total
    from public.challenges c
    cross join lateral (
      select sum(points) as total from public.matchup_scores
      where challenge_id = c.id and user_id = v_user_id and local_date <= p_local_date
    ) mine
    cross join lateral (
      select sum(points) as total from public.matchup_scores
      where challenge_id = c.id
        and user_id = (case when c.a_user_id = v_user_id then c.b_user_id else c.a_user_id end)
        and local_date <= p_local_date
    ) theirs
    cross join lateral (
      select sum(points) as total from public.matchup_scores
      where challenge_id = c.id and user_id = v_user_id and local_date < p_local_date
    ) mine_prev
    cross join lateral (
      select sum(points) as total from public.matchup_scores
      where challenge_id = c.id
        and user_id = (case when c.a_user_id = v_user_id then c.b_user_id else c.a_user_id end)
        and local_date < p_local_date
    ) theirs_prev
    where (c.a_user_id = v_user_id or c.b_user_id = v_user_id)
      and c.status = 'active'
  loop
    if r.mine_prev_total <= r.theirs_prev_total and r.mine_total > r.theirs_total then
      perform public.enqueue_push(
        r.opponent_id,
        'You just got passed',
        'Your duel opponent took the lead.',
        jsonb_build_object('type', 'challenge', 'id', r.challenge_id)
      );
    end if;
  end loop;

  drop table if exists _daily_raws;
end;
$$;

revoke execute on function public.recompute_scores(date) from public;
grant execute on function public.recompute_scores(date) to authenticated;

-- Realtime: RLS already scopes every one of these tables to their owner (or,
-- for challenges/matchup_scores, to participants) — adding a table to this
-- publication is the only backend-side step; Postgres Changes filters each
-- subscriber's broadcast through the same RLS policies already in force
-- (confirmed against current Supabase Realtime docs). No client consumes
-- this yet (iOS still uses PollingRealtimeClient) — this just makes the
-- channel available for when it does.
alter publication supabase_realtime add table public.aura_scores;
alter publication supabase_realtime add table public.matchup_scores;
alter publication supabase_realtime add table public.standings;
alter publication supabase_realtime add table public.challenges;
