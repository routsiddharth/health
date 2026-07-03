-- §4.3 / §9 Consent, Privacy & Security (B2).
--
-- Two tables: privacy_settings (current per-user toggles, one row per user)
-- and consent_records (append-only-in-spirit history of grants/revokes —
-- mutation only ever happens through revoke_consent(), never a raw UPDATE
-- grant, so the client can insert history but never rewrite it).

create table public.privacy_settings (
  user_id uuid primary key references public.users (id) on delete cascade,
  -- Categories excluded from scoring/sharing entirely — recompute_scores()
  -- drops them before they ever reach daily_scores/aura_scores/matchup_scores
  -- (social-plan.md: "let users hide categories they do not want included").
  hidden_categories text[] not null default '{}',
  share_raw_data boolean not null default false,
  retain_meal_photos boolean not null default true,
  updated_at timestamptz not null default now()
);

create trigger set_updated_at
  before update on public.privacy_settings
  for each row execute function public.set_updated_at();

alter table public.privacy_settings enable row level security;

create policy "privacy_settings owner rw" on public.privacy_settings
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

grant select, insert, update on public.privacy_settings to authenticated;

create table public.consent_records (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  source text not null check (source in (
    'apple_health', 'whoop', 'screen_time', 'manual',
    'oura', 'garmin', 'fitbit', 'withings', 'clinical_record'
  )),
  -- null = whole-source grant/revoke, not scoped to one category.
  category text check (category in (
    'sleep', 'recovery', 'activity', 'heart', 'screen_usage', 'meal', 'body', 'lab', 'medication'
  )),
  scope text not null check (scope in ('read', 'write')),
  granted boolean not null default true,
  granted_at timestamptz not null default now(),
  revoked_at timestamptz
);

create index consent_records_user_idx on public.consent_records (user_id, source, category, scope, granted_at desc);

alter table public.consent_records enable row level security;

create policy "consent_records owner read" on public.consent_records
  for select to authenticated using (user_id = auth.uid());
create policy "consent_records owner insert" on public.consent_records
  for insert to authenticated with check (user_id = auth.uid());

-- SELECT + INSERT only: no UPDATE grant at all. revoked_at is only ever set
-- by revoke_consent() (SECURITY DEFINER, below) — the audit trail can grow
-- but a client can never rewrite a past grant's history directly.
grant select, insert on public.consent_records to authenticated;

-- Extend handle_new_user() (from 20260702120100) to also seed default
-- privacy_settings — same signup-time provisioning spot as public.users.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
declare
  full_name text;
begin
  full_name := nullif(trim(
    coalesce(new.raw_user_meta_data ->> 'given_name', '') || ' ' ||
    coalesce(new.raw_user_meta_data ->> 'family_name', '')
  ), '');

  insert into public.users (id, apple_sub, display_name, avatar_url, handle)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'sub', new.raw_user_meta_data ->> 'provider_id'),
    full_name,
    new.raw_user_meta_data ->> 'picture',
    'user_' || replace(new.id::text, '-', '')
  )
  on conflict (id) do nothing;

  insert into public.privacy_settings (user_id) values (new.id)
  on conflict (user_id) do nothing;

  return new;
end;
$$;

-- Records a grant. Used both from POST /consent (explicit, e.g. a privacy
-- settings screen) and from POST /connections/:source (implicit — connecting
-- a source IS granting read consent for it).
create or replace function public.grant_consent(p_source text, p_category text, p_scope text)
returns public.consent_records
language plpgsql
security definer set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_row public.consent_records;
begin
  if v_user_id is null then
    raise exception 'grant_consent requires an authenticated user';
  end if;

  insert into public.consent_records (user_id, source, category, scope, granted, granted_at)
  values (v_user_id, p_source, p_category, p_scope, true, now())
  returning * into v_row;

  return v_row;
end;
$$;

grant execute on function public.grant_consent(text, text, text) to authenticated;

-- Revokes the caller's active grant(s) for a source (optionally narrowed to
-- one category/scope). A whole-source revoke (p_category is null) also stops
-- sync and drops tokens (§9: "revoking a source stops sync and deletes its
-- tokens") — done here, not duplicated in the connections edge function.
create or replace function public.revoke_consent(p_source text, p_category text, p_scope text)
returns void
language plpgsql
security definer set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'revoke_consent requires an authenticated user';
  end if;

  update public.consent_records
  set revoked_at = now()
  where user_id = v_user_id
    and source = p_source
    and (p_category is null or category = p_category)
    and (p_scope is null or scope = p_scope)
    and granted = true
    and revoked_at is null;

  if p_category is null then
    update public.source_connections
    set status = 'revoked'
    where user_id = v_user_id and source = p_source;

    delete from public.oauth_tokens t
    using public.source_connections c
    where t.connection_id = c.id
      and c.user_id = v_user_id
      and c.source = p_source;
  end if;
end;
$$;

grant execute on function public.revoke_consent(text, text, text) to authenticated;

-- Re-declare recompute_scores (same body as 20260703010000) with one change:
-- categories the caller has hidden via privacy_settings never reach
-- daily_scores/aura_scores/matchup_scores at all — enforced in the schema,
-- not just at the API layer (§9).
create or replace function public.recompute_scores(p_local_date date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_hidden text[];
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

  -- A category hidden after already appearing in an active matchup must stop
  -- counting from today onward (fairness — an opponent shouldn't keep seeing
  -- points for something you just hid).
  delete from public.matchup_scores ms
  using public.challenges c
  where ms.challenge_id = c.id
    and ms.user_id = v_user_id and ms.local_date = p_local_date
    and ms.category = any (coalesce(v_hidden, '{}'));

  drop table if exists _daily_raws;
end;
$$;

revoke execute on function public.recompute_scores(date) from public;
grant execute on function public.recompute_scores(date) to authenticated;
