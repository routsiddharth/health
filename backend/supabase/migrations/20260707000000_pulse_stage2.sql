-- arena-pulse-plan.md Stage 2 — the Pulse feed's social content store.
--
-- Sensitive/social decoupling (§7): posts hold redacted SNAPSHOTS assembled
-- server-side from the author's own derived tables — never a foreign key
-- into health_events, never raw metrics. The feed read path never joins
-- back to health_events; enforced structurally by this table's shape.

create or replace function public.are_friends(a uuid, b uuid)
returns boolean
language sql
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.friends
    where status = 'accepted'
      and ((user_id = a and friend_id = b) or (user_id = b and friend_id = a))
  );
$$;
revoke execute on function public.are_friends(uuid, uuid) from public;
grant execute on function public.are_friends(uuid, uuid) to authenticated;

create table public.posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.users (id) on delete cascade,
  kind text not null check (kind in ('aura', 'category', 'duel', 'trophy', 'streak', 'text')),
  body text,
  -- Redacted numbers only — e.g. {score, category, delta, series:[…],
  -- opponent:{handle,display_name}, gap}. No raw metrics, no clinical media.
  snapshot jsonb not null default '{}'::jsonb,
  -- Optional, only for explicitly shareable images (e.g. a meal photo the
  -- user chose to share) — never auto-populated from health media.
  media_url text,
  visibility text not null default 'friends' check (visibility in ('friends', 'circle', 'public')),
  league_id uuid references public.leagues (id) on delete set null,
  origin text not null default 'user' check (origin in ('user', 'auto')),
  created_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index posts_author_created_idx on public.posts (author_id, created_at desc);
create index posts_league_created_idx on public.posts (league_id, created_at desc);
create index posts_feed_idx on public.posts (created_at desc, id desc) where deleted_at is null;

-- Posts are immutable content once created — only deleted_at may change
-- (soft delete). Without this, the update policy below (author can update
-- their own row) would let a client rewrite a snapshot's numbers after
-- the fact, defeating §7's "server assembles, client can't forge" guarantee.
create or replace function public.posts_prevent_content_edit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.author_id <> old.author_id or new.kind <> old.kind
     or new.body is distinct from old.body
     or new.snapshot is distinct from old.snapshot
     or new.media_url is distinct from old.media_url
     or new.visibility <> old.visibility
     or new.league_id is distinct from old.league_id
     or new.origin <> old.origin
     or new.created_at <> old.created_at then
    raise exception 'posts are immutable except deleted_at (soft delete only)';
  end if;
  return new;
end;
$$;

create trigger posts_immutable_except_delete
  before update on public.posts
  for each row execute function public.posts_prevent_content_edit();

-- §6.3/§7: can_see_post is the single feed-visibility predicate, reused by
-- both the posts and reactions RLS below and by the GET /pulse read path —
-- DEFINER to avoid recursion (same technique as is_league_member).
create or replace function public.can_see_post(p public.posts)
returns boolean
language sql
security definer
set search_path = ''
as $$
  select
    not public.are_blocked(p.author_id, auth.uid())
    and (
      p.author_id = auth.uid()
      or (p.visibility = 'friends' and public.are_friends(p.author_id, auth.uid()))
      or (p.visibility = 'circle' and p.league_id is not null and public.is_league_member(p.league_id))
      or p.visibility = 'public'
    );
$$;
revoke execute on function public.can_see_post(public.posts) from public;
grant execute on function public.can_see_post(public.posts) to authenticated;

alter table public.posts enable row level security;

create policy "posts select visible" on public.posts
  for select to authenticated
  using (deleted_at is null and public.can_see_post(posts));
create policy "posts insert own user posts" on public.posts
  for insert to authenticated
  with check (author_id = auth.uid() and origin = 'user');
create policy "posts soft delete own" on public.posts
  for update to authenticated
  using (author_id = auth.uid())
  with check (author_id = auth.uid());

grant select, insert, update on public.posts to authenticated;
grant select, insert on public.posts to service_role;

-- Kudos. UNIQUE (post_id, user_id, kind) makes react/unreact idempotent.
create table public.reactions (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  kind text not null check (kind in ('fire', 'clap', 'muscle', 'respect', 'rematch')),
  created_at timestamptz not null default now(),
  unique (post_id, user_id, kind)
);

alter table public.reactions enable row level security;

create policy "reactions select visible" on public.reactions
  for select to authenticated
  using (exists (select 1 from public.posts p where p.id = post_id and public.can_see_post(p)));
create policy "reactions insert own" on public.reactions
  for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (select 1 from public.posts p where p.id = post_id and public.can_see_post(p))
  );
create policy "reactions delete own" on public.reactions
  for delete to authenticated
  using (user_id = auth.uid());

grant select, insert, delete on public.reactions to authenticated;

-- Moderation intake — no authenticated select (reports aren't public);
-- service_role reviews via SQL/Studio in V1 (§6.6).
create table public.post_reports (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts (id) on delete cascade,
  reporter_id uuid not null references public.users (id) on delete cascade,
  reason text not null check (reason in ('spam', 'abuse', 'privacy', 'other')),
  created_at timestamptz not null default now(),
  unique (post_id, reporter_id)
);

alter table public.post_reports enable row level security;

create policy "post_reports insert own" on public.post_reports
  for insert to authenticated
  with check (reporter_id = auth.uid());

grant insert on public.post_reports to authenticated;
grant select on public.post_reports to service_role;

-- Inserts an origin='auto' post — the only door past the "origin='user'"
-- insert check above. Called only from other SECURITY DEFINER functions
-- (award_trophies, settle_due_challenges below), never directly by a
-- client, so — same reasoning as enqueue_push — it needs no EXECUTE grant
-- to authenticated at all.
create or replace function public.create_auto_post(
  p_author uuid, p_kind text, p_snapshot jsonb, p_visibility text default 'friends', p_league uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  insert into public.posts (author_id, kind, snapshot, visibility, league_id, origin)
  values (p_author, p_kind, p_snapshot, p_visibility, p_league, 'auto')
  returning id into v_id;
  return v_id;
end;
$$;

-- Enqueues a "so-and-so reacted" push to a post's author (kudos loop, §6.4).
-- Re-checks can_see_post itself (SECURITY DEFINER bypasses the reactions/
-- posts RLS that already gated the reaction insert) so this can't be used
-- as a visibility oracle for posts the caller can't actually see.
create or replace function public.notify_post_reaction(p_post_id uuid, p_kind text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_post public.posts;
  v_reactor_name text;
begin
  select * into v_post from public.posts where id = p_post_id and deleted_at is null;
  if v_post.id is null or v_post.author_id = auth.uid() then
    return;
  end if;
  if not public.can_see_post(v_post) then
    return;
  end if;

  select coalesce(display_name, handle) into v_reactor_name
  from public.users where id = auth.uid();

  perform public.enqueue_push(
    v_post.author_id,
    'New reaction',
    coalesce(v_reactor_name, 'Someone') || ' reacted to your post',
    jsonb_build_object('type', 'reaction', 'post_id', p_post_id)
  );
end;
$$;
revoke execute on function public.notify_post_reaction(uuid, text) from public;
grant execute on function public.notify_post_reaction(uuid, text) to authenticated;

-- Re-declare award_trophies (same body as 20260703020000) with one
-- addition: a newly-awarded trophy (not one the user already held) creates
-- a friends-visible auto-post — `on conflict do nothing returning kind`
-- tells us whether THIS call actually inserted a new row, so idempotent
-- re-runs (this is called lazily from GET /me/trophies too) don't spam
-- the feed with duplicate trophy posts.
create or replace function public.award_trophies(p_user_id uuid default auth.uid())
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_awarded text;
begin
  if p_user_id is null then
    raise exception 'award_trophies requires a user';
  end if;

  insert into public.trophies (user_id, kind)
  select p_user_id, 'duel_winner'
  where exists (select 1 from public.challenges where winner_id = p_user_id and status = 'completed')
  on conflict do nothing
  returning kind into v_awarded;
  if v_awarded is not null then
    perform public.create_auto_post(p_user_id, 'trophy', jsonb_build_object('kind', v_awarded), 'friends', null);
  end if;
  v_awarded := null;

  insert into public.trophies (user_id, kind)
  select p_user_id, 'sleep_king'
  where exists (
    select 1 from public.daily_scores
    where user_id = p_user_id and category = 'sleep' and normalized_score >= 95
  )
  on conflict do nothing
  returning kind into v_awarded;
  if v_awarded is not null then
    perform public.create_auto_post(p_user_id, 'trophy', jsonb_build_object('kind', v_awarded), 'friends', null);
  end if;
  v_awarded := null;

  insert into public.trophies (user_id, kind)
  select p_user_id, 'clean_week'
  where (select count(distinct local_date) from public.daily_scores
         where user_id = p_user_id and category = 'diet') >= 7
  on conflict do nothing
  returning kind into v_awarded;
  if v_awarded is not null then
    perform public.create_auto_post(p_user_id, 'trophy', jsonb_build_object('kind', v_awarded), 'friends', null);
  end if;
  v_awarded := null;

  insert into public.trophies (user_id, kind)
  select p_user_id, 'week_streak'
  where exists (
    select 1 from (
      select local_date - (row_number() over (order by local_date))::integer as grp
      from public.aura_scores where user_id = p_user_id
    ) runs
    group by grp having count(*) >= 7
  )
  on conflict do nothing
  returning kind into v_awarded;
  if v_awarded is not null then
    perform public.create_auto_post(p_user_id, 'trophy', jsonb_build_object('kind', v_awarded), 'friends', null);
  end if;
  v_awarded := null;

  insert into public.trophies (user_id, kind)
  select p_user_id, 'comeback'
  where exists (
    select 1
    from public.challenges c
    join lateral (
      select ms.local_date,
             sum(ms.points) filter (where ms.user_id = p_user_id) as mine,
             sum(ms.points) filter (where ms.user_id <> p_user_id) as theirs
      from public.matchup_scores ms
      where ms.challenge_id = c.id and ms.local_date < (c.ends_at at time zone 'UTC')::date
      group by ms.local_date
    ) days on days.theirs > days.mine
    where c.winner_id = p_user_id and c.status = 'completed'
  )
  on conflict do nothing
  returning kind into v_awarded;
  if v_awarded is not null then
    perform public.create_auto_post(p_user_id, 'trophy', jsonb_build_object('kind', v_awarded), 'friends', null);
  end if;
end;
$$;

revoke execute on function public.award_trophies(uuid) from public;
grant execute on function public.award_trophies(uuid) to authenticated;

-- Re-declare settle_due_challenges (same body as 20260703040000) with one
-- addition: each participant gets a friends-visible duel-result auto-post,
-- built from the same per-participant totals already computed for
-- settlement — no re-scan of raw data.
create or replace function public.settle_due_challenges()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_settled record;
  v_a_profile record;
  v_b_profile record;
begin
  for v_settled in
    update public.challenges c
    set status = 'completed',
        winner_id = totals.winner_id
    from (
      select
        ch.id,
        coalesce(a_pts.total, 0) as a_total,
        coalesce(b_pts.total, 0) as b_total,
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
    returning c.id, c.a_user_id, c.b_user_id, c.winner_id, totals.a_total, totals.b_total
  loop
    perform public.award_trophies(v_settled.a_user_id);
    perform public.award_trophies(v_settled.b_user_id);

    select display_name, handle into v_a_profile from public.users where id = v_settled.a_user_id;
    select display_name, handle into v_b_profile from public.users where id = v_settled.b_user_id;

    perform public.create_auto_post(
      v_settled.a_user_id, 'duel',
      jsonb_build_object(
        'score', v_settled.a_total, 'opponent_score', v_settled.b_total,
        'gap', v_settled.a_total - v_settled.b_total,
        'won', v_settled.winner_id = v_settled.a_user_id,
        'opponent', jsonb_build_object('handle', v_b_profile.handle, 'display_name', v_b_profile.display_name)
      ),
      'friends', null
    );
    perform public.create_auto_post(
      v_settled.b_user_id, 'duel',
      jsonb_build_object(
        'score', v_settled.b_total, 'opponent_score', v_settled.a_total,
        'gap', v_settled.b_total - v_settled.a_total,
        'won', v_settled.winner_id = v_settled.b_user_id,
        'opponent', jsonb_build_object('handle', v_a_profile.handle, 'display_name', v_a_profile.display_name)
      ),
      'friends', null
    );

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

revoke execute on function public.settle_due_challenges() from public;
grant execute on function public.settle_due_challenges() to authenticated;
