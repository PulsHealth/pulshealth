"use server";

import { revalidatePath } from "next/cache";

import type { Result } from "@/app/business/actions";
import { currentAdmin } from "@/lib/accounts/admin";
import { APPROVAL_INVITE_DAYS, reinvite } from "@/lib/accounts/signups";
import { approve, decline, setBilling, updateOrganization } from "@/lib/business/admin";
import { requireBusiness } from "@/lib/business/config";
import { sendBusinessApproval } from "@/lib/business/mail";
import { stripeConfig } from "@/lib/business/stripe";
import { isUuid } from "@/lib/uuid";

// The administrator's decisions about businesses. The database checks the
// administrator's session again in every step (036_business.sql). An invite
// that could not be emailed comes back here once, to pass on by hand.

async function decide(form: FormData, work: (admin: NonNullable<Awaited<ReturnType<typeof currentAdmin>>>, id: string) => Promise<Result>): Promise<Result> {
  const admin = await currentAdmin();
  if (!admin) return { ok: false, error: "Only an administrator can do that." };
  const id = String(form.get("id") ?? "");
  if (!isUuid(id)) return { ok: false, error: "That is no longer here." };
  try {
    const result = await work(admin, id);
    revalidatePath("/admin/businesses");
    return result;
  } catch (e) {
    const code = (e as { code?: string }).code;
    if (code === "23505") return { ok: false, error: "That account already runs a business." };
    if (code === "P0002") return { ok: false, error: "That was already decided." };
    if (code === "42501") return { ok: false, error: "That account is disabled or is the demo, so it cannot run a business." };
    if (code === "55000") return { ok: false, error: "Cancel its subscription in Stripe first." };
    if (code === "23514") return { ok: false, error: "Enter a name of up to 80 characters and pick a plan." };
    console.error("[puls-web] business decision failed:", e instanceof Error ? e.message : e);
    return { ok: false, error: "That did not work; see the server log." };
  }
}
const value = (form: FormData, name: string) => String(form.get(name) ?? "").trim();

/** Only while payments are on; a form without the choice keeps everything free. */
const paysOf = (form: FormData): boolean => stripeConfig() !== null && value(form, "billing") === "paid";

async function deliver(email: string, name: string, token: string | null, pays: boolean): Promise<Result> {
  if (await sendBusinessApproval(email, name, token, APPROVAL_INVITE_DAYS, pays)) return { ok: true, message: `Approved. It was emailed to ${email}.` };
  return token
    ? { ok: true, message: `The email could not be sent. Send ${email} this link; it works once.`, value: `${requireBusiness().base}/invite/${token}` }
    : { ok: true, message: `Approved. ${email} already has an account and can open ${requireBusiness().base}/business/home.` };
}

export async function approveBusiness(_: Result, form: FormData): Promise<Result> {
  return decide(form, async (admin, id) => {
    const name = value(form, "name");
    const done = await approve(admin.id, admin.accountId, id, name, value(form, "plan"), paysOf(form) ? "paid" : "free");
    return deliver(done.email, name, done.inviteToken, paysOf(form));
  });
}
export async function declineBusiness(_: Result, form: FormData): Promise<Result> {
  return decide(form, async (admin, id) => {
    await decline(admin.id, id);
    return { ok: true };
  });
}
export async function reinviteBusiness(_: Result, form: FormData): Promise<Result> {
  return decide(form, async (admin, id) => {
    const again = await reinvite(admin.accountId, id);
    return again ? deliver(again.email, value(form, "name"), again.inviteToken, value(form, "billing") === "paid") : { ok: false, error: "They already have an account." };
  });
}
/** Name, plan, and whether it is ending: in 30 days, or not after all. */
export async function changeBusiness(_: Result, form: FormData): Promise<Result> {
  return decide(form, async (admin, id) => {
    const ends = value(form, "ends");
    const endsAt = ends === "in30" ? Date.now() + 30 * 86_400_000 : ends === "" || ends === "never" ? null : Number(ends);
    if (endsAt !== null && !Number.isFinite(endsAt)) return { ok: false, error: "That did not work; reload the page." };
    await updateOrganization(admin.id, id, value(form, "name"), value(form, "plan"), endsAt);
    // After the rest: this sets the end date that follows from it.
    if (stripeConfig() && value(form, "billing")) await setBilling(admin.id, id, paysOf(form) ? "paid" : "free");
    return { ok: true, message: "Saved" };
  });
}
