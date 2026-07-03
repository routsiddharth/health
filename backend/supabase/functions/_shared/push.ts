// Push delivery behind an interface (same shape as MealAnalyzer in §11) —
// swap NoopPushSender for a real APNs-backed one once there's a signing
// team. Until then, the endpoints/tokens/trigger logic are all real; nothing
// is actually dispatched.
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'

export interface PushNotification {
  userId: string
  title: string
  body: string
  deepLink: Record<string, unknown>
}

export interface PushSender {
  send(notification: PushNotification): Promise<void>
}

export class NoopPushSender implements PushSender {
  async send(notification: PushNotification): Promise<void> {
    console.log('[push:noop]', JSON.stringify(notification))
  }
}

export const pushSender: PushSender = new NoopPushSender()

// Drains this user's unsent push_outbox rows (written by definer functions
// like settle_due_challenges/recompute_scores) through the sender. Called
// with the ADMIN client — push_outbox has no authenticated-role grant at all
// (§ B6 migration), since a notification isn't the caller's own RLS-scoped
// data the way health_events is.
export async function drainPushOutbox(admin: SupabaseClient, userId: string): Promise<void> {
  const { data: rows, error } = await admin
    .from('push_outbox')
    .select('id, title, body, deep_link')
    .eq('user_id', userId)
    .is('sent_at', null)
  if (error || !rows || rows.length === 0) return

  for (const row of rows) {
    await pushSender.send({
      userId,
      title: row.title,
      body: row.body,
      deepLink: row.deep_link ?? {},
    })
  }

  await admin
    .from('push_outbox')
    .update({ sent_at: new Date().toISOString() })
    .in('id', rows.map((r) => r.id))
}
