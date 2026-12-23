// The administrator's side: the business waitlist, and the businesses.
// Everything runs in the database's own functions, which check the
// administrator's session again (036_business.sql). Server-only.

import { newToken, tokenHash } from "../accounts/session";
import { APPROVAL_INVITE_DAYS } from "../accounts/signups";
import { query, transaction } from "../db";
import type { Plan } from "./plans";

/** The form no longer offers `up_to_15`; earlier entries have it. */
export const PEOPLE_LABELS = { up_to_10: "Up to 10", up_to_15: "Up to 15", up_to_50: "Up to 50", "51_to_1000": "51 to 1,000", more: "More", not_sure: "Not sure" } as const;
export type People = keyof typeof PEOPLE_LABELS;

export interface WaitlistEntry {
  id: string;
  email: string;
  name: string;
  people: People;
  note: string;
  createdAt: number;
}
export async function waitlist(session: Buffer): Promise<WaitlistEntry[]> {
  const rows = await query<{ id: string; email: string; name: string; people: People; note: string; created_at: Date }>("SELECT * FROM business.admin_waitlist($1)", [session]);
  return rows.map((r) => ({ id: r.id, email: r.email, name: r.name, people: r.people, note: r.note, createdAt: r.created_at.getTime() }));
}

export interface AdminOrg {
  id: string;
  name: string;
  plan: Plan;
  email: string;
  endsAt: number | null;
  createdAt: number;
  signed: boolean;
  /** Set while the person has not used their invite. */
  waitingUser: string | null;
  people: number;
  lastSentAt: number | null;
  /** Whether it uses its plan free or pays, and what Stripe last said. */
  billing: "free" | "paid";
  customer: { id: string; live: boolean; status: string | null; failed: boolean } | null;
}
export async function organizations(session: Buffer): Promise<AdminOrg[]> {
  const [rows, paying] = await Promise.all([
    query<Record<string, unknown>>("SELECT * FROM business.admin_organizations($1)", [session]),
    query<{ org_id: string; billing: AdminOrg["billing"]; customer_id: string | null; live: boolean; status: string | null; failed_at: Date | null }>("SELECT * FROM business.admin_billing($1)", [session]),
  ]);
  const byOrg = new Map(paying.map((p) => [p.org_id, p]));
  const billing = (id: string): Pick<AdminOrg, "billing" | "customer"> => {
    const p = byOrg.get(id);
    return { billing: p?.billing ?? "free", customer: p?.customer_id ? { id: p.customer_id, live: p.live, status: p.status, failed: p.failed_at !== null } : null };
  };
  return rows.map((r) => ({
    ...billing(r.id as string),
    id: r.id as string, name: r.name as string, plan: r.plan as AdminOrg["plan"], email: r.email as string,
    endsAt: (r.ends_at as Date | null)?.getTime() ?? null, createdAt: (r.created_at as Date).getTime(), signed: r.signed as boolean,
    waitingUser: r.waiting_user as string | null, people: Number(r.people), lastSentAt: (r.last_sent_at as Date | null)?.getTime() ?? null,
  }));
}

/** 'created' | 'exists' | 'full': the form says the same in every case. */
export async function joinWaitlist(e: { email: string; name: string; people: People; note: string }): Promise<string> {
  const [row] = await query<{ outcome: string }>("SELECT business.join_waitlist($1, $2, $3, $4) AS outcome", [e.email, e.name, e.people, e.note]);
  return row.outcome;
}

/** Approves one; `inviteToken` is null for someone who already signs in here. */
export async function approve(session: Buffer, adminAccountId: string, id: string, name: string, plan: string, billing: "free" | "paid" = "free"): Promise<{ email: string; inviteToken: string | null }> {
  return transaction(async (q) => {
    const [r] = await q<{ user_id: string; email: string; has_account: boolean }>("SELECT * FROM business.approve($1, $2::uuid, $3, $4, $5)", [session, id, name, plan, billing]);
    if (r.has_account) return { email: r.email, inviteToken: null };
    const inviteToken = newToken();
    await q(
      `INSERT INTO auth.invites (token_hash, user_id, email, created_by, expires_at) VALUES ($1, $2::uuid, $3, $4::uuid, now() + make_interval(days => $5))`,
      [tokenHash(inviteToken), r.user_id, r.email, adminAccountId, APPROVAL_INVITE_DAYS],
    );
    return { email: r.email, inviteToken };
  });
}

export async function decline(session: Buffer, id: string): Promise<void> {
  await query("SELECT business.decline($1, ARRAY[$2::uuid])", [session, id]);
}
export async function updateOrganization(session: Buffer, id: string, name: string, plan: string, endsAt: number | null): Promise<void> {
  await query("SELECT business.admin_update($1, $2::uuid, $3, $4, $5)", [session, id, name, plan, endsAt === null ? null : new Date(endsAt)]);
}
export async function setBilling(session: Buffer, id: string, billing: "free" | "paid"): Promise<void> {
  await query("SELECT business.set_billing($1, $2::uuid, $3)", [session, id, billing]);
}
