-- D0 (data-source-and-scoring-plan §8): orb identity color.
--
-- `orb_hue` is non-sensitive identity metadata (0-360, like a chosen avatar
-- color) — NOT health data. It's the single input `aura-orb.js` and the
-- SwiftUI `Orb` port need to render a stable, hue-derived identity across
-- Today, Arena, Pulse, People, reactions, and share cards. Generated once at
-- signup; user-editable later is a follow-up, not done here.

alter table public.users
  add column orb_hue integer;

alter table public.users
  add constraint users_orb_hue_range check (orb_hue >= 0 and orb_hue < 360);

-- Backfill existing rows (local dev only — no cloud project provisioned yet)
-- with a stable, deterministic hue derived from the row's own id, so re-runs
-- of this statement are idempotent rather than reshuffling colors.
update public.users
set orb_hue = (('x' || substr(md5(id::text), 1, 8))::bit(32)::bigint % 360)
where orb_hue is null;

alter table public.users
  alter column orb_hue set not null;

-- Re-provision handle_new_user() so new signups get a hue at creation time
-- (same derivation as the backfill, for one code path instead of two).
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

  insert into public.users (id, apple_sub, display_name, avatar_url, handle, orb_hue)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'sub', new.raw_user_meta_data ->> 'provider_id'),
    full_name,
    new.raw_user_meta_data ->> 'picture',
    'user_' || replace(new.id::text, '-', ''),
    (('x' || substr(md5(new.id::text), 1, 8))::bit(32)::bigint % 360)
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

-- user_public gains orb_hue — additive column, existing `select('*')`
-- callers are unaffected; RLS/GRANTs on the view are unchanged.
create or replace view public.user_public as
  select id, display_name, handle, avatar_url, orb_hue from public.users;
