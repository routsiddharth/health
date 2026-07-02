-- §4.2 Normalized health data — the canonical model every source ingests into.

create table public.health_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  source text not null check (source in (
    'apple_health', 'whoop', 'screen_time', 'manual',
    'oura', 'garmin', 'fitbit', 'withings', 'clinical_record'
  )),
  type text not null check (type in (
    'sleep', 'recovery', 'activity', 'heart', 'screen_usage', 'meal', 'body', 'lab', 'medication'
  )),
  start_at timestamptz not null,
  end_at timestamptz,
  value numeric,
  unit text,
  metadata jsonb not null default '{}'::jsonb,
  -- Fixed local-day bucket used for scoring/timelines (§6.5) — computed at
  -- ingestion time from timezone_at_event, not re-derived from start_at at
  -- query time (that would break under DST/travel after the fact).
  local_date date not null,
  timezone_at_event text not null,
  source_external_id text,
  is_manual boolean not null default false,
  ingested_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- Stable hash for known mirrored/cross-source duplicates (§6.3). Computed
  -- by the adapter, not here — what counts as a "trusted" duplicate is
  -- source-pair-specific judgement, not something SQL should decide.
  dedupe_key text
);

create trigger set_updated_at
  before update on public.health_events
  for each row execute function public.set_updated_at();

-- Idempotent re-sync: re-ingesting the same provider event updates it in
-- place instead of duplicating (§6.2).
create unique index health_events_source_external_id_key
  on public.health_events (user_id, source, source_external_id)
  where source_external_id is not null;

-- Cross-source mirror suppression: only used when an adapter has computed a
-- conservative dedupe_key from trusted identifiers (§6.3). Ambiguous
-- overlaps are deliberately left with dedupe_key null so they're preserved.
create unique index health_events_dedupe_key_key
  on public.health_events (user_id, dedupe_key)
  where dedupe_key is not null;

-- Timeline/scoring read pattern: "this user's events for this local day".
create index health_events_user_local_date_idx
  on public.health_events (user_id, local_date, type);

alter table public.health_events enable row level security;

create policy "health_events owner rw" on public.health_events
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

grant select, insert, update on public.health_events to authenticated;

-- Idempotent upsert, dispatching to whichever unique index applies (Postgres
-- allows exactly one ON CONFLICT target per statement, and we have two
-- independent idempotency keys — see §6.2/§6.3). security invoker (default):
-- runs as the calling user, so RLS still governs it like any other write.
create or replace function public.ingest_health_event(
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
as $$
declare
  v_user_id uuid := auth.uid();
  v_row public.health_events;
begin
  if v_user_id is null then
    raise exception 'ingest_health_event requires an authenticated user';
  end if;

  if p_source_external_id is not null then
    insert into public.health_events (
      user_id, source, type, start_at, end_at, value, unit, metadata,
      local_date, timezone_at_event, source_external_id, is_manual, dedupe_key
    ) values (
      v_user_id, p_source, p_type, p_start_at, p_end_at, p_value, p_unit, p_metadata,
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
      v_user_id, p_source, p_type, p_start_at, p_end_at, p_value, p_unit, p_metadata,
      p_local_date, p_timezone_at_event, p_source_external_id, p_is_manual, p_dedupe_key
    )
    on conflict (user_id, dedupe_key) where dedupe_key is not null
    do update set
      -- First writer wins on the actual measurement; only extend end_at if a
      -- later mirror reports a longer span. Prevents a lower-confidence
      -- mirror from silently overwriting a higher-confidence source's value.
      end_at = greatest(coalesce(excluded.end_at, public.health_events.end_at), public.health_events.end_at),
      metadata = public.health_events.metadata || excluded.metadata
    returning * into v_row;
  else
    insert into public.health_events (
      user_id, source, type, start_at, end_at, value, unit, metadata,
      local_date, timezone_at_event, source_external_id, is_manual, dedupe_key
    ) values (
      v_user_id, p_source, p_type, p_start_at, p_end_at, p_value, p_unit, p_metadata,
      p_local_date, p_timezone_at_event, p_source_external_id, p_is_manual, p_dedupe_key
    )
    returning * into v_row;
  end if;

  return v_row;
end;
$$;

grant execute on function public.ingest_health_event(
  text, text, timestamptz, timestamptz, numeric, text, jsonb, date, text, text, boolean, text
) to authenticated;
