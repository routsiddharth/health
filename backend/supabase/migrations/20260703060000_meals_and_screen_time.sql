-- §4.6 / §11 / B8 — Meal stub + Screen Time ingestion path.
--
-- Meals: user-authored content (like posts would be), not derived data —
-- owner gets full CRUD, unlike the definer-write-only scoring tables.
create table public.meals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  -- Storage object path under the meal-photos bucket, or null (either no
  -- photo was taken, or privacy_settings.retain_meal_photos was false at
  -- log time — see functions/meals/index.ts).
  photo_path text,
  logged_at timestamptz not null default now(),
  -- §11: always {} today. MealAnalyzer.analyze() is a stub — see
  -- _shared/meal-analyzer.ts.
  estimate jsonb not null default '{}'::jsonb,
  analysis_status text not null default 'pending' check (analysis_status in ('pending', 'stubbed', 'done')),
  is_manual boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger set_updated_at
  before update on public.meals
  for each row execute function public.set_updated_at();

create index meals_user_logged_at_idx on public.meals (user_id, logged_at desc);

alter table public.meals enable row level security;

create policy "meals owner rw" on public.meals
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

grant select, insert, update, delete on public.meals to authenticated;

-- Storage: a private bucket, RLS-scoped per user by path prefix
-- ({user_id}/{filename}) — the client uploads directly with its own
-- session; the edge function only touches it via the admin client when
-- retain_meal_photos is off (delete-on-write, §9 data minimization).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('meal-photos', 'meal-photos', false, 10485760, array['image/jpeg', 'image/png', 'image/heic'])
on conflict (id) do nothing;

create policy "meal photos owner select" on storage.objects
  for select to authenticated
  using (bucket_id = 'meal-photos' and (storage.foldername(name))[1] = auth.uid()::text);

create policy "meal photos owner insert" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'meal-photos' and (storage.foldername(name))[1] = auth.uid()::text);

create policy "meal photos owner delete" on storage.objects
  for delete to authenticated
  using (bucket_id = 'meal-photos' and (storage.foldername(name))[1] = auth.uid()::text);
