-- Duel chat — 1:1 messages scoped to a challenge (the "trash talk" thread on
-- the duel screen). Privacy flows entirely from challenge membership, the same
-- model as matchup_scores (§9): only the two participants can read the thread
-- or post to it, and a sender may only write as themselves.

create table public.duel_messages (
  id uuid primary key default gen_random_uuid(),
  challenge_id uuid not null references public.challenges (id) on delete cascade,
  sender_id uuid not null references public.users (id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);

create index duel_messages_thread_idx on public.duel_messages (challenge_id, created_at);

alter table public.duel_messages enable row level security;

create policy "duel_messages participants read" on public.duel_messages
  for select to authenticated
  using (exists (
    select 1 from public.challenges c
    where c.id = challenge_id
      and (c.a_user_id = auth.uid() or c.b_user_id = auth.uid())
  ));

create policy "duel_messages sender inserts own" on public.duel_messages
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and exists (
      select 1 from public.challenges c
      where c.id = challenge_id
        and (c.a_user_id = auth.uid() or c.b_user_id = auth.uid())
    )
  );

grant select, insert on public.duel_messages to authenticated;

-- Live thread updates ride the same realtime publication as the rest of the
-- app (iOS polls the thread today; the channel is ready when it switches).
alter publication supabase_realtime add table public.duel_messages;
