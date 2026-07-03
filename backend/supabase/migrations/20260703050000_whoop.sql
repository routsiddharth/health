-- §10 / B7 — WHOOP integration.
--
-- Webhooks arrive keyed by WHOOP's own numeric user id, not ours — nothing
-- in source_connections could resolve that back to a local user until now.
-- Nullable/provider-specific rather than a new table since WHOOP is the
-- only integration that needs it so far.
alter table public.source_connections add column external_user_id text;

-- One WHOOP account can't be claimed by two different local users.
create unique index source_connections_whoop_external_user_idx
  on public.source_connections (source, external_user_id)
  where external_user_id is not null;

--
-- Unlike Apple Health/manual entries, WHOOP data doesn't arrive from the
-- client — the backend fetches it from WHOOP's API (OAuth callback +
-- webhook, both server-to-server, no Supabase session/auth.uid()). The
-- existing ingest_health_event()/recompute_scores() are SECURITY INVOKER
-- and hard-require auth.uid(), so they can't be called from those flows.
--
-- Rather than duplicate ~150 lines a fourth time (recompute_scores has
-- already been redeclared 3x across B3/B4/B2/B6 for unrelated additions),
-- extract the shared body into _impl functions parameterized by an explicit
-- p_user_id, and add service_role-only "_as" wrappers alongside the existing
-- authenticated ones. service_role-only is essential here: an explicit
-- p_user_id parameter with no ownership check is a privilege-escalation
-- hole if any authenticated client could reach it.

create or replace function public._ingest_health_event_impl(
  p_user_id uuid,
  p_source text,
  p_type text,
  p_start_at timestamptz,
  p_end_at timestamptz,
  p_value numeric,
  p_unit text,
  p_metadata jsonb,
  p_local_date date,
  p_timezone_at_event text,
  p_source_external_id text,
  p_is_manual boolean,
  p_dedupe_key text
)
returns public.health_events
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.health_events;
begin
  if p_source_external_id is not null then
    insert into public.health_events (
      user_id, source, type, start_at, end_at, value, unit, metadata,
      local_date, timezone_at_event, source_external_id, is_manual, dedupe_key
    ) values (
      p_user_id, p_source, p_type, p_start_at, p_end_at, p_value, p_unit, p_metadata,
      p_local_date, p_timezone_at_event, p_source_external_id, p_is_manual, p_dedupe_key
    )
    on conflict (user_id, source, source_external_id) where source_external_id is not null
    do update set
      type = excluded.type,
      start_at = excluded.start_at,
      end_at = excluded.end_at,
      value = excluded.value,
      unit = excluded.unit,
      metadata = excluded.metadata,
      local_date = excluded.local_date,
      timezone_at_event = excluded.timezone_at_event,
      is_manual = excluded.is_manual,
      dedupe_key = excluded.dedupe_key
    returning * into v_row;
  elsif p_dedupe_key is not null then
    insert into public.health_events (
      user_id, source, type, start_at, end_at, value, unit, metadata,
      local_date, timezone_at_event, source_external_id, is_manual, dedupe_key
    ) values (
      p_user_id, p_source, p_type, p_start_at, p_end_at, p_value, p_unit, p_metadata,
      p_local_date, p_timezone_at_event, p_source_external_id, p_is_manual, p_dedupe_key
    )
    on conflict (user_id, dedupe_key) where dedupe_key is not null
    do update set
      end_at = greatest(coalesce(excluded.end_at, public.health_events.end_at), public.health_events.end_at),
      metadata = public.health_events.metadata || excluded.metadata
    returning * into v_row;
  else
    insert into public.health_events (
      user_id, source, type, start_at, end_at, value, unit, metadata,
      local_date, timezone_at_event, source_external_id, is_manual, dedupe_key
    ) values (
      p_user_id, p_source, p_type, p_start_at, p_end_at, p_value, p_unit, p_metadata,
      p_local_date, p_timezone_at_event, p_source_external_id, p_is_manual, p_dedupe_key
    )
    returning * into v_row;
  end if;

  return v_row;
end;
$$;

create or replace function public.ingest_health_event(
  p_source text, p_type text, p_start_at timestamptz, p_end_at timestamptz,
  p_value numeric, p_unit text, p_metadata jsonb, p_local_date date,
  p_timezone_at_event text, p_source_external_id text, p_is_manual boolean, p_dedupe_key text
)
returns public.health_events
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'ingest_health_event requires an authenticated user';
  end if;
  return public._ingest_health_event_impl(
    auth.uid(), p_source, p_type, p_start_at, p_end_at, p_value, p_unit, p_metadata,
    p_local_date, p_timezone_at_event, p_source_external_id, p_is_manual, p_dedupe_key
  );
end;
$$;

grant execute on function public.ingest_health_event(
  text, text, timestamptz, timestamptz, numeric, text, jsonb, date, text, text, boolean, text
) to authenticated;

create or replace function public.ingest_health_event_as(
  p_user_id uuid, p_source text, p_type text, p_start_at timestamptz, p_end_at timestamptz,
  p_value numeric, p_unit text, p_metadata jsonb, p_local_date date,
  p_timezone_at_event text, p_source_external_id text, p_is_manual boolean, p_dedupe_key text
)
returns public.health_events
language plpgsql
security definer
set search_path = ''
as $$
begin
  return public._ingest_health_event_impl(
    p_user_id, p_source, p_type, p_start_at, p_end_at, p_value, p_unit, p_metadata,
    p_local_date, p_timezone_at_event, p_source_external_id, p_is_manual, p_dedupe_key
  );
end;
$$;

revoke all on function public.ingest_health_event_as(
  uuid, text, text, timestamptz, timestamptz, numeric, text, jsonb, date, text, text, boolean, text
) from public, authenticated;
grant execute on function public.ingest_health_event_as(
  uuid, text, text, timestamptz, timestamptz, numeric, text, jsonb, date, text, text, boolean, text
) to service_role;

-- Same extraction for recompute_scores (body unchanged from 20260703040000,
-- just parameterized by p_user_id instead of reading auth.uid() directly).
create or replace function public._recompute_scores_impl(p_user_id uuid, p_local_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := p_user_id;
  v_hidden text[];
  r record;
begin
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

create or replace function public.recompute_scores(p_local_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'recompute_scores requires an authenticated user';
  end if;
  perform public._recompute_scores_impl(auth.uid(), p_local_date);
end;
$$;

revoke execute on function public.recompute_scores(date) from public;
grant execute on function public.recompute_scores(date) to authenticated;

create or replace function public.recompute_scores_as(p_user_id uuid, p_local_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public._recompute_scores_impl(p_user_id, p_local_date);
end;
$$;

revoke all on function public.recompute_scores_as(uuid, date) from public, authenticated;
grant execute on function public.recompute_scores_as(uuid, date) to service_role;
