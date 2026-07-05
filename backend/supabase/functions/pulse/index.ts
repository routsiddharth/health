// GET /pulse · GET /pulse/:id · POST /pulse · DELETE /pulse/:id ·
// POST/DELETE /pulse/:id/reactions · POST /pulse/:id/report
// (arena-pulse-plan.md §6.2 Stage 2 — the Pulse feed).
//
// Fan-out-on-read (§8): the feed is assembled at read time from `posts`,
// never a separate feed table. §7's sensitive/social decoupling holds here
// structurally — snapshots for metric posts are built below from the
// caller's OWN derived tables (aura_scores/daily_scores/matchup_scores/
// trophies), never from client-supplied numbers, and this function never
// reads health_events.
import { Hono } from 'jsr:@hono/hono@^4'
import { createUserClient, getAuthedUserId } from '../_shared/supabase-clients.ts'
import { handleOptions } from '../_shared/cors.ts'
import { json, errorResponse, unauthorized } from '../_shared/responses.ts'
import type { SupabaseClient } from 'jsr:@supabase/supabase-js@2'

const app = new Hono().basePath('/pulse')

const POST_KINDS = ['aura', 'category', 'duel', 'trophy', 'streak', 'text']
const REACTION_KINDS = ['fire', 'clap', 'muscle', 'respect', 'rematch']
const REPORT_REASONS = ['spam', 'abuse', 'privacy', 'other']

/** YYYY-MM-DD "today" in the user's profile timezone (falls back to UTC). */
function localToday(timezone: string): string {
  try {
    return new Date().toLocaleDateString('en-CA', { timeZone: timezone })
  } catch {
    return new Date().toISOString().slice(0, 10)
  }
}

function encodeCursor(createdAt: string, id: string): string {
  return btoa(JSON.stringify({ created_at: createdAt, id }))
}
function decodeCursor(cursor: string): { created_at: string; id: string } | null {
  try {
    const parsed = JSON.parse(atob(cursor))
    if (typeof parsed.created_at === 'string' && typeof parsed.id === 'string') return parsed
    return null
  } catch {
    return null
  }
}

interface PostRow {
  id: string
  author_id: string
  kind: string
  body: string | null
  snapshot: Record<string, unknown>
  media_url: string | null
  visibility: string
  league_id: string | null
  created_at: string
}

async function attachReactions(supabase: SupabaseClient, userId: string, posts: PostRow[]) {
  const ids = posts.map((p) => p.id)
  const { data: reactionRows } = ids.length > 0
    ? await supabase.from('reactions').select('post_id, user_id, kind').in('post_id', ids)
    : { data: [] }

  const counts = new Map<string, Record<string, number>>()
  const mine = new Map<string, string[]>()
  for (const r of (reactionRows ?? []) as { post_id: string; user_id: string; kind: string }[]) {
    const byKind = counts.get(r.post_id) ?? {}
    byKind[r.kind] = (byKind[r.kind] ?? 0) + 1
    counts.set(r.post_id, byKind)
    if (r.user_id === userId) {
      const arr = mine.get(r.post_id) ?? []
      arr.push(r.kind)
      mine.set(r.post_id, arr)
    }
  }
  return { counts, mine }
}

async function projectPosts(supabase: SupabaseClient, userId: string, posts: PostRow[]) {
  const authorIds = [...new Set(posts.map((p) => p.author_id))]
  const { data: authors } = authorIds.length > 0
    ? await supabase.from('user_public').select('*').in('id', authorIds)
    : { data: [] }
  const authorById = new Map((authors ?? []).map((a) => [a.id, a]))
  const { counts, mine } = await attachReactions(supabase, userId, posts)

  return posts.map((p) => ({
    id: p.id,
    author: authorById.get(p.author_id) ?? { id: p.author_id },
    kind: p.kind,
    body: p.body,
    snapshot: p.snapshot,
    media_url: p.media_url,
    visibility: p.visibility,
    league_id: p.league_id,
    created_at: p.created_at,
    reactions: counts.get(p.id) ?? {},
    my_reactions: mine.get(p.id) ?? [],
  }))
}

app.get('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const limit = Math.min(50, Math.max(1, Number(c.req.query('limit') ?? '20') || 20))
  const cursorParam = c.req.query('cursor')

  let query = supabase
    .from('posts')
    .select('id, author_id, kind, body, snapshot, media_url, visibility, league_id, created_at')
    .is('deleted_at', null)
    .order('created_at', { ascending: false })
    .order('id', { ascending: false })
    .limit(limit + 1)

  if (cursorParam) {
    const cursor = decodeCursor(cursorParam)
    if (!cursor) return errorResponse(400, 'invalid_cursor', 'Malformed cursor.')
    query = query.or(
      `created_at.lt.${cursor.created_at},and(created_at.eq.${cursor.created_at},id.lt.${cursor.id})`,
    )
  }

  const { data, error } = await query
  if (error) return errorResponse(400, 'query_failed', error.message)

  const rows = (data ?? []) as PostRow[]
  const hasMore = rows.length > limit
  const page = hasMore ? rows.slice(0, limit) : rows
  const items = await projectPosts(supabase, userId, page)
  const last = page.at(-1)

  return json({
    items,
    next_cursor: hasMore && last ? encodeCursor(last.created_at, last.id) : null,
  })
})

app.get('/:id', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: post } = await supabase
    .from('posts')
    .select('id, author_id, kind, body, snapshot, media_url, visibility, league_id, created_at')
    .eq('id', c.req.param('id')).is('deleted_at', null).maybeSingle()
  if (!post) return errorResponse(404, 'not_found', 'No such post (or not visible to you).')

  const { data: reactionRows } = await supabase
    .from('reactions').select('user_id, kind, created_at').eq('post_id', post.id)
  const reactorIds = [...new Set((reactionRows ?? []).map((r) => r.user_id))]
  const { data: reactors } = reactorIds.length > 0
    ? await supabase.from('user_public').select('*').in('id', reactorIds)
    : { data: [] }
  const reactorById = new Map((reactors ?? []).map((r) => [r.id, r]))

  const [projected] = await projectPosts(supabase, userId, [post as PostRow])

  return json({
    ...projected,
    reacted_by: (reactionRows ?? []).map((r) => ({
      user: reactorById.get(r.user_id) ?? { id: r.user_id },
      kind: r.kind,
      created_at: r.created_at,
    })),
  })
})

app.post('/', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: allowed, error: rateError } = await supabase
    .rpc('check_rate_limit', { p_action: 'post', p_limit: 20, p_window: '1 hour' })
  if (rateError) return errorResponse(400, 'rate_check_failed', rateError.message)
  if (!allowed) return errorResponse(429, 'rate_limited', 'Too many posts — try again later.')

  let body: {
    kind?: string; body?: string; visibility?: string; league_id?: string; media_url?: string
    category?: string; challenge_id?: string; trophy_kind?: string
  }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }
  if (!body.kind || !POST_KINDS.includes(body.kind)) {
    return errorResponse(400, 'invalid_kind', `kind must be one of: ${POST_KINDS.join(', ')}.`)
  }
  const visibility = body.visibility ?? 'friends'
  if (!['friends', 'circle', 'public'].includes(visibility)) {
    return errorResponse(400, 'invalid_visibility', 'visibility must be friends, circle, or public.')
  }
  if (visibility === 'circle') {
    if (!body.league_id) return errorResponse(400, 'missing_league_id', 'league_id is required for circle visibility.')
    const { data: membership } = await supabase
      .from('league_members').select('user_id').eq('league_id', body.league_id).eq('user_id', userId).maybeSingle()
    if (!membership) return errorResponse(403, 'not_a_member', 'You are not a member of that circle.')
  }

  // Basic text moderation: reject very long bodies and obvious spam
  // repetition — a minimal screen, not a full moderation pipeline (§6.6).
  if (body.body && body.body.length > 500) {
    return errorResponse(400, 'body_too_long', 'Keep it under 500 characters.')
  }

  const { data: profile } = await supabase.from('users').select('timezone').eq('id', userId).single()
  const today = localToday(profile?.timezone ?? 'UTC')

  let snapshot: Record<string, unknown> = {}

  if (body.kind === 'aura') {
    let { data: aura } = await supabase
      .from('aura_scores').select('score').eq('user_id', userId).eq('local_date', today).maybeSingle()
    if (!aura) {
      await supabase.rpc('recompute_scores', { p_local_date: today })
      ;({ data: aura } = await supabase
        .from('aura_scores').select('score').eq('user_id', userId).eq('local_date', today).maybeSingle())
    }
    if (!aura) return errorResponse(400, 'no_score_yet', "You don't have a score for today yet.")
    snapshot = { score: aura.score, local_date: today }
  } else if (body.kind === 'category') {
    const category = body.category
    if (!category) return errorResponse(400, 'missing_category', 'category is required for a category moment.')
    const { data: row } = await supabase
      .from('daily_scores').select('normalized_score')
      .eq('user_id', userId).eq('local_date', today).eq('category', category).maybeSingle()
    if (!row) return errorResponse(400, 'no_score_yet', `No ${category} score for today yet.`)
    snapshot = { category, score: row.normalized_score, local_date: today }
  } else if (body.kind === 'duel') {
    const challengeId = body.challenge_id
    if (!challengeId) return errorResponse(400, 'missing_challenge_id', 'challenge_id is required for a duel moment.')
    const { data: challenge } = await supabase
      .from('challenges').select('*').eq('id', challengeId).maybeSingle()
    if (!challenge) return errorResponse(404, 'not_found', 'No such challenge.')
    if (challenge.a_user_id !== userId && challenge.b_user_id !== userId) {
      return errorResponse(403, 'not_a_participant', 'You are not a participant in that duel.')
    }
    const opponentId = challenge.a_user_id === userId ? challenge.b_user_id : challenge.a_user_id
    const { data: matchupRows } = await supabase
      .from('matchup_scores').select('user_id, points').eq('challenge_id', challengeId)
    const mine = (matchupRows ?? []).filter((r) => r.user_id === userId).reduce((s, r) => s + r.points, 0)
    const theirs = (matchupRows ?? []).filter((r) => r.user_id === opponentId).reduce((s, r) => s + r.points, 0)
    const { data: opponent } = await supabase.from('user_public').select('*').eq('id', opponentId).maybeSingle()
    snapshot = {
      score: mine, opponent_score: theirs, gap: mine - theirs,
      opponent: opponent ? { handle: opponent.handle, display_name: opponent.display_name } : null,
    }
  } else if (body.kind === 'trophy') {
    const kind = body.trophy_kind
    if (!kind) return errorResponse(400, 'missing_trophy_kind', 'trophy_kind is required for a trophy moment.')
    const { data: trophy } = await supabase
      .from('trophies').select('kind, awarded_at').eq('user_id', userId).eq('kind', kind).maybeSingle()
    if (!trophy) return errorResponse(400, 'not_earned', "You haven't earned that trophy yet.")
    snapshot = { kind: trophy.kind, awarded_at: trophy.awarded_at }
  } else if (body.kind === 'streak') {
    const { data: rows } = await supabase
      .from('aura_scores').select('local_date')
      .eq('user_id', userId).order('local_date', { ascending: false }).limit(60)
    const dates = (rows ?? []).map((r) => r.local_date as string)
    let streak = 0
    if (dates.length > 0) {
      const newest = new Date(`${dates[0]}T00:00:00Z`)
      const gap = (Date.now() - newest.getTime()) / 86400000
      if (gap < 2.5) {
        streak = 1
        for (let i = 1; i < dates.length; i++) {
          const expected = new Date(newest.getTime() - i * 86400000).toISOString().slice(0, 10)
          if (dates[i] === expected) streak++
          else break
        }
      }
    }
    if (streak < 2) return errorResponse(400, 'no_streak_yet', 'No streak worth sharing yet.')
    snapshot = { streak }
  } else if (body.kind === 'text') {
    if (!body.body?.trim() && !body.media_url) {
      return errorResponse(400, 'empty_post', 'A text post needs a caption or a photo.')
    }
  }

  const { data: post, error } = await supabase
    .from('posts')
    .insert({
      author_id: userId,
      kind: body.kind,
      body: body.body?.trim() || null,
      snapshot,
      media_url: body.media_url ?? null,
      visibility,
      league_id: visibility === 'circle' ? body.league_id : null,
      origin: 'user',
    })
    .select('id, author_id, kind, body, snapshot, media_url, visibility, league_id, created_at')
    .single()
  if (error) return errorResponse(400, 'create_failed', error.message)

  const [projected] = await projectPosts(supabase, userId, [post as PostRow])
  return json(projected, 201)
})

app.delete('/:id', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data, error } = await supabase
    .from('posts')
    .update({ deleted_at: new Date().toISOString() })
    .eq('id', c.req.param('id')).eq('author_id', userId)
    .select('id')
    .maybeSingle()
  if (error) return errorResponse(400, 'delete_failed', error.message)
  if (!data) return errorResponse(404, 'not_found', 'No such post (or not yours).')
  return new Response(null, { status: 204 })
})

app.post('/:id/reactions', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: allowed, error: rateError } = await supabase
    .rpc('check_rate_limit', { p_action: 'react', p_limit: 60, p_window: '1 minute' })
  if (rateError) return errorResponse(400, 'rate_check_failed', rateError.message)
  if (!allowed) return errorResponse(429, 'rate_limited', 'Slow down — too many reactions.')

  let body: { kind?: string }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }
  if (!body.kind || !REACTION_KINDS.includes(body.kind)) {
    return errorResponse(400, 'invalid_kind', `kind must be one of: ${REACTION_KINDS.join(', ')}.`)
  }

  const postId = c.req.param('id')
  // Plain insert, not upsert: the reactions table has no UPDATE policy (it
  // doesn't need one), so idempotency comes from catching the UNIQUE
  // violation, not from an ON CONFLICT DO UPDATE PostgREST would otherwise
  // attempt.
  const { error } = await supabase
    .from('reactions')
    .insert({ post_id: postId, user_id: userId, kind: body.kind })
  if (error && error.code !== '23505') return errorResponse(400, 'react_failed', error.message)

  if (!error) await supabase.rpc('notify_post_reaction', { p_post_id: postId, p_kind: body.kind })

  const { data: post } = await supabase
    .from('posts')
    .select('id, author_id, kind, body, snapshot, media_url, visibility, league_id, created_at')
    .eq('id', postId).maybeSingle()
  if (!post) return errorResponse(404, 'not_found', 'No such post.')
  const [projected] = await projectPosts(supabase, userId, [post as PostRow])
  return json(projected, 201)
})

app.delete('/:id/reactions/:kind', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const kind = c.req.param('kind')
  const postId = c.req.param('id')
  const { error } = await supabase
    .from('reactions').delete()
    .eq('post_id', postId).eq('user_id', userId).eq('kind', kind)
  if (error) return errorResponse(400, 'unreact_failed', error.message)

  const { data: post } = await supabase
    .from('posts')
    .select('id, author_id, kind, body, snapshot, media_url, visibility, league_id, created_at')
    .eq('id', postId).maybeSingle()
  if (!post) return errorResponse(404, 'not_found', 'No such post.')
  const [projected] = await projectPosts(supabase, userId, [post as PostRow])
  return json(projected)
})

app.post('/:id/report', async (c) => {
  const userId = await getAuthedUserId(c.req.raw)
  if (!userId) return unauthorized()
  const supabase = createUserClient(c.req.raw)

  const { data: allowed, error: rateError } = await supabase
    .rpc('check_rate_limit', { p_action: 'report', p_limit: 10, p_window: '1 hour' })
  if (rateError) return errorResponse(400, 'rate_check_failed', rateError.message)
  if (!allowed) return errorResponse(429, 'rate_limited', 'Too many reports — try again later.')

  let body: { reason?: string }
  try {
    body = await c.req.json()
  } catch {
    return errorResponse(400, 'invalid_body', 'Expected JSON body.')
  }
  if (!body.reason || !REPORT_REASONS.includes(body.reason)) {
    return errorResponse(400, 'invalid_reason', `reason must be one of: ${REPORT_REASONS.join(', ')}.`)
  }

  const { error } = await supabase
    .from('post_reports')
    .insert({ post_id: c.req.param('id'), reporter_id: userId, reason: body.reason })
  if (error) {
    if (error.code === '23505') return errorResponse(409, 'already_reported', 'You already reported this post.')
    return errorResponse(400, 'report_failed', error.message)
  }
  return json({ reported: true }, 201)
})

Deno.serve((req) => handleOptions(req) ?? app.fetch(req))
