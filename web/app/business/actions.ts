"use server";

import { randomInt } from "node:crypto";
import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";

import { normalizeEmail } from "@/lib/accounts/store";
import type { QueryFn } from "@/lib/db";
import { isUuid } from "@/lib/uuid";
import {
  cleanLabel, cleanRef, closeCollection, collectionById, createCollection, createGroupLink, createInvites, findCollection, hasEnded, hasNotice, linkFor,
  replaceInvite, revokeInvite, setApprove, setListed, setReminders, testServer, updateCollection, type CollectionInput, type Collection, type Listed,
} from "@/lib/business/collections";
import { openPortal, startCheckout } from "@/lib/business/billing";
import { requireBusiness } from "@/lib/business/config";
import { inOrg } from "@/lib/business/db";
import { InvalidInput, type More, NOTICE_MAX } from "@/lib/business/definition";
import { askForMore, deleteMessage, parseSurvey, remindSurvey, sendMessage, startSurvey, stopSurvey, type SurveyInput, withdrawRequest } from "@/lib/business/inbox";
import { sendSignCode, sendSignedCopy } from "@/lib/business/mail";
import { changeMember, memberById } from "@/lib/business/members";
import { failureReason, parseServerUrl, send } from "@/lib/business/outbound";
import { isPlan } from "@/lib/business/plans";
import { parseReminders, type Reminders } from "@/lib/business/reminders";
import { currentStaff, type Staff } from "@/lib/business/staff";
import { BOXES, TERMS_VERSION } from "@/lib/business/terms";
import { inviteTeammate, removeTeammate, TEAMMATE_INVITE_DAYS } from "@/lib/business/team";
import { newApiKey, sha256, signWebhook, webhookSecret } from "@/lib/business/tokens";

// Everything the business pages change. Each action finds the signed-in
// person's business again, and the database shows it only that business's
// rows (lib/business/db.ts). A refusal comes back as a sentence to show.

export type Result = { ok: true; message?: string; value?: string } | { ok: false; error: string } | null;
type Work = (q: QueryFn, staff: Staff) => Promise<{ message?: string; value?: string } | void>;

async function act(work: Work): Promise<Result> {
  const staff = await currentStaff().catch(() => null);
  if (!staff) return { ok: false, error: "Sign in again to do that." };
  if (hasEnded(staff.org)) return { ok: false, error: "This plan has ended." };
  try {
    const done = await inOrg(staff.org.id, (q) => work(q, staff));
    revalidatePath("/business", "layout");
    return { ok: true, ...(done ?? {}) };
  } catch (e) {
    return refuse(e);
  }
}
function refuse(e: unknown): Result {
  if (e instanceof InvalidInput) return { ok: false, error: e.message };
  console.error("[puls-web] business action failed:", e instanceof Error ? e.message : e);
  return { ok: false, error: "That did not work. Try again in a moment." };
}
const text = (form: FormData, name: string): string => {
  const v = form.get(name);
  return typeof v === "string" ? v : "";
};
async function collectionOf(q: QueryFn, form: FormData): Promise<Collection> {
  const c = await findCollection(q, text(form, "collection"));
  if (!c) throw new InvalidInput("That collection no longer exists.");
  return c;
}
function httpsLink(value: string): string {
  let url: URL;
  try {
    url = new URL(value.trim());
  } catch {
    throw new InvalidInput("Enter the full address of your privacy notice, starting with https://.");
  }
  if (url.protocol !== "https:" || url.username || url.password || url.href.length > 500) throw new InvalidInput("Enter the full address of your privacy notice, starting with https://.");
  return url.href;
}

/** The privacy notice, as a link or as its text, and the consent text. */
async function saveNotice(q: QueryFn, form: FormData): Promise<void> {
  const consent = text(form, "consent").trim();
  if (consent.length > 5000) throw new InvalidInput("Keep your consent text under 5,000 characters.");
  let url: string | null = null;
  let words: string | null = null;
  if (text(form, "notice") === "text") {
    words = text(form, "noticeText").replaceAll("\r\n", "\n").replaceAll("\0", "").trim();
    if (!words) throw new InvalidInput("Add the text of your privacy notice.");
    if (words.length > NOTICE_MAX) throw new InvalidInput("Keep your privacy notice under 50,000 characters.");
  } else {
    url = httpsLink(text(form, "privacy"));
  }
  await q("UPDATE organizations SET privacy_url = $1, privacy_text = $2, consent_text = $3", [url, words, consent]);
}

// ── the agreement ──────────────────────────────────────────────────────────

const CODE_MINUTES = 15;
const CODE_TRIES = 5;

export async function startSigning(_: Result, form: FormData): Promise<Result> {
  let mailTo = "";
  let code = "";
  const result = await act(async (q, { org }) => {
    if (!BOXES.every((b) => form.get(b.name) === "yes")) throw new InvalidInput("Tick both boxes to continue.");
    const name = cleanLabel(text(form, "name"));
    if (!name) throw new InvalidInput("Enter your name.");
    await saveNotice(q, form);
    code = await newCode(q, org.id, name);
    mailTo = org.contactEmail;
  });
  if (!result?.ok) return result;
  if (!(await sendSignCode(mailTo, code))) return { ok: false, error: "The email could not be sent. Try again in a moment." };
  redirect("/business/agreement/sign");
}

async function newCode(q: QueryFn, orgId: string, name: string): Promise<string> {
  const recent = await q("SELECT 1 FROM sign_codes WHERE sent_at > now() - interval '30 seconds'");
  if (recent.length > 0) throw new InvalidInput("We just sent a code. Wait half a minute before asking for another.");
  const code = String(randomInt(1_000_000)).padStart(6, "0");
  await q(
    `INSERT INTO sign_codes (org_id, code_hash, version, expires_at, name) VALUES ($1, $2, $3, now() + make_interval(mins => $4), $5)
     ON CONFLICT (org_id) DO UPDATE SET code_hash = EXCLUDED.code_hash, version = EXCLUDED.version, attempts = 0, sent_at = now(), expires_at = EXCLUDED.expires_at, name = EXCLUDED.name`,
    [orgId, sha256(`${orgId}:${code}`), TERMS_VERSION, CODE_MINUTES, name],
  );
  return code;
}

export async function resendCode(): Promise<Result> {
  let mailTo = "";
  let code = "";
  const result = await act(async (q, { org }) => {
    const [asked] = await q<{ name: string }>("SELECT name FROM sign_codes");
    if (!asked?.name || !hasNotice(org)) throw new InvalidInput("Go back to the agreement first.");
    code = await newCode(q, org.id, asked.name);
    mailTo = org.contactEmail;
  });
  if (!result?.ok) return result;
  return (await sendSignCode(mailTo, code)) ? { ok: true, message: "Sent" } : { ok: false, error: "The email could not be sent. Try again in a moment." };
}

export async function sign(_: Result, form: FormData): Promise<Result> {
  let wrong = "";
  let signed: Parameters<typeof sendSignedCopy>[0] | null = null;
  const result = await act(async (q, { org }) => {
    // Counted before it is compared, and kept even when it is wrong: so this
    // reports the mistake after the transaction instead of undoing it.
    const [row] = await q<{ code_hash: Buffer; version: string; attempts: number; name: string }>("UPDATE sign_codes SET attempts = attempts + 1 WHERE expires_at > now() RETURNING code_hash, version, attempts, name");
    if (!row?.name || row.attempts > CODE_TRIES || row.version !== TERMS_VERSION) {
      wrong = "That code no longer works. Send a new one.";
    } else if (!row.code_hash.equals(sha256(`${org.id}:${text(form, "code").trim()}`))) {
      wrong = "That is not the code we sent.";
    } else {
      await q("INSERT INTO agreements (org_id, name, email, version) VALUES ($1, $2, $3, $4)", [org.id, row.name, org.contactEmail, row.version]);
      signed = { to: org.contactEmail, business: org.name, name: row.name, at: new Date() };
      await q("DELETE FROM sign_codes");
    }
  });
  if (!result?.ok) return result;
  if (wrong) return { ok: false, error: wrong };
  // The signature stands without it, and the same text is on the public pages.
  if (signed) await sendSignedCopy(signed).catch(() => false);
  redirect("/business/home");
}

// ── collections ────────────────────────────────────────────────────────────

export async function saveCollection(publicId: string | null, input: CollectionInput): Promise<Result> {
  let created = "";
  const result = await act(async (q, { org }) => {
    if (publicId) await updateCollection(q, org, publicId, input);
    else created = (await createCollection(q, org, input)).publicId;
    return { message: "Saved" };
  });
  if (result?.ok && created) redirect(`/business/c/${created}/collected`);
  return result;
}

export async function saveReminders(publicId: string, input: Reminders | null): Promise<Result> {
  return act(async (q) => {
    const c = await findCollection(q, publicId);
    if (!c) throw new InvalidInput("That collection no longer exists.");
    await setReminders(q, c, parseReminders(input));
    return { message: "Saved" };
  });
}

export async function endCollection(_: Result, form: FormData): Promise<Result> {
  return act(async (q) => closeCollection(q, (await collectionOf(q, form)).publicId));
}

export async function testConnection(_: Result, form: FormData): Promise<Result> {
  let c: Collection | undefined;
  const found = await act(async (q) => void (c = await collectionOf(q, form)));
  if (!found?.ok || !c) return found;
  // Outside the transaction: a slow server must not hold a connection.
  const tested = await testServer(requireBusiness(), c);
  const { id } = c;
  const saved = await act((q) => q("UPDATE collections SET server_checked_at = now(), server_result = $2 WHERE id = $1", [id, tested.ok ? "ok" : tested.message]).then(() => undefined));
  if (!saved?.ok) return saved;
  return tested.ok ? { ok: true, message: tested.message } : { ok: false, error: tested.message };
}

export async function replaceServerKey(_: Result, form: FormData): Promise<Result> {
  return act(async (q) => {
    await q("UPDATE collections SET key_version = key_version + 1, server_checked_at = NULL, server_result = NULL WHERE id = $1", [(await collectionOf(q, form)).id]);
  });
}

// ── invitations ────────────────────────────────────────────────────────────

export async function invitePerson(_: Result, form: FormData): Promise<Result> {
  return act(async (q, { org }) => {
    const label = cleanLabel(text(form, "label"));
    const ref = cleanRef(text(form, "ref"));
    if (!label && !ref) throw new InvalidInput("Enter a name or an ID.");
    const [invite] = await createInvites(q, org, await collectionOf(q, form), [{ label, ref }]);
    return { value: invite.url };
  });
}

/** One person a line: a name, and after a comma or a tab your ID for them. In a collection of codes, just the code. */
export async function inviteList(_: Result, form: FormData): Promise<Result> {
  return act(async (q, { org }) => {
    const c = await collectionOf(q, form);
    const codes = c.definition.known === "code";
    const entries = text(form, "list").split(/\r?\n/).map((l) => l.trim()).filter(Boolean).map((l) => {
      if (codes) return { label: "", ref: cleanRef(l) };
      const at = l.search(/[,;\t](?!.*[,;\t])/);
      return at < 0 ? { label: cleanLabel(l), ref: null } : { label: cleanLabel(l.slice(0, at)), ref: cleanRef(l.slice(at + 1)) };
    });
    const made = await createInvites(q, org, c, entries);
    return { message: made.length === 1 ? "1 link created" : `${made.length.toLocaleString("en-US")} links created` };
  });
}

export async function newLink(_: Result, form: FormData): Promise<Result> {
  return act(async (q, { org }) => ({ value: (await replaceInvite(q, org, await collectionOf(q, form), text(form, "invite"))).url }));
}
export async function newLinkForMember(_: Result, form: FormData): Promise<Result> {
  return act(async (q, { org }) => {
    const m = await memberById(q, text(form, "member"));
    const c = m && (await collectionById(q, m.collectionId));
    if (!m || !c) throw new InvalidInput("That person is no longer here.");
    return { value: (await linkFor(q, org, c, { personId: m.personId, label: m.name, ref: m.ref })).url };
  });
}
export async function turnOffLink(_: Result, form: FormData): Promise<Result> {
  return act(async (q) => revokeInvite(q, (await collectionOf(q, form)).id, text(form, "invite")));
}
export async function saveApprove(publicId: string, approve: boolean): Promise<Result> {
  return act(async (q) => setApprove(q, await byId(q, publicId), approve === true));
}
export async function saveListed(publicId: string, listed: Listed | null): Promise<Result> {
  return act(async (q, { org }) => setListed(q, org, await byId(q, publicId), listed));
}
export async function makeGroupLink(_: Result, form: FormData): Promise<Result> {
  return act(async (q, { org }) => createGroupLink(q, org, await collectionOf(q, form)));
}

// ── people ─────────────────────────────────────────────────────────────────

/** `mem_` ids, or null for everyone. */
const peopleIn = (value: unknown): string[] | null => {
  if (value === null) return null;
  if (!Array.isArray(value) || value.length > 1000 || value.some((v) => typeof v !== "string")) throw new InvalidInput("Choose who it is for.");
  return value as string[];
};
async function byId(q: QueryFn, publicId: string): Promise<Collection> {
  const c = await findCollection(q, String(publicId));
  if (!c) throw new InvalidInput("That collection no longer exists.");
  return c;
}

export async function writeMessage(publicId: string, words: string, people: string[] | null): Promise<Result> {
  return act(async (q, { org }) => {
    await sendMessage(q, org, await byId(q, publicId), String(words), peopleIn(people));
    return { message: "Sent" };
  });
}
export async function removeMessage(_: Result, form: FormData): Promise<Result> {
  return act((q) => deleteMessage(q, text(form, "message")));
}

export async function createSurvey(publicId: string, input: SurveyInput): Promise<Result> {
  let c: Collection | undefined;
  let event = false;
  const survey = { title: String(input.title), questions: input.questions, schedule: input.schedule };
  const checked = await act(async (q, { org }) => {
    c = await byId(q, publicId);
    event = parseSurvey(org, c, { ...survey, people: peopleIn(input.people) }).schedule.repeat === "event";
  });
  if (!checked?.ok || !c) return checked;
  // Outside the transaction, and before anyone is asked: answers need somewhere to go.
  const tested = await testServer(requireBusiness(), c, event ? "surveyEvents" : "surveys");
  if (!tested.ok) return { ok: false, error: `Your server cannot take answers yet. ${tested.message}` };
  let id = "";
  const result = await act(async (q, { org }) => void (id = await startSurvey(q, org, await byId(q, publicId), { ...survey, people: input.people })));
  if (result?.ok) redirect(`/business/surveys/${id}`);
  return result;
}
export async function endSurvey(_: Result, form: FormData): Promise<Result> {
  return act((q) => stopSurvey(q, text(form, "survey")));
}
export async function remind(_: Result, form: FormData): Promise<Result> {
  return act(async (q) => {
    await remindSurvey(q, text(form, "survey"));
    return { message: "They are reminded when their iPhone next checks in." };
  });
}

export async function askMore(publicId: string, more: More, note: string): Promise<Result> {
  return act(async (q, { org }) => {
    if (!more || !Array.isArray(more.types) || !Array.isArray(more.daily)) throw new InvalidInput("Choose at least one data type.");
    await askForMore(q, org, await byId(q, publicId), more, String(note));
    return { message: "Asked" };
  });
}
export async function withdrawMore(_: Result, form: FormData): Promise<Result> {
  return act((q) => withdrawRequest(q, text(form, "request")));
}

export async function memberAction(_: Result, form: FormData): Promise<Result> {
  const change = text(form, "change");
  if (change !== "approve" && change !== "pause" && change !== "resume" && change !== "remove") return { ok: false, error: "Choose what to do." };
  return act(async (q, { org }) => {
    if (!(await changeMember(q, org.id, text(form, "member"), change, "business"))) throw new InvalidInput("That already changed. Reload the page.");
  });
}

/** Gives a covered person's place to someone who is not covered. */
export async function cover(_: Result, form: FormData): Promise<Result> {
  return act(async (q, { org }) => {
    await q("SELECT 1 FROM organizations FOR UPDATE");
    const gave = await q("UPDATE members SET covered = false WHERE id = $1 AND covered RETURNING id", [text(form, "replace")]);
    const took = await q("UPDATE members SET covered = true WHERE id = $1 AND NOT covered AND state IN ('joined', 'paused', 'done') RETURNING id", [text(form, "member")]);
    if (gave.length !== 1 || took.length !== 1) throw new InvalidInput("Choose who gives up their place.");
    await q("SELECT rebalance($1)", [org.id]);
  });
}

// ── developers ─────────────────────────────────────────────────────────────

export async function replaceApiKey(): Promise<Result> {
  return act(async (q, { org }) => {
    const key = newApiKey();
    await q("UPDATE api_keys SET revoked_at = now() WHERE revoked_at IS NULL");
    await q("INSERT INTO api_keys (org_id, key_hash, last4) VALUES ($1, $2, $3)", [org.id, sha256(key), key.slice(-4)]);
    return { value: key };
  });
}

export async function addWebhook(_: Result, form: FormData): Promise<Result> {
  return act(async (q, { org }) => {
    const url = parseServerUrl(text(form, "url"), requireBusiness().allowPrivate);
    if ((await q("SELECT 1 FROM webhooks")).length >= 5) throw new InvalidInput("You can have five webhooks.");
    if ((await q("SELECT 1 FROM webhooks WHERE url = $1", [url])).length > 0) throw new InvalidInput("You already have that one.");
    await q("INSERT INTO webhooks (org_id, url) VALUES ($1, $2)", [org.id, url]);
  });
}
export async function removeWebhook(_: Result, form: FormData): Promise<Result> {
  return act(async (q) => void (await q("DELETE FROM webhooks WHERE id = $1", [text(form, "webhook")])));
}
export async function testWebhook(_: Result, form: FormData): Promise<Result> {
  let hook: { id: string; url: string } | undefined;
  const found = await act(async (q) => {
    [hook] = await q<{ id: string; url: string }>("SELECT id, url FROM webhooks WHERE id = $1", [text(form, "webhook")]);
    if (!hook) throw new InvalidInput("That webhook is gone.");
  });
  if (!found?.ok || !hook) return found;
  const config = requireBusiness();
  const body = JSON.stringify({ type: "test", createdAt: Date.now() });
  try {
    const { status } = await send(hook.url, {
      method: "POST", body, allowPrivate: config.allowPrivate,
      headers: { "Content-Type": "application/json", "Puls-Signature": signWebhook(webhookSecret(config.secret, hook.id), body, Date.now()) },
    });
    return status >= 200 && status < 300 ? { ok: true, message: "Delivered" } : { ok: false, error: `It answered ${status}.` };
  } catch (e) {
    return { ok: false, error: `${failureReason(e)}.` };
  }
}

// ── the business itself ────────────────────────────────────────────────────

export async function saveAlerts(_: Result, form: FormData): Promise<Result> {
  const on = form.get("alerts") === "on";
  return act(async (q) => {
    // From now: turning it on does not report what happened while it was off.
    await q("UPDATE organizations SET alerts = $1, alerted_at = CASE WHEN alerts THEN alerted_at ELSE now() END", [on]);
    return { message: on ? "Emails are on" : "Emails are off" };
  });
}

// ── the team ───────────────────────────────────────────────────────────────

async function onTeam(work: (session: Buffer) => Promise<{ message?: string; value?: string } | void>): Promise<Result> {
  const staff = await currentStaff().catch(() => null);
  if (!staff) return { ok: false, error: "Sign in again to do that." };
  if (hasEnded(staff.org)) return { ok: false, error: "This plan has ended." };
  try {
    const done = await work(staff.session.id);
    revalidatePath("/business/settings/team");
    return { ok: true, ...(done ?? {}) };
  } catch (e) {
    return refuse(e);
  }
}
export async function addTeammate(_: Result, form: FormData): Promise<Result> {
  return onTeam(async (session) => {
    const email = normalizeEmail(text(form, "email"));
    if (!email) throw new InvalidInput("Enter a valid email address.");
    const token = await inviteTeammate(session, email);
    return { message: `Send this link to ${email}. It works once, for ${TEAMMATE_INVITE_DAYS} days.`, value: `${requireBusiness().base}/invite/${token}` };
  });
}
export async function dropTeammate(_: Result, form: FormData): Promise<Result> {
  return onTeam(async (session) => {
    const user = text(form, "user");
    if (!isUuid(user)) throw new InvalidInput("They are no longer on your team.");
    await removeTeammate(session, user);
  });
}

// ── paying ─────────────────────────────────────────────────────────────────

/** Leads to one of Stripe's pages. Also after a plan ended: paying is how it comes back. */
async function toStripe(work: (staff: Staff) => Promise<string>): Promise<Result> {
  const staff = await currentStaff().catch(() => null);
  if (!staff) return { ok: false, error: "Sign in again to do that." };
  let url: string;
  try {
    url = await work(staff);
  } catch (e) {
    return refuse(e);
  }
  redirect(url);
}
export async function choosePlan(_: Result, form: FormData): Promise<Result> {
  const plan = text(form, "plan");
  if (!isPlan(plan)) return { ok: false, error: "Choose a plan." };
  return toStripe((staff) => startCheckout(staff, plan, text(form, "yearly") === "yes"));
}
export async function managePayment(_: Result, form: FormData): Promise<Result> {
  return toStripe((staff) => openPortal(staff, text(form, "change") === "plan"));
}

export async function savePrivacy(_: Result, form: FormData): Promise<Result> {
  return act(async (q) => {
    await saveNotice(q, form);
    return { message: "Saved" };
  });
}

export async function removeLogo(): Promise<Result> {
  return act(async (q) => void (await q("UPDATE organizations SET logo = NULL, logo_type = NULL")));
}

export async function saveLogo(_: Result, form: FormData): Promise<Result> {
  const logo = form.get("logo");
  const bytes = logo instanceof File && logo.size > 0 ? Buffer.from(await logo.arrayBuffer().catch(() => new ArrayBuffer(0))) : null;
  return act(async (q) => {
    if (!bytes) throw new InvalidInput("Choose a picture first.");
    // By what the file is, not what it is called.
    const type = bytes.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) ? "image/png" : bytes.subarray(0, 3).equals(Buffer.from([0xff, 0xd8, 0xff])) ? "image/jpeg" : null;
    if (!type) throw new InvalidInput("The logo has to be a PNG or JPEG.");
    if (bytes.length > 262_144) throw new InvalidInput("The logo has to be under 256 KB.");
    await q("UPDATE organizations SET logo = $1, logo_type = $2", [bytes, type]);
    return { message: "Saved" };
  });
}
