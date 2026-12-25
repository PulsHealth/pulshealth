// What a person's iPhone asks of this server: what an invitation says, to
// join it, and to check in (docs/business.md, "For the iPhone app"). The
// phone authenticates with its member token and never with a cookie. No
// reading is accepted: a check-in with a field this file does not name is
// refused, not ignored. Server-only.

import { normalizeEmail } from "../accounts/store";
import type { QueryFn } from "../db";
import { isUuid } from "../uuid";
import { type Collection, collectionById, consentVersion, coverage, hasEnded, isOver, isReady, needsPlan, type Org, readOrg, remindersFor, serverKey } from "./collections";
import { requireBusiness } from "./config";
import { inOrg, lookup } from "./db";
import { asksEmail, asksName, atJoining, type Definition, historyStart, InvalidInput, items, parseDefinition, parseKeys, parseSelection, ROUTES, WORKOUT } from "./definition";
import { phoneName } from "./help";
import { findSurvey, inboxFor, requestFor, wasAsked } from "./inbox";
import { changeMember, emit, refreshStatus } from "./members";
import { fixCode, memberToken, newPublicId, normalizeCode, personToken, sha256 } from "./tokens";

/** A refusal the phone can act on: `code` is for it, the message for a person. */
export class Refusal extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
    /** More for the phone, beside the code and the message. */
    readonly extra: Record<string, unknown> = {},
  ) {
    super(message);
  }
}
const GONE = new Refusal(410, "closed", "This invitation is no longer open. Ask for a new one.");
const NOT_FOUND = new Refusal(404, "not_found", "That invitation does not exist.");

interface Found {
  org: Org;
  collection: Collection;
  definition: Definition;
  invite: Record<string, unknown>;
}

async function findInvite(code: string): Promise<{ orgId: string; inviteId: string }> {
  const [row] = await lookup<{ org_id: string; invite_id: string }>("SELECT * FROM find_invite($1)", [sha256(normalizeCode(code))]);
  if (!row) throw NOT_FOUND;
  return { orgId: row.org_id, inviteId: row.invite_id };
}

async function load(q: QueryFn, inviteId: string): Promise<Found> {
  const [invite] = await q("SELECT * FROM invites WHERE id = $1", [inviteId]);
  const org = await readOrg(q);
  const collection = invite && (await collectionById(q, invite.collection_id as string));
  if (!org || !collection || !invite || invite.revoked_at || !takesPeople(org, collection)) throw GONE;
  return { org, collection, definition: parseDefinition(collection.definition), invite };
}

/** Anyone new can join: the plan runs, the collection is open and the current terms are signed. */
export const takesPeople = (org: Org, c: Collection): boolean => !hasEnded(org) && !isOver(c) && isReady(org) && !needsPlan(org);

/** The business as every screen of the app shows it. */
export function describeBusiness(org: Org) {
  const { base } = requireBusiness();
  return { name: org.name, verified: true, logoUrl: org.hasLogo ? `${base}/v1/logo/${org.id}` : null, privacyUrl: org.noticeHash ? `${base}/business/notice/${org.id}` : org.privacyUrl };
}

function describe({ org, collection, invite, ...found }: Found, covered: boolean) {
  const definition = atJoining(found.definition);
  return {
    business: describeBusiness(org),
    collection: {
      id: collection.publicId,
      title: collection.title,
      items: items(definition),
      // The same names as a setup link's, for the sync the phone sets up.
      types: definition.types,
      daily: definition.daily,
      ...(definition.aggregates && { aggregates: definition.aggregates }),
      workouts: definition.workouts,
      cadence: definition.cadence,
      history: definition.history,
      historyStart: historyStart(definition.history, Date.now()),
      endsAt: collection.endsAt,
      ethicsRef: collection.ethicsRef || null,
      reminders: remindersFor(collection),
      server: new URL(collection.serverUrl).host,
    },
    // Older apps know only these two, and ask for "name or email" in one field.
    known: definition.known === "code" ? "code" : "name",
    asksName: asksName(definition.known),
    asksEmail: asksEmail(definition.known),
    // A participant code on a personal link is already filled in.
    code: definition.known === "code" ? (invite.ref as string | null) : null,
    covered,
    consentText: org.consentText || null,
    consentVersion: consentVersion(org, collection),
  };
}

/** What the invitation screen shows. Asking changes nothing. */
export async function readInvitation(code: string) {
  const { orgId, inviteId } = await findInvite(code);
  return inOrg(orgId, async (q) => {
    const found = await load(q, inviteId);
    if (found.invite.kind === "personal" && found.invite.used_at) throw new Refusal(410, "used", "This link was already used. Ask for a new one.");
    const c = await coverage(q, found.org.plan);
    return describe(found, c.limit === null || c.covered < c.limit);
  });
}

/** The link's page was opened by a person (not fetched by a link preview). */
export async function markOpened(code: string): Promise<void> {
  const { orgId, inviteId } = await findInvite(code);
  await inOrg(orgId, (q) => q("UPDATE invites SET opened_at = coalesce(opened_at, now()) WHERE id = $1", [inviteId]));
}

function object(value: unknown, allowed: readonly string[]): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new InvalidInput("Send a JSON object.");
  const extra = Object.keys(value).find((k) => !allowed.includes(k));
  if (extra !== undefined) throw new InvalidInput(`Unknown field ${JSON.stringify(extra.slice(0, 40))}.`);
  return value as Record<string, unknown>;
}

export async function join(code: string, body: unknown) {
  const b = object(body, ["installId", "consentVersion", "adult", "name", "email", "code", "selection", "unavailable"]);
  if (!isUuid(b.installId)) throw new InvalidInput("installId must be a UUID.");
  const installId = b.installId.toLowerCase();
  if (b.adult !== true) throw new Refusal(403, "adults_only", "You must be 18 or older to join.");
  const name = typeof b.name === "string" ? b.name.replace(/[\u0000-\u001f\u007f]+/g, " ").trim().slice(0, 120) : "";
  const typedCode = typeof b.code === "string" ? b.code.trim() : "";
  const typedEmail = typeof b.email === "string" ? b.email.trim() : "";
  const config = requireBusiness();
  const { orgId, inviteId } = await findInvite(code);

  return inOrg(orgId, async (q) => {
    // One join at a time per business: the 50th place goes to one person,
    // and an edit to the collection waits (updateCollection).
    await q("SELECT 1 FROM organizations FOR UPDATE");
    let found = await load(q, inviteId);
    await q("SELECT 1 FROM collections WHERE id = $1 FOR UPDATE", [found.collection.id]);
    const { collection, definition, org } = found;
    let invite = found.invite;

    if (definition.known === "code" && invite.kind === "group") {
      // Everyone's link, one person's code: it stands for their personal link.
      const [own] = await q("SELECT * FROM invites WHERE collection_id = $1 AND kind = 'personal' AND revoked_at IS NULL AND lower(ref) = lower($2) ORDER BY created_at DESC LIMIT 1", [collection.id, typedCode]);
      if (!typedCode || !own) throw new Refusal(404, "unknown_code", "That code is not on the list. Check it with whoever gave it to you.");
      invite = own;
      found = { ...found, invite };
    }
    const who = whoIs(definition, name, typedEmail);
    const version = consentVersion(org, collection);
    if (b.consentVersion !== version) throw new Refusal(409, "changed", "The invitation changed. Read it again.");
    const unavailable = parseKeys(definition, b.unavailable ?? [], "unavailable");
    const selection = parseSelection(definition, b.selection, unavailable);

    // Whoever this already is: the same phone asking again (the answer to its
    // first request may have been lost), or the person a personal link is for.
    const [existing] = await q<{ id: string; install_id: string; state: string; person_id: string; ios_version: string | null }>(
      "SELECT id, install_id, state, person_id, ios_version FROM members WHERE collection_id = $1 AND (install_id = $2 OR person_id = $3) ORDER BY person_id = $3 DESC NULLS LAST LIMIT 1 FOR UPDATE",
      [collection.id, installId, invite.person_id ?? null],
    );
    const samePhone = existing?.install_id === installId;
    if (invite.kind === "personal" && invite.used_at && !(samePhone && existing.person_id === invite.person_id)) {
      throw new Refusal(410, "used", "This link was already used. Ask for a new one.");
    }
    if (existing?.state === "removed" && invite.kind === "group") throw GONE;
    if (existing && samePhone && invite.kind === "personal" && existing.person_id !== invite.person_id && existing.state !== "left" && existing.state !== "removed" && existing.state !== "asked") {
      throw new Refusal(409, "already_joined", `This ${phoneName(existing.ios_version)} already joined as someone else. Leave first, then open the link again.`);
    }

    // A personal link is the approval, and so is a code from the business.
    const asked = collection.approve && invite.kind === "group";
    const state = asked ? "asked" : "joined";
    const reuse = existing && (invite.kind === "group" || existing.person_id === invite.person_id);
    let memberId: string;
    let isNew = true;
    if (reuse) {
      memberId = existing.id;
      isNew = !samePhone || existing.state === "left" || existing.state === "removed" || (existing.state === "asked" && invite.kind === "personal");
      // Another phone of a person who joined takes over from the first: that
      // one's token stops being theirs, and it is told so at its next check-in.
      await q("DELETE FROM members WHERE collection_id = $1 AND install_id = $2 AND id <> $3", [collection.id, installId, memberId]);
      if (isNew) {
        await q(
          `UPDATE members SET install_id = $2, token_hash = $3, name = $4, selection = $5, consent_version = $6, consent_text = $7, state = $10, paused_by = NULL, email = $11,
                  status = $12, status_since = now(), joined_at = now(), ended_at = NULL, first_data_at = NULL, last_checkin_at = NULL, last_checkin_id = NULL,
                  server_error = NULL, readable_since = NULL, invite_id = $8, agreed = $5, unavailable = $9
            WHERE id = $1`,
          [memberId, installId, sha256(memberToken(config.secret, memberId, installId)), who.name, JSON.stringify(selection), version, org.consentText, invite.id, JSON.stringify(unavailable), state, who.email, asked ? "asked" : "waiting"],
        );
        await q("DELETE FROM member_types WHERE member_id = $1", [memberId]);
      }
    } else {
      // The same phone under another person's link: its earlier self had left.
      await q("DELETE FROM members WHERE collection_id = $1 AND install_id = $2", [collection.id, installId]);
      memberId = crypto.randomUUID();
      await q(
        `INSERT INTO members (id, org_id, collection_id, invite_id, public_id, install_id, person_id, ref, name, token_hash, fix_hash, selection, agreed, unavailable, consent_version, consent_text, state, email, status)
         VALUES ($1, $2, $3, $4, $5, $6, coalesce($7::uuid, gen_random_uuid()), $8, $9, $10, $11, $12, $12, $15, $13, $14, $16, $17, $18)`,
        [memberId, orgId, collection.id, invite.id, newPublicId("mem"), installId, invite.person_id ?? null, invite.ref ?? null, who.name,
          sha256(memberToken(config.secret, memberId, installId)), sha256(fixCode(config.secret, memberId)), JSON.stringify(selection), version, org.consentText, JSON.stringify(unavailable), state, who.email, asked ? "asked" : "waiting"],
      );
    }
    if (invite.kind === "personal") await q("UPDATE invites SET used_at = coalesce(used_at, now()), opened_at = coalesce(opened_at, now()) WHERE id = $1", [invite.id]);
    if (isNew) {
      await q("SELECT rebalance($1)", [orgId]);
      await emit(q, orgId, memberId, asked ? "member.asked" : "member.joined");
    }
    return { memberToken: memberToken(config.secret, memberId, installId), ...describe(found, true), ...(await connection(q, memberId)) };
  });
}

/** What the person typed, as far as this collection asks for it. */
function whoIs({ known }: Definition, name: string, email: string): { name: string; email: string } {
  if (known === "code") return { name: "", email: "" };
  const address = normalizeEmail(email);
  if (asksEmail(known) && email && !address) throw new InvalidInput("That email address does not look right. Check it.");
  // An app that knows no email field sends one line, where either may be.
  const only = !email && asksEmail(known) ? normalizeEmail(name) : null;
  if (only) return { name: "", email: only };
  if (asksName(known) ? !name : !name && !address) throw new InvalidInput(asksName(known) ? "Enter your name." : "Enter your email.");
  return { name: asksName(known) || !address ? name : "", email: asksEmail(known) ? (address ?? "") : "" };
}

/** Where this person's phone sends, whether it should, and what it is called. */
async function connection(q: QueryFn, memberId: string) {
  const config = requireBusiness();
  const [m] = await q<Record<string, unknown>>("SELECT * FROM members WHERE id = $1", [memberId]);
  const c = (await collectionById(q, m.collection_id as string))!;
  const waiting = m.state === "asked";
  return {
    status: m.status as string,
    // The business has not approved them yet, so there is nothing to send with.
    waiting,
    // Send readings only while this is true.
    sending: m.state === "joined",
    pausedBy: m.paused_by as string | null,
    covered: m.covered as boolean,
    selection: m.selection as string[],
    // What the person may turn on: what they agreed to when they joined.
    agreed: m.agreed as string[],
    historyStart: historyStart(parseDefinition(c.definition).history, (m.joined_at as Date).getTime()),
    endsAt: c.endsAt,
    reminders: remindersFor(c),
    // Differs from last time: ask for the inbox.
    inboxAt: c.inboxAt,
    server: { url: c.serverUrl, user: m.person_id as string, token: waiting ? "" : personToken(serverKey(config, c), m.person_id as string) },
  };
}

/** Finds the phone by its token, and refuses it once there is nothing left to be connected to. */
async function withMember<T>(token: string, fn: (q: QueryFn, orgId: string, memberId: string) => Promise<T>, whileEnded = false): Promise<T> {
  if (!/^pmt_[A-Za-z0-9_-]{43}$/.test(token)) throw new Refusal(401, "unauthorized", "Not a member token.");
  const [row] = await lookup<{ org_id: string | null; member_id: string | null; outcome: string | null }>("SELECT * FROM find_member($1)", [sha256(token)]);
  // `ended`: the business's plan stopped, so this connection goes on within
  // the person's own limits. `closed`: stop sending.
  if (row?.outcome === "ended") throw new Refusal(410, "ended", "This business no longer has a plan. Your own limits apply.");
  if (!row?.org_id || !row.member_id) throw new Refusal(410, "closed", "This connection has ended.");
  const { org_id: orgId, member_id: memberId } = row;
  return inOrg(orgId, async (q) => {
    const org = await readOrg(q);
    const [m] = await q<{ state: string; collection_id: string }>("SELECT state, collection_id FROM members WHERE id = $1 FOR UPDATE", [memberId]);
    const c = m && (await collectionById(q, m.collection_id));
    if (!org || !m || !c || isOver(c) || m.state === "left" || m.state === "removed") throw new Refusal(410, "closed", "This connection has ended.");
    // With the connection as it last was, for as long as there is one to give:
    // a phone that was away while the key was replaced still gets its token.
    if (hasEnded(org) && !whileEnded) throw new Refusal(410, "ended", "This business no longer has a plan. Your own limits apply.", { connection: { ...(await connection(q, memberId)), covered: false } });
    return fn(q, orgId, memberId);
  });
}

export const readConnection = (token: string) => withMember(token, (q, _org, id) => connection(q, id));

export const changeOwn = (token: string, change: "pause" | "resume" | "leave") =>
  withMember(token, async (q, orgId, id) => {
    await changeMember(q, orgId, id, change, "person");
    return connection(q, id);
    // Leaving always works, or they would look silent if the plan came back.
  }, change === "leave");

/** Turns optional items off, and on again, within what the person agreed to. */
export function changeSelection(token: string, body: unknown) {
  const b = object(body, ["selection"]);
  return withMember(token, async (q, orgId, id) => {
    const [m] = await q<{ selection: string[]; agreed: string[]; unavailable: string[]; definition: unknown }>(
      "SELECT m.selection, m.agreed, m.unavailable, c.definition FROM members m JOIN collections c ON c.id = m.collection_id WHERE m.id = $1",
      [id],
    );
    const selection = parseSelection(parseDefinition(m.definition), b.selection, m.unavailable);
    if (selection.some((key) => !m.agreed.includes(key))) throw new Refusal(409, "not_agreed", "You did not choose to share this when you joined.");
    const off = m.selection.filter((key) => !selection.includes(key));
    const on = selection.filter((key) => !m.selection.includes(key));
    if (off.length + on.length === 0) return connection(q, id);
    await q("UPDATE members SET selection = $2 WHERE id = $1", [id, JSON.stringify(selection)]);
    // Nothing they turned off is missing.
    await q("UPDATE member_types SET empty_since = NULL WHERE member_id = $1 AND type = ANY($2)", [id, off]);
    await refreshStatus(q, orgId, id);
    for (const key of off) await emit(q, orgId, id, "member.item_off", key);
    for (const key of on) await emit(q, orgId, id, "member.item_on", key);
    return connection(q, id);
  });
}

/** Messages, surveys and a request for more data (inbox.ts). */
export const readInbox = (token: string) => withMember(token, async (q, _org, id) => inboxFor(q, (await readOrg(q))!, id));

/** Yes or no to sharing more; nobody has to, and a yes is only to what they left on. */
export function answerRequest(token: string, body: unknown) {
  const b = object(body, ["id", "accept", "selection"]);
  if (!isUuid(b.id)) throw new InvalidInput("id must be a UUID.");
  if (typeof b.accept !== "boolean") throw new InvalidInput("accept must be true or false.");
  const requestId = b.id;
  return withMember(token, async (q, orgId, id) => {
    const [answered] = await q("SELECT 1 FROM request_answers WHERE request_id = $1 AND member_id = $2", [requestId, id]);
    if (answered) return connection(q, id);
    // Locks what withdrawing changes, so nobody agrees to something just taken out.
    const [m] = await q<{ selection: string[]; agreed: string[]; collection_id: string; joined_at: Date }>("SELECT selection, agreed, collection_id, joined_at FROM members WHERE id = $1", [id]);
    await q("SELECT 1 FROM collections WHERE id = $1 FOR SHARE", [m.collection_id]);
    const definition = parseDefinition((await collectionById(q, m.collection_id))!.definition);
    const asked = await requestFor(q, { id, collectionId: m.collection_id, joinedAt: m.joined_at }, definition);
    if (asked?.id !== requestId.toLowerCase()) throw new Refusal(410, "closed", "This is no longer asked for.");
    const picked = b.accept ? parseKeys(definition, b.selection, "selection") : [];
    if (picked.some((key) => !asked.items.some((i) => i.key === key))) throw new InvalidInput("selection names something this request does not ask for.");
    const accepted = picked.filter((key) => key !== ROUTES || picked.includes(WORKOUT));
    if (b.accept && accepted.length === 0) throw new InvalidInput("selection is empty.");
    await q("INSERT INTO request_answers (org_id, request_id, member_id, accepted) VALUES ($1, $2, $3, $4)", [orgId, requestId, id, JSON.stringify(accepted)]);
    if (accepted.length > 0) {
      const grown = (keys: string[]) => JSON.stringify(items(definition).map((i) => i.key).filter((key) => keys.includes(key) || accepted.includes(key)));
      await q("UPDATE members SET selection = $2, agreed = $3 WHERE id = $1", [id, grown(m.selection), grown(m.agreed)]);
      for (const key of accepted) await emit(q, orgId, id, "member.item_added", key);
    }
    return connection(q, id);
  });
}

/** This person answered a survey. Their answers went to the business's server; a field that could hold one is refused. */
export function surveyDone(token: string, surveyId: string, body: unknown, now = Date.now()) {
  const b = object(body, ["round", "answeredAt"]);
  const answeredAt = moment(b.answeredAt, "answeredAt", now) ?? new Date(now);
  return withMember(token, async (q, orgId, id) => {
    const survey = await findSurvey(q, surveyId);
    const [m] = await q<{ collection_id: string; joined_at: Date }>("SELECT collection_id, joined_at FROM members WHERE id = $1", [id]);
    if (!survey || survey.collectionId !== m.collection_id || (survey.people && !survey.people.includes(id))) throw new Refusal(404, "no_survey", "That survey does not exist.");
    if (typeof b.round !== "string" || !wasAsked(survey, b.round, m.joined_at.getTime(), now)) throw new InvalidInput("round is not one this survey asked.");
    const added = await q("INSERT INTO survey_done (org_id, survey_id, member_id, round, answered_at) VALUES ($1, $2, $3, $4, $5) ON CONFLICT DO NOTHING RETURNING 1", [orgId, survey.id, id, b.round, answeredAt]);
    if (added.length > 0) await emit(q, orgId, id, "member.survey_answered", survey.title);
    return connection(q, id);
  });
}

const count = (v: unknown, max: number, name: string): number => {
  if (typeof v !== "number" || !Number.isInteger(v) || v < 0 || v > max) throw new InvalidInput(`${name} must be a whole number.`);
  return v;
};
const moment = (v: unknown, name: string, now: number): Date | null => {
  if (v === undefined || v === null) return null;
  // Epoch ms, as everywhere in the protocol; a phone's clock may run a little fast.
  if (typeof v !== "number" || !Number.isFinite(v) || v < 0 || v > now + 86_400_000) throw new InvalidInput(`${name} must be a time in milliseconds.`);
  return new Date(Math.min(v, now));
};
const short = (v: unknown, name: string, max: number): string | null => {
  if (v === undefined || v === null) return null;
  if (typeof v !== "string" || v.length > max || !/^[\w .()-]*$/.test(v)) throw new InvalidInput(`${name} must be a short text.`);
  return v;
};
export const SERVER_ERRORS = ["unauthorized", "unreachable", "error"] as const;

/**
 * What the phone sent to the business's server since the last check-in that
 * was answered. Repeating one (same `id`) counts once.
 */
export function checkIn(token: string, body: unknown, now = Date.now()) {
  const b = object(body, ["id", "types", "appVersion", "iosVersion", "backgroundRefresh", "readableSince", "serverError", "finished"]);
  if (!isUuid(b.id)) throw new InvalidInput("id must be a UUID.");
  if (!Array.isArray(b.types) || b.types.length > 300) throw new InvalidInput("types must be a list.");
  const types = b.types.map((value) => {
    const t = object(value, ["type", "records", "bytes", "lastSent", "empty"]);
    if (typeof t.type !== "string") throw new InvalidInput("Every entry needs a type.");
    if (t.empty !== undefined && typeof t.empty !== "boolean") throw new InvalidInput("empty must be true or false.");
    return { type: t.type, records: count(t.records ?? 0, 1e9, "records"), bytes: count(t.bytes ?? 0, 1e12, "bytes"), lastSent: moment(t.lastSent, "lastSent", now), empty: t.empty === true };
  });
  if (new Set(types.map((t) => t.type)).size < types.length) throw new InvalidInput("types names one twice.");
  const appVersion = short(b.appVersion, "appVersion", 40);
  const iosVersion = short(b.iosVersion, "iosVersion", 40);
  const readableSince = moment(b.readableSince, "readableSince", now);
  if (b.backgroundRefresh !== undefined && b.backgroundRefresh !== null && typeof b.backgroundRefresh !== "boolean") throw new InvalidInput("backgroundRefresh must be true or false.");
  if (b.serverError !== undefined && b.serverError !== null && !(SERVER_ERRORS as readonly unknown[]).includes(b.serverError)) throw new InvalidInput(`serverError must be one of ${SERVER_ERRORS.join(", ")}.`);
  const id = b.id;

  return withMember(token, async (q, orgId, memberId) => {
    const [m] = await q<{ selection: string[]; agreed: string[]; last_checkin_id: string | null; first_data_at: Date | null; state: string }>("SELECT selection, agreed, last_checkin_id, first_data_at, state FROM members WHERE id = $1", [memberId]);
    if (m.last_checkin_id === id.toLowerCase()) return connection(q, memberId);
    // Agreed, not selected: something sent just before it was turned off still counts.
    const unknown = types.find((t) => !m.agreed.includes(t.type));
    if (unknown) throw new InvalidInput(`${JSON.stringify(unknown.type.slice(0, 80))} is not something this person shares.`);

    const sent = types.filter((t) => t.records > 0);
    const silent: string[] = [];
    for (const t of types) {
      if (t.records > 0) {
        await q(
          `INSERT INTO member_types (org_id, member_id, type, last_sent_at) VALUES ($1, $2, $3, $4)
           ON CONFLICT (member_id, type) DO UPDATE SET last_sent_at = greatest(member_types.last_sent_at, EXCLUDED.last_sent_at), empty_since = NULL`,
          [orgId, memberId, t.type, t.lastSent ?? new Date(now)],
        );
        await q(
          `INSERT INTO member_days (org_id, member_id, day, type, records, bytes) VALUES ($1, $2, $3, $4, $5, $6)
           ON CONFLICT (member_id, day, type) DO UPDATE SET records = member_days.records + EXCLUDED.records, bytes = member_days.bytes + EXCLUDED.bytes`,
          [orgId, memberId, new Date(now).toISOString().slice(0, 10), t.type, t.records, t.bytes],
        );
      } else if (t.empty && m.selection.includes(t.type)) {
        // Only a type that did have readings can have gone silent: iOS never
        // says whether an empty answer means "none" or "not allowed".
        const changed = await q("UPDATE member_types SET empty_since = now() WHERE member_id = $1 AND type = $2 AND last_sent_at IS NOT NULL AND empty_since IS NULL RETURNING type", [memberId, t.type]);
        if (changed.length > 0) silent.push(t.type);
      } else {
        await q("UPDATE member_types SET empty_since = NULL WHERE member_id = $1 AND type = $2 AND empty_since IS NOT NULL", [memberId, t.type]);
      }
    }
    const lastSent = sent.length > 0 ? new Date(Math.max(...sent.map((t) => t.lastSent?.getTime() ?? now))) : null;
    const first = sent.length > 0 && m.first_data_at === null;
    await q(
      `UPDATE members SET last_checkin_at = now(), last_checkin_id = $2, last_sent_at = greatest(last_sent_at, $3), first_data_at = coalesce(first_data_at, CASE WHEN $3::timestamptz IS NULL THEN NULL ELSE now() END),
              app_version = $4, ios_version = $5, background_refresh = $6, readable_since = $7, server_error = $8
        WHERE id = $1`,
      [memberId, id, lastSent, appVersion, iosVersion, b.backgroundRefresh ?? null, readableSince, b.serverError ?? null],
    );
    const c = await collectionById(q, (await q<{ collection_id: string }>("SELECT collection_id FROM members WHERE id = $1", [memberId]))[0].collection_id);
    // Not while the server refuses: then the copy has not arrived.
    const finished = b.finished === true && b.serverError == null && m.state === "joined" && parseDefinition(c!.definition).cadence === "once";
    if (finished) await q("UPDATE members SET state = 'done' WHERE id = $1", [memberId]);
    await refreshStatus(q, orgId, memberId, now);
    if (first) await emit(q, orgId, memberId, "member.first_data");
    for (const type of silent) await emit(q, orgId, memberId, "member.check_access", type);
    if (finished) await emit(q, orgId, memberId, "member.done");
    return connection(q, memberId);
  });
}

/** What the page behind a fix-it link shows: which types, for which business. Never who. */
export async function readFix(code: string): Promise<{ business: string; types: string[]; status: string; appVersion: string | null; iosVersion: string | null } | null> {
  const [row] = await lookup<{ org_id: string; member_id: string }>("SELECT * FROM find_fix($1)", [sha256(normalizeCode(code))]);
  if (!row) return null;
  return inOrg(row.org_id, async (q) => {
    const org = await readOrg(q);
    const [m] = await q<{ status: string; state: string; app_version: string | null; ios_version: string | null }>("SELECT status, state, app_version, ios_version FROM members WHERE id = $1", [row.member_id]);
    if (!org || !m || hasEnded(org) || m.state === "left" || m.state === "removed") return null;
    const types = await q<{ type: string }>("SELECT type FROM member_types WHERE member_id = $1 AND empty_since IS NOT NULL ORDER BY type", [row.member_id]);
    return { business: org.name, types: types.map((t) => t.type), status: m.status, appVersion: m.app_version, iosVersion: m.ios_version };
  });
}
