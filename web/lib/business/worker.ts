// The one background job: notices phones that went quiet, closes collections
// whose end date passed, emails a business about people who need help, delivers
// webhooks, and asks Stripe once a day about each plan that is paid for. Started once per server
// (instrumentation.ts). Two servers running it are harmless: each delivery is
// claimed before it is sent. Server-only.

import { sendMail } from "../email";
import { checkBilling } from "./billing";
import { closeCollection, coverage, hasEnded, readOrg } from "./collections";
import { requireBusiness } from "./config";
import { inOrg, lookup } from "./db";
import { sendHelpAlert } from "./mail";
import { refreshStatus } from "./members";
import { failureReason, send } from "./outbound";
import { NEEDS_HELP, QUIET_DAYS } from "./status";
import { signWebhook, webhookSecret } from "./tokens";

const TICK_MS = 15_000;
/** Minutes to wait after each failed try; after the last, it is given up. */
export const RETRY_MINUTES = [1, 5, 30, 120, 720, 1440];
const BATCH = 50;

export async function runOnce(): Promise<void> {
  await checkBilling().catch((e: unknown) => log("payments", e));
  const due = await lookup<{ due_organizations: string }>("SELECT due_organizations(make_interval(days => $1))", [QUIET_DAYS]);
  for (const { due_organizations: orgId } of due) {
    // One business's trouble must not stop the next one's.
    await sweep(orgId).catch((e: unknown) => log("sweep", e));
    await alert(orgId).catch((e: unknown) => log("alert", e));
    await deliver(orgId).catch((e: unknown) => log("deliveries", e));
  }
}
const log = (what: string, e: unknown) => console.error(`[puls-web] business ${what} failed:`, e instanceof Error ? e.message : e);

async function sweep(orgId: string): Promise<void> {
  await inOrg(orgId, async (q) => {
    const ended = await q<{ public_id: string }>("SELECT public_id FROM collections WHERE status = 'open' AND ends_at <= now()");
    for (const c of ended) await closeCollection(q, c.public_id);
    const quiet = await q<{ id: string }>(
      `SELECT m.id FROM members m JOIN collections c ON c.id = m.collection_id
        WHERE m.state = 'joined' AND m.first_data_at IS NOT NULL AND m.status <> 'quiet' AND m.last_checkin_at < now() - make_interval(days => $1)
        ORDER BY m.id LIMIT 500 FOR UPDATE OF m SKIP LOCKED`,
      [QUIET_DAYS],
    );
    for (const m of quiet) await refreshStatus(q, orgId, m.id);
  });
}

/** The business's email about people who need help: at most one a day, only when somebody newly does. */
async function alert(orgId: string): Promise<void> {
  const claimed = await inOrg(orgId, async (q) => {
    const [org] = await q<{ contact_email: string }>(
      `UPDATE organizations o SET alerted_at = now() FROM (SELECT id, alerted_at FROM organizations FOR UPDATE) b
        WHERE o.id = b.id AND o.alerts AND b.alerted_at < now() - interval '1 day' AND (o.ends_at IS NULL OR o.ends_at > now())
          AND EXISTS (SELECT 1 FROM members m JOIN collections c ON c.id = m.collection_id AND c.status = 'open' WHERE m.status = ANY($1) AND m.status_since > b.alerted_at)
        RETURNING o.contact_email`,
      [["asked", ...NEEDS_HELP]],
    );
    if (!org) return null;
    const [{ n, asked }] = await q<{ n: string; asked: string }>("SELECT count(*) FILTER (WHERE m.status = ANY($1)) AS n, count(*) FILTER (WHERE m.status = 'asked') AS asked FROM members m JOIN collections c ON c.id = m.collection_id AND c.status = 'open'", [NEEDS_HELP]);
    return { to: org.contact_email, people: Number(n), asked: Number(asked) };
  });
  if (claimed) await sendHelpAlert(claimed.to, claimed.people, claimed.asked);
}

async function deliver(orgId: string): Promise<void> {
  const config = requireBusiness();
  // Claimed for two minutes: long enough for the batch, short enough that a
  // crash only delays it.
  const batch = await inOrg(orgId, (q) =>
    q<{ id: string; webhook_id: string; url: string; payload: unknown; attempts: number }>(
      `WITH due AS (SELECT id FROM deliveries WHERE next_at <= now() ORDER BY created_at LIMIT $1 FOR UPDATE SKIP LOCKED)
       UPDATE deliveries d SET next_at = now() + interval '2 minutes', attempts = d.attempts + 1 FROM due, webhooks w
        WHERE d.id = due.id AND w.id = d.webhook_id RETURNING d.id, d.webhook_id, w.url, d.payload, d.attempts`,
      [BATCH],
    ),
  );
  await Promise.all(
    batch.map(async (d) => {
      const body = JSON.stringify(d.payload);
      let ok = false;
      let result: string;
      try {
        const { status } = await send(d.url, {
          method: "POST",
          headers: { "Content-Type": "application/json", "Puls-Signature": signWebhook(webhookSecret(config.secret, d.webhook_id), body, Date.now()) },
          body,
          allowPrivate: config.allowPrivate,
        });
        ok = status >= 200 && status < 300;
        result = ok ? "Delivered" : `Answered ${status}`;
      } catch (e) {
        result = failureReason(e);
      }
      const wait = ok ? undefined : RETRY_MINUTES[d.attempts - 1];
      await inOrg(orgId, (q) =>
        q(
          `UPDATE deliveries SET last_result = $2, delivered_at = CASE WHEN $3 THEN now() END,
                  next_at = CASE WHEN $4::int IS NULL THEN NULL ELSE now() + make_interval(mins => $4) END WHERE id = $1`,
          [d.id, result, ok, wait ?? null],
        ),
      );
    }),
  );
}

/** Tells a business when it nears the people its plan covers, and again when it is full. Once each. */
export async function noticePeople(orgId: string): Promise<void> {
  const config = requireBusiness();
  const notice = await inOrg(orgId, async (q) => {
    const org = await readOrg(q);
    if (!org || hasEnded(org)) return null;
    const { people, limit } = await coverage(q, org.plan);
    if (limit === null) return null;
    const near = Math.floor(limit * 0.8);
    const mark = people >= limit ? limit : people >= near ? near : 0;
    const changed = mark > 0 && (await q("UPDATE organizations SET notified_at_people = $1 WHERE notified_at_people < $1 RETURNING id", [mark])).length > 0;
    return changed ? { to: org.contactEmail, people, limit, full: mark === limit } : null;
  });
  if (!notice) return;
  await sendMail({
    to: notice.to,
    subject: `PulsHealth: ${notice.people} people have joined`,
    text: [
      notice.full
        ? `${notice.people} people have joined, and your plan covers ${notice.limit}. Anyone else can still join, within their own plan's limits.`
        : `${notice.people} people have joined. Your plan covers ${notice.limit}; after that people can still join, within their own plan's limits.`,
      "",
      `${config.base}/business/settings/plan`,
    ].join("\n"),
  });
}

const shared = globalThis as typeof globalThis & { __pulsBusinessWorker?: NodeJS.Timeout };

export function startWorker(): void {
  if (shared.__pulsBusinessWorker) return;
  let running = false;
  shared.__pulsBusinessWorker = setInterval(async () => {
    if (running) return;
    running = true;
    try {
      await runOnce();
    } catch (e) {
      log("worker", e);
    } finally {
      running = false;
    }
  }, TICK_MS);
  shared.__pulsBusinessWorker.unref();
}
