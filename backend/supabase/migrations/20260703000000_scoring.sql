-- §4.4 Scoring (B3) — derived data, always recomputable from health_events.
--
-- Trust model: scores decide competitions, so clients must never write them
-- (backend-plan §1: "computed here, never trusted from the client").
-- Tables grant SELECT only; all writes go through recompute_scores(), which
-- is SECURITY DEFINER (bypasses RLS for the upserts) but scopes every read
-- and write to auth.uid() — a caller can only ever recompute themselves,
-- and recomputation is deterministic from their own raw events, so there is
-- no cheat vector in exposing it.

-- Personal baselines (§7 fairness: compete vs your own baseline, not
-- absolute numbers). One row per user/category/window.
create table public.baselines (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  category text not null check (category in ('sleep', 'activity', 'recovery', 'diet', 'screen')),
  "window" text not null default '14d',
  mean numeric not null,
  stddev numeric not null,
  updated_at timestamptz not null default now(),
  unique (user_id, category, "window")
);

-- One row per user/local_date/category.
create table public.daily_scores (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  local_date date not null,
  category text not null check (category in ('sleep', 'activity', 'recovery', 'diet', 'screen')),
  raw_value numeric not null,
  baseline numeric,
  normalized_score integer not null check (normalized_score between 0 and 100),
  is_capped boolean not null default false,
  computed_at timestamptz not null default now(),
  unique (user_id, local_date, category)
);

-- The single daily number (0–1000) + its category breakdown.
create table public.aura_scores (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  local_date date not null,
  score integer not null check (score between 0 and 1000),
  breakdown jsonb not null default '{}'::jsonb,
  computed_at timestamptz not null default now(),
  unique (user_id, local_date)
);

create index daily_scores_user_date_idx on public.daily_scores (user_id, local_date);
create index aura_scores_user_date_idx on public.aura_scores (user_id, local_date);

alter table public.baselines enable row level security;
alter table public.daily_scores enable row level security;
alter table public.aura_scores enable row level security;

create policy "baselines owner read" on public.baselines
  for select to authenticated using (user_id = auth.uid());
create policy "daily_scores owner read" on public.daily_scores
  for select to authenticated using (user_id = auth.uid());
create policy "aura_scores owner read" on public.aura_scores
  for select to authenticated using (user_id = auth.uid());

-- SELECT only — writes are the definer function's alone (see header).
grant select on public.baselines to authenticated;
grant select on public.daily_scores to authenticated;
grant select on public.aura_scores to authenticated;

-- Recompute one local day for the calling user. Invoked from /ingest after
-- each batch (per touched local_date — late/out-of-order data recomputes
-- past days, §6.6) and lazily from GET /scores/today.
--
-- Category raw values (units cancel out in the z-score, so each category
-- just needs internal consistency):
--   sleep    — seconds asleep (asleep* stages; falls back to all sleep rows
--              for stage-less sources)
--   activity — steps (HK step count; the one universally comparable signal)
--   recovery — mean HRV SDNN (ms)
--   diet     — meals logged (consistency, not calories — honest until real
--              nutrition analysis exists, §11)
--   screen   — screen_usage total (lower is better → z inverted)
--
-- Score = clamp(50 + 25z, 0, 100) with z capped at ±2 (anti-gaming cap,
-- flagged in is_capped). Baseline = trailing-14-day mean/stddev once ≥3 data
-- days exist; population defaults before that. Aura = weighted mean × 10
-- (sleep .25, activity .25, recovery .20, diet .15, screen .15, renormalized
-- over the categories present that day).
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

  -- Refresh trailing baselines for categories with enough history.
  insert into public.baselines (user_id, category, "window", mean, stddev)
  select v_user_id, category, '14d', avg(raw), coalesce(stddev_samp(raw), 0)
  from _daily_raws
  group by category
  having count(*) >= 3
  on conflict (user_id, category, "window") do update set
    mean = excluded.mean,
    stddev = excluded.stddev,
    updated_at = now();

  -- Score the requested day.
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
    -- Personal baseline once established, population defaults before.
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
        then -((d.raw - b.mean) / b.stddev)   -- lower screen time is better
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

  -- Drop scores for categories whose events disappeared (full recompute
  -- semantics — scores are derived data).
  delete from public.daily_scores ds
  where ds.user_id = v_user_id and ds.local_date = p_local_date
    and not exists (
      select 1 from _daily_raws d
      where d.local_date = p_local_date and d.category = ds.category
    );

  -- Aura composite over whatever categories the day actually has.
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

  drop table if exists _daily_raws;
end;
$$;

revoke execute on function public.recompute_scores(date) from public;
grant execute on function public.recompute_scores(date) to authenticated;
