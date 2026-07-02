-- §4.1 Identity & connections
-- users.id is intentionally the same uuid as auth.users.id (1:1 profile row),
-- which lets every RLS policy below use the cheap `auth.uid() = <owner column>` form.

create table public.users (
  id uuid primary key references auth.users (id) on delete cascade,
  apple_sub text unique,
  display_name text,
  avatar_url text,
  handle text not null unique,
  timezone text not null default 'UTC',
  settings jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger set_updated_at
  before update on public.users
  for each row execute function public.set_updated_at();

alter table public.users enable row level security;

create policy "users select own" on public.users
  for select to authenticated
  using (id = auth.uid());

create policy "users update own" on public.users
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

-- No insert/delete policy for authenticated: rows are created by
-- handle_new_user() (security definer, see below) and removed by cascading
-- from auth.users on account deletion (DELETE /me uses the admin API).

-- RLS narrows *which rows*; the Data API also requires a table-level GRANT
-- before a role can touch a table at all (this CLI's default is to NOT
-- auto-expose new tables, unlike older Supabase projects).
grant select, update on public.users to authenticated;

-- Provisions public.users right after Supabase Auth creates the underlying
-- auth.users row (native Sign in with Apple via signInWithIdToken). GoTrue
-- seeds raw_user_meta_data from the verified id_token claims on first
-- creation, so `sub` here is the real Apple `sub` — not something we
-- re-derive. given_name/family_name only arrive because the client forwarded
-- them via `options.data` on the *first* authorization (Apple never repeats
-- the name on later sign-ins).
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

  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- §4.1 source_connections — one row per user per source.
create table public.source_connections (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  source text not null check (source in (
    'apple_health', 'whoop', 'screen_time', 'manual',
    'oura', 'garmin', 'fitbit', 'withings', 'clinical_record'
  )),
  status text not null default 'connected' check (status in ('connected', 'revoked', 'error')),
  connected_at timestamptz,
  last_synced_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, source)
);

create trigger set_updated_at
  before update on public.source_connections
  for each row execute function public.set_updated_at();

alter table public.source_connections enable row level security;

create policy "source_connections owner rw" on public.source_connections
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

grant select, insert, update, delete on public.source_connections to authenticated;

-- §4.1 oauth_tokens — service_role only. Ciphertext columns: encrypted in the
-- connections edge function with a server-side key (see _shared/crypto.ts),
-- never selected by anon/authenticated. RLS is enabled with zero policies for
-- those roles, which defaults to deny; service_role bypasses RLS entirely.
create table public.oauth_tokens (
  id uuid primary key default gen_random_uuid(),
  connection_id uuid not null references public.source_connections (id) on delete cascade,
  access_token_ciphertext text not null,
  refresh_token_ciphertext text,
  expires_at timestamptz,
  scopes text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (connection_id)
);

create trigger set_updated_at
  before update on public.oauth_tokens
  for each row execute function public.set_updated_at();

alter table public.oauth_tokens enable row level security;
revoke all on public.oauth_tokens from anon, authenticated;

-- §4.1 sync_cursors — opaque per (connection, data_type) incremental anchor.
create table public.sync_cursors (
  id uuid primary key default gen_random_uuid(),
  connection_id uuid not null references public.source_connections (id) on delete cascade,
  data_type text not null,
  cursor text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (connection_id, data_type)
);

create trigger set_updated_at
  before update on public.sync_cursors
  for each row execute function public.set_updated_at();

alter table public.sync_cursors enable row level security;

create policy "sync_cursors owner rw" on public.sync_cursors
  for all to authenticated
  using (
    exists (
      select 1 from public.source_connections c
      where c.id = sync_cursors.connection_id and c.user_id = auth.uid()
    )
  )
  with check (
    exists (
      select 1 from public.source_connections c
      where c.id = sync_cursors.connection_id and c.user_id = auth.uid()
    )
  );

grant select, insert, update, delete on public.sync_cursors to authenticated;
