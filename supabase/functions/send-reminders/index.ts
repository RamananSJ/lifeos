// Sends due reminders and morning summaries as web push notifications.
// Called every minute by supabase/cron.sql. Turn "Verify JWT" off: it checks its own secret.
import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3";

const env = (name: string) => {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`Missing secret ${name}`);
  return value;
};

const db = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
webpush.setVapidDetails(env("VAPID_SUBJECT"), env("VAPID_PUBLIC_KEY"), env("VAPID_PRIVATE_KEY"));

type Message = { title: string; body: string; type: string; id: string | null; at: string };

/** Returns true if at least one device accepted the message. */
async function push(userId: string, message: Message): Promise<boolean> {
  const { data: devices, error } = await db.from("push_subscriptions").select().eq("user_id", userId);
  if (error) throw error;
  const results = await Promise.all((devices ?? []).map(async (d) => {
    try {
      await webpush.sendNotification(
        { endpoint: d.endpoint, keys: { p256dh: d.p256dh, auth: d.auth } },
        JSON.stringify(message),
        { TTL: 86400, urgency: "high" },
      );
      return true;
    } catch (e) {
      const status = (e as { statusCode?: number }).statusCode;
      // The browser dropped this subscription, so stop using it.
      if (status === 404 || status === 410) {
        await db.from("push_subscriptions").delete().eq("endpoint", d.endpoint);
      } else {
        console.error("push failed", status);
      }
      return false;
    }
  }));
  return results.some(Boolean);
}

function localNow(timezone: string) {
  const parts = Object.fromEntries(
    new Intl.DateTimeFormat("en-CA", {
      timeZone: timezone, year: "numeric", month: "2-digit", day: "2-digit",
      hour: "2-digit", minute: "2-digit", hourCycle: "h23",
    }).formatToParts(new Date()).map((p) => [p.type, p.value]),
  );
  return { date: `${parts.year}-${parts.month}-${parts.day}`, minute: +parts.hour * 60 + +parts.minute };
}

async function sendReminders() {
  const { data: due, error } = await db.from("reminder_queue").select()
    .is("sent_at", null).is("deleted_at", null)
    .lte("remind_at", new Date().toISOString()).order("remind_at").limit(100);
  if (error) throw error;
  if (!due?.length) return 0;

  const { data: profiles } = await db.from("profiles").select("user_id, privacy_mode")
    .in("user_id", [...new Set(due.map((r) => r.user_id))]);
  const isPrivate = new Map((profiles ?? []).map((p) => [p.user_id, p.privacy_mode]));

  let sent = 0;
  for (const r of due) {
    // Claim the row first so overlapping runs cannot send it twice.
    const { data: claimed } = await db.from("reminder_queue")
      .update({ sent_at: new Date().toISOString() }).eq("id", r.id).is("sent_at", null).select("id");
    if (!claimed?.length) continue;
    const hide = isPrivate.get(r.user_id);
    const ok = await push(r.user_id, {
      title: hide ? "LifeOS reminder" : r.title,
      body: hide ? "Open LifeOS to see it" : r.body,
      type: r.parent_type, id: r.parent_id, at: r.remind_at,
    });
    if (ok) sent++;
  }
  return sent;
}

async function sendSummaries() {
  const { data: profiles, error } = await db.from("profiles").select().eq("summary_enabled", true);
  if (error) throw error;
  let sent = 0;
  for (const p of profiles ?? []) {
    const now = localNow(p.timezone);
    // A two-hour window covers short outages without sending a morning summary at night.
    if (p.last_summary_on === now.date || now.minute < p.summary_minute || now.minute > p.summary_minute + 120) continue;
    const { data: claimed } = await db.from("profiles").update({ last_summary_on: now.date })
      .eq("user_id", p.user_id).or(`last_summary_on.is.null,last_summary_on.lt.${now.date}`).select("user_id");
    if (!claimed?.length) continue;

    const next3 = [0, 1, 2].map((n) => new Date(Date.parse(now.date) + n * 86400000).toISOString().slice(0, 10));
    const [tasks, money, meals] = await Promise.all([
      db.from("tasks").select("due_on").eq("user_id", p.user_id).is("deleted_at", null)
        .in("status", ["not_started", "in_progress"]).lte("due_on", now.date),
      db.from("commitments").select("id, amount, due_on, payments(amount, reversed_at, deleted_at)")
        .eq("user_id", p.user_id).eq("direction", "pay").is("deleted_at", null).is("closed_as", null)
        .lte("due_on", now.date),
      db.from("meal_plans").select("on_date").eq("user_id", p.user_id).is("deleted_at", null).in("on_date", next3),
    ]);
    // Null when the query fails, so an error is not reported as unplanned meals.
    const unplanned = meals.data ? next3.filter((d) => !meals.data.some((m) => m.on_date === d)).length : 0;
    const today = (tasks.data ?? []).filter((t) => t.due_on === now.date).length;
    const overdue = (tasks.data ?? []).length - today;
    const unpaid = (money.data ?? []).filter((c) =>
      c.amount > c.payments.filter((x) => !x.reversed_at && !x.deleted_at).reduce((s, x) => s + x.amount, 0)
    ).length;
    const count = (n: number, one: string, many: string) => (n ? `${n} ${n === 1 ? one : many}` : "");
    const body = [
      count(today, "task today", "tasks today"),
      count(overdue, "overdue task", "overdue tasks"),
      count(unpaid, "payment due", "payments due"),
      count(unplanned, "day of meals to plan", "days of meals to plan"),
    ].filter(Boolean).join(", ");
    if (body && await push(p.user_id, { title: "Good morning", body, type: "today", id: null, at: new Date().toISOString() })) sent++;
  }
  return sent;
}

Deno.serve(async (req) => {
  if (req.headers.get("x-cron-secret") !== env("CRON_SECRET")) return new Response("Forbidden", { status: 403 });
  try {
    return Response.json({ reminders: await sendReminders(), summaries: await sendSummaries() });
  } catch (e) {
    console.error(e);
    return new Response("Failed", { status: 500 });
  }
});
