-- Shared helpers used by every subsequent migration.

-- Generic updated_at maintenance, attached per-table below.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

comment on function public.set_updated_at() is
  'Row-level trigger: stamps updated_at = now() on every UPDATE.';
