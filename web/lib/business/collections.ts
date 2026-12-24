// A business, its collections and its invitations. Every function that takes
// `q` runs inside inOrg (db.ts). Server-only.

import { createHash, randomUUID } from "node:crypto";

import type { QueryFn } from "../db";
import { type BusinessConfig, requireBusiness } from "./config";
import { type Definition, InvalidInput, items, parseDefinition } from "./definition";
import { failureReason, parseServerUrl, send } from "./outbound";
import { type Plan, PLANS } from "./plans";
import type { Reminders } from "./reminders";
import { stripeConfig } from "./stripe";
import { TERMS_VERSION } from "./terms";
import { collectionKey, displayCode, inviteCode, newPublicId, personToken, sha256 } from "./tokens";

export interface Org {
  id: string;
  name: string;
  plan: Plan;
  contactEmail: string;
  privacyUrl: string | null;
  /** Set when the notice is text we show (privacyUrl is then null): changes when the text does. */
  noticeHash: string | null;
  consentText: string;
  hasLogo: boolean;
  /** Email the business once a day when someone newly needs help. */
  alerts: boolean;
  createdAt: number;
  endsAt: number | null;
  /** Whether an administrator approved it to use its plan free, or to pay for one (billing.ts). */
  billing: "free" | "paid";
  /** What Stripe last said about its subscription; null before the first payment. */
  subscription: { id: string; status: string; yearly: boolean; amount: number | null; periodEnd: number | null; failed: boolean } | null;
  /** The version signed, or null before signing. */
  signed: { version: string; at: number; name: string } | null;
}
export const hasEnded = (o: Pick<Org, "endsAt">, now = Date.now()): boolean => o.endsAt !== null && o.endsAt <= now;
/** Approved to pay, and never has: it can prepare everything, and nobody can join yet. */
export const needsPlan = (o: Pick<Org, "billing" | "subscription" | "endsAt">): boolean => o.billing === "paid" && o.subscription === null && o.endsAt === null;
/** Signed the current terms and gave a privacy notice: may invite people. */
export const isReady = (o: Org): boolean => o.signed?.version === TERMS_VERSION && hasNotice(o);
export const hasNotice = (o: Pick<Org, "privacyUrl" | "noticeHash">): boolean => o.privacyUrl !== null || o.noticeHash !== null;
export const readNotice = async (q: QueryFn): Promise<string | null> =>
  (await q<{ privacy_text: string | null }>("SELECT privacy_text FROM organizations"))[0]?.privacy_text ?? null;

export async function readOrg(q: QueryFn): Promise<Org | null> {
  const [r] = await q<Record<string, unknown>>("SELECT id, name, plan, contact_email, privacy_url, md5(privacy_text) AS notice_hash, consent_text, logo IS NOT NULL AS has_logo, alerts, billing, created_at, ends_at FROM organizations");
  if (!r) return null;
  const [a] = await q<{ version: string; accepted_at: Date; name: string }>("SELECT version, accepted_at, name FROM agreements ORDER BY id DESC LIMIT 1");
  // Of the mode payments are in; without any, whatever there is.
  const [b] = await q<{ subscription_id: string; status: string; yearly: boolean; amount: number | null; period_end: Date | null; failed_at: Date | null }>(
    "SELECT subscription_id, status, yearly, amount, period_end, failed_at FROM billing WHERE subscription_id IS NOT NULL AND ($1::boolean IS NULL OR live = $1) ORDER BY live DESC LIMIT 1", [stripeConfig()?.live ?? null]);
  return {
    id: r.id as string,
    name: r.name as string,
    plan: r.plan as Org["plan"],
    contactEmail: r.contact_email as string,
    privacyUrl: r.privacy_url as string | null,
    noticeHash: r.notice_hash as string | null,
    consentText: r.consent_text as string,
    hasLogo: r.has_logo as boolean,
    alerts: r.alerts as boolean,
    createdAt: (r.created_at as Date).getTime(),
    endsAt: (r.ends_at as Date | null)?.getTime() ?? null,
    billing: r.billing as Org["billing"],
    subscription: b ? { id: b.subscription_id, status: b.status, yearly: b.yearly, amount: b.amount, periodEnd: b.period_end?.getTime() ?? null, failed: b.failed_at !== null } : null,
    signed: a ? { version: a.version, at: a.accepted_at.getTime(), name: a.name } : null,
  };
}

export interface Coverage {
  people: number;
  covered: number;
  limit: number | null;
}
export async function coverage(q: QueryFn, plan: Org["plan"]): Promise<Coverage> {
  const [r] = await q<{ people: string; covered: string }>("SELECT count(*) AS people, count(*) FILTER (WHERE covered) AS covered FROM members WHERE state IN ('joined', 'paused', 'done')");
  return { people: Number(r.people), covered: Number(r.covered), limit: PLANS[plan].people };
}

export type Listed = "anyone" | "code";
export interface Collection {
  id: string;
  publicId: string;
  title: string;
  definition: Definition;
  serverUrl: string;
  serverCheckedAt: number | null;
  serverResult: string | null;
  keyVersion: number;
  ethicsRef: string;
  /** When phones remind their people that data stopped; null when off. Not part of what they agreed to. */
  reminders: Reminders | null;
  /** People who join by the link for everyone wait until the business approves them. Not part of what they agreed to. */
  approve: boolean;
  /** On PulsHealth Share's first screen (open.ts): for anyone to join, or for people with a code; null when not. */
  listed: Listed | null;
  /** When a message, survey or request last changed (inbox.ts). */
  inboxAt: number | null;
  status: "open" | "closed";
  endsAt: number | null;
  createdAt: number;
  members: number;
}
const COLLECTION = "SELECT c.*, (SELECT count(*) FROM members m WHERE m.collection_id = c.id) AS members FROM collections c";
function toCollection(r: Record<string, unknown>): Collection {
  return {
    id: r.id as string,
    publicId: r.public_id as string,
    title: r.title as string,
    definition: r.definition as Definition,
    serverUrl: r.server_url as string,
    serverCheckedAt: (r.server_checked_at as Date | null)?.getTime() ?? null,
    serverResult: r.server_result as string | null,
    keyVersion: r.key_version as number,
    ethicsRef: r.ethics_ref as string,
    reminders: r.remind_after === null ? null : { afterDays: r.remind_after as number, repeatDays: r.remind_every as number | null },
    approve: r.approve as boolean,
    listed: r.listed as Listed | null,
    inboxAt: (r.inbox_at as Date | null)?.getTime() ?? null,
    status: r.status as Collection["status"],
    endsAt: (r.ends_at as Date | null)?.getTime() ?? null,
    createdAt: (r.created_at as Date).getTime(),
    members: Number(r.members),
  };
}
export const isOver = (c: Pick<Collection, "status" | "endsAt">, now = Date.now()): boolean => c.status === "closed" || (c.endsAt !== null && c.endsAt <= now);

export async function listCollections(q: QueryFn): Promise<Collection[]> {
  return (await q(`${COLLECTION} ORDER BY c.status = 'closed', c.created_at DESC`)).map(toCollection);
}
export async function findCollection(q: QueryFn, publicId: string): Promise<Collection | null> {
  const [r] = await q(`${COLLECTION} WHERE c.public_id = $1`, [publicId]);
  return r ? toCollection(r) : null;
}
export async function collectionById(q: QueryFn, id: string): Promise<Collection | null> {
  const [r] = await q(`${COLLECTION} WHERE c.id = $1`, [id]);
  return r ? toCollection(r) : null;
}

export interface CollectionInput {
  title: string;
  serverUrl: string;
  definition: unknown;
  ethicsRef?: string;
  endsAt?: number | null;
}
function checkInput(org: Org, input: CollectionInput) {
  const title = input.title.trim();
  if (!title || title.length > 120) throw new InvalidInput("Give it a title of up to 120 characters.");
  const definition = parseDefinition(input.definition);
  const endsAt = input.endsAt ?? null;
  const ethicsRef = (input.ethicsRef ?? "").trim().slice(0, 200);
  if (endsAt !== null && endsAt <= Date.now()) throw new InvalidInput("The end date has to be in the future.");
  if (org.plan !== "organization" && (definition.known === "code" || endsAt !== null || ethicsRef)) {
    throw new InvalidInput("Participant codes, an end date and ethics approval are part of Organization.");
  }
  return { title, definition, endsAt, ethicsRef, serverUrl: parseServerUrl(input.serverUrl, requireBusiness().allowPrivate) };
}

export async function createCollection(q: QueryFn, org: Org, input: CollectionInput): Promise<Collection> {
  const c = checkInput(org, input);
  const publicId = newPublicId("col");
  await q(
    "INSERT INTO collections (org_id, public_id, title, definition, server_url, ethics_ref, ends_at) VALUES ($1, $2, $3, $4, $5, $6, $7)",
    [org.id, publicId, c.title, JSON.stringify(c.definition), c.serverUrl, c.ethicsRef, c.endsAt === null ? null : new Date(c.endsAt)],
  );
  return (await findCollection(q, publicId))!;
}

/** What cannot change once someone joined: what they agreed to share, and whether they gave a code or said who they are. */
const fixed = (d: Definition): string => JSON.stringify({ ...d, known: d.known === "code" });

/** Everything can change until someone joins. */
export async function updateCollection(q: QueryFn, org: Org, publicId: string, input: CollectionInput): Promise<void> {
  // Blocks a join in progress, which locks the same row (phone.ts).
  await q("SELECT 1 FROM collections WHERE public_id = $1 FOR UPDATE", [publicId]);
  const before = await findCollection(q, publicId);
  if (!before || isOver(before)) throw new InvalidInput("That collection is closed.");
  const c = checkInput(org, input);
  if (before.members > 0 && fixed(parseDefinition(before.definition)) !== fixed(c.definition)) {
    throw new InvalidInput("People have joined, so what they share cannot change here. Ask them for more data instead.");
  }
  await q(
    `UPDATE collections SET title = $2, definition = $3, ethics_ref = $4, ends_at = $5, server_url = $6, listed = CASE WHEN listed = 'anyone' AND NOT $7 THEN NULL ELSE listed END,
            server_checked_at = CASE WHEN server_url = $6 THEN server_checked_at END, server_result = CASE WHEN server_url = $6 THEN server_result END
      WHERE id = $1`,
    [before.id, c.title, JSON.stringify(c.definition), c.ethicsRef, c.endsAt === null ? null : new Date(c.endsAt), c.serverUrl, isOpenToAll(c.definition)],
  );
}

/** Phones follow it from their next check-in. */
export async function setReminders(q: QueryFn, c: Collection, r: Reminders | null): Promise<void> {
  if (isOver(c)) throw new InvalidInput("That collection is closed.");
  await q("UPDATE collections SET remind_after = $2, remind_every = $3 WHERE id = $1", [c.id, r?.afterDays ?? null, r?.repeatDays ?? null]);
}
/** From now on; whoever waits already goes on waiting. */
export async function setApprove(q: QueryFn, c: Collection, approve: boolean): Promise<void> {
  if (isOver(c)) throw new InvalidInput("That collection is closed.");
  if (approve && parseDefinition(c.definition).known === "code") throw new InvalidInput("Only people with a code from you can join, so there is nobody to approve.");
  await q("UPDATE collections SET approve = $2 WHERE id = $1", [c.id, approve]);
}
/** On PulsHealth Share's first screen within a minute, and off it. */
export async function setListed(q: QueryFn, org: Org, c: Collection, listed: Listed | null): Promise<void> {
  if (isOver(c)) throw new InvalidInput("That collection is closed.");
  if (listed !== null && listed !== "anyone" && listed !== "code") throw new InvalidInput("Choose who can join.");
  if (listed === "anyone" && !isOpenToAll(parseDefinition(c.definition))) throw new InvalidInput("People need a code from you to join this one.");
  // What the app opens is the link for everyone.
  if (listed === "anyone" && (await q("SELECT 1 FROM invites WHERE collection_id = $1 AND kind = 'group' AND revoked_at IS NULL", [c.id])).length === 0) await createGroupLink(q, org, c);
  await q("UPDATE collections SET listed = $2 WHERE id = $1", [c.id, listed]);
}
/** Whether strangers could join it at all: no participant codes, and not one delivery. */
export const isOpenToAll = (d: Definition): boolean => d.known !== "code" && d.cadence === "ongoing";
/** What a phone is told: a collection that ends after one delivery reminds nobody. */
export const remindersFor = (c: Collection): Reminders | null => (parseDefinition(c.definition).cadence === "ongoing" ? c.reminders : null);

/** Ends it for everyone: phones stop at their next check-in, and what we hold about people goes 30 days later. */
export async function closeCollection(q: QueryFn, publicId: string): Promise<void> {
  await q("UPDATE collections SET status = 'closed', closed_at = now() WHERE public_id = $1 AND status = 'open'", [publicId]);
}

export const serverKey = (config: BusinessConfig, c: Pick<Collection, "id" | "keyVersion">): string => collectionKey(config.secret, c.id, c.keyVersion);

function features(body: string): unknown[] {
  try {
    const list = (JSON.parse(body) as { features?: unknown } | null)?.features;
    return Array.isArray(list) ? list : [];
  } catch {
    return [];
  }
}

/** Asks the business's server whether it accepts this collection's key: the call a phone makes, for nobody. */
export async function testServer(config: BusinessConfig, c: Collection, needs?: "surveys" | "surveyEvents"): Promise<{ ok: boolean; message: string }> {
  const nobody = randomUUID();
  try {
    const { status, body } = await send(`${c.serverUrl}/v1/capabilities`, {
      method: "GET",
      headers: { Authorization: `Bearer ${personToken(serverKey(config, c), nobody)}`, "X-User-ID": nobody },
      allowPrivate: config.allowPrivate,
    });
    if (needs && status >= 200 && status < 300 && !features(body).includes(needs)) return { ok: false, message: "Your server is too old to take answers. Update it, then try again." };
    if (status >= 200 && status < 300) return { ok: true, message: "Connected" };
    if (status === 401 || status === 403) return { ok: false, message: "Your server answered, but it does not have this key yet. Add the line above, restart the server, then test again." };
    if (status === 404) return { ok: false, message: "It answered, but not at /v1/capabilities. Check the address." };
    return { ok: false, message: `It answered with an error (${status}).` };
  } catch (e) {
    return { ok: false, message: `${failureReason(e)}.` };
  }
}

/** What a person agrees to, as one short value: it changes when any of what they read does. */
export function consentVersion(org: Org, c: Collection): string {
  return createHash("sha256")
    .update(JSON.stringify([TERMS_VERSION, org.name, org.privacyUrl, org.noticeHash, org.consentText, c.title, parseDefinition(c.definition), c.ethicsRef, c.endsAt]))
    .digest("hex")
    .slice(0, 16);
}

// ── invitations ────────────────────────────────────────────────────────────

export interface Invite {
  id: string;
  kind: "personal" | "group";
  label: string;
  ref: string | null;
  personId: string | null;
  createdAt: number;
  openedAt: number | null;
  usedAt: number | null;
  code: string;
  url: string;
  /** For a used personal link: whether the person's data has started. */
  sending: boolean;
  covered: boolean;
}

function toInvite(config: BusinessConfig, r: Record<string, unknown>): Invite {
  const kind = r.kind as Invite["kind"];
  const code = inviteCode(config.secret, r.id as string, kind === "personal" && !r.short ? "long" : kind);
  return {
    id: r.id as string,
    kind,
    label: r.label as string,
    ref: r.ref as string | null,
    personId: r.person_id as string | null,
    createdAt: (r.created_at as Date).getTime(),
    openedAt: (r.opened_at as Date | null)?.getTime() ?? null,
    usedAt: (r.used_at as Date | null)?.getTime() ?? null,
    code,
    url: `${config.base}/join/${code}`,
    sending: Boolean(r.sending),
    covered: Boolean(r.covered),
  };
}
const INVITE = `SELECT i.*, m.first_data_at IS NOT NULL AS sending, m.covered FROM invites i
  LEFT JOIN members m ON m.collection_id = i.collection_id AND m.person_id = i.person_id`;

export async function listInvites(q: QueryFn, collectionId: string, kind: Invite["kind"], limit: number, offset = 0): Promise<{ invites: Invite[]; total: number }> {
  const config = requireBusiness();
  const rows = await q(`${INVITE} WHERE i.collection_id = $1 AND i.kind = $2 AND i.revoked_at IS NULL ORDER BY i.used_at IS NOT NULL, i.created_at DESC, i.id LIMIT $3 OFFSET $4`, [collectionId, kind, limit, offset]);
  const [{ n }] = await q<{ n: string }>("SELECT count(*) AS n FROM invites WHERE collection_id = $1 AND kind = $2 AND revoked_at IS NULL", [collectionId, kind]);
  return { invites: rows.map((r) => toInvite(config, r)), total: Number(n) };
}

export const MAX_INVITES_AT_ONCE = 5000;

export function cleanLabel(value: string): string {
  return value.replace(/[\u0000-\u001f\u007f]+/g, " ").trim().slice(0, 120);
}
export function cleanRef(value: string | null | undefined): string | null {
  const ref = (value ?? "").trim();
  if (!ref) return null;
  // It is part of an address (/v1/collections/…/members/<ref>) and a CSV cell.
  if (!/^[A-Za-z0-9][A-Za-z0-9._:@+-]{0,79}$/.test(ref)) throw new InvalidInput(`“${ref.slice(0, 40)}” cannot be an ID. Use letters, numbers and . _ : @ + - only.`);
  return ref;
}

/** Makes a personal link for each entry; all or none. */
export async function createInvites(q: QueryFn, org: Org, c: Collection, entries: { label: string; ref: string | null }[]): Promise<Invite[]> {
  if (!isReady(org)) throw new InvalidInput("Finish the agreement first.");
  if (needsPlan(org)) throw new InvalidInput("Choose a plan first, under Settings.");
  if (isOver(c)) throw new InvalidInput("That collection is closed.");
  if (entries.length === 0 || entries.length > MAX_INVITES_AT_ONCE) throw new InvalidInput(`Add between 1 and ${MAX_INVITES_AT_ONCE.toLocaleString("en-US")} people at a time.`);
  const config = requireBusiness();
  const refs = entries.map((e) => e.ref).filter((r): r is string => r !== null);
  if (parseDefinition(c.definition).known === "code" && refs.length < entries.length) throw new InvalidInput("Every person in this collection needs a participant code.");
  if (new Set(refs).size < refs.length) throw new InvalidInput("The same ID is in the list twice.");
  if (refs.length > 0) {
    const taken = await q<{ ref: string }>(
      `SELECT ref FROM members WHERE collection_id = $1 AND ref = ANY($2) AND state NOT IN ('left', 'removed')
       UNION SELECT ref FROM invites WHERE collection_id = $1 AND ref = ANY($2) AND kind = 'personal' AND used_at IS NULL AND revoked_at IS NULL LIMIT 3`,
      [c.id, refs],
    );
    if (taken.length > 0) throw new InvalidInput(`Already invited: ${taken.map((t) => t.ref).join(", ")}.`);
  }
  const ids = entries.map(() => randomUUID());
  await q(
    `INSERT INTO invites (id, org_id, collection_id, kind, short, code_hash, label, ref, person_id)
     SELECT id, $1, $2, 'personal', true, decode(hash, 'hex'), label, ref, gen_random_uuid()
       FROM unnest($3::uuid[], $4::text[], $5::text[], $6::text[]) AS e(id, hash, label, ref)`,
    [org.id, c.id, ids, ids.map((id) => sha256(inviteCode(config.secret, id, "personal")).toString("hex")), entries.map((e) => e.label), entries.map((e) => e.ref)],
  );
  const rows = await q(`${INVITE} WHERE i.id = ANY($1)`, [ids]);
  const byId = new Map(rows.map((r) => [r.id, r]));
  return ids.map((id) => toInvite(config, byId.get(id)!));
}

/** Turns a link off, and for a person who joined makes them a new one: a new phone, the same person. */
export async function replaceInvite(q: QueryFn, org: Org, c: Collection, inviteId: string): Promise<Invite> {
  const [old] = await q("SELECT * FROM invites WHERE id = $1 AND collection_id = $2 AND kind = 'personal' AND revoked_at IS NULL FOR UPDATE", [inviteId, c.id]);
  if (!old) throw new InvalidInput("That link was already replaced.");
  return linkFor(q, org, c, { personId: old.person_id as string, label: old.label as string, ref: old.ref as string | null });
}

/** A new personal link for one person; any earlier one of theirs stops working. */
export async function linkFor(q: QueryFn, org: Org, c: Collection, person: { personId: string; label: string; ref: string | null }): Promise<Invite> {
  if (!isReady(org) || isOver(c)) throw new InvalidInput("This collection is not taking anyone new.");
  const config = requireBusiness();
  await q("UPDATE invites SET revoked_at = now() WHERE collection_id = $1 AND person_id = $2 AND revoked_at IS NULL", [c.id, person.personId]);
  const id = randomUUID();
  await q("INSERT INTO invites (id, org_id, collection_id, kind, short, code_hash, label, ref, person_id) VALUES ($1, $2, $3, 'personal', true, $4, $5, $6, $7)", [
    id, org.id, c.id, sha256(inviteCode(config.secret, id, "personal")), person.label, person.ref, person.personId,
  ]);
  const [row] = await q(`${INVITE} WHERE i.id = $1`, [id]);
  return toInvite(config, row);
}

export async function revokeInvite(q: QueryFn, collectionId: string, inviteId: string): Promise<void> {
  const [off] = await q<{ kind: string }>("UPDATE invites SET revoked_at = now() WHERE id = $1 AND collection_id = $2 AND revoked_at IS NULL RETURNING kind", [inviteId, collectionId]);
  // Without it nobody could join from the app's list either.
  if (off?.kind === "group") await q("UPDATE collections SET listed = NULL WHERE id = $1 AND listed = 'anyone'", [collectionId]);
}

/** The one link for everyone; making another turns the last one off. */
export async function createGroupLink(q: QueryFn, org: Org, c: Collection): Promise<void> {
  if (!isReady(org)) throw new InvalidInput("Finish the agreement first.");
  if (needsPlan(org)) throw new InvalidInput("Choose a plan first, under Settings.");
  if (isOver(c)) throw new InvalidInput("That collection is closed.");
  const config = requireBusiness();
  await q("UPDATE invites SET revoked_at = now() WHERE collection_id = $1 AND kind = 'group' AND revoked_at IS NULL", [c.id]);
  const id = randomUUID();
  await q("INSERT INTO invites (id, org_id, collection_id, kind, code_hash) VALUES ($1, $2, $3, 'group', $4)", [id, org.id, c.id, sha256(inviteCode(config.secret, id, "group"))]);
}

export const collectionJson = (c: Collection) => ({
  id: c.publicId,
  title: c.title,
  status: isOver(c) ? "closed" : "open",
  createdAt: c.createdAt,
  endsAt: c.endsAt,
  people: c.members,
  types: items(parseDefinition(c.definition)).map((i) => ({ type: i.key, name: i.name, optional: i.optional })),
});
export const inviteJson = (i: Invite) => ({
  id: i.id, ref: i.ref, label: i.label, code: displayCode(i.code), url: i.url, userId: i.personId, createdAt: i.createdAt, openedAt: i.openedAt, usedAt: i.usedAt,
});
