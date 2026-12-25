// People in a collection: reading them, and everything that happens to one.
// Every function takes `q` from inOrg (db.ts), so it sees one business's rows.
// Server-only.

import { onAndroid } from "./help";
import type { QueryFn } from "../db";
import { type BusinessConfig, requireBusiness } from "./config";
import { type Definition, historyStart, items, itemName } from "./definition";
import { eventFor, NEEDS_HELP, statusOf, type Status, type StatusFacts } from "./status";
import { fixCode } from "./tokens";

export interface MemberType {
  type: string;
  access: "ok" | "probably_off" | "waiting";
  lastSent: number | null;
}

export interface Member {
  id: string;
  publicId: string;
  collectionId: string;
  personId: string;
  ref: string | null;
  name: string;
  /** As they typed it: nobody checked that it is theirs. */
  email: string;
  /** What to call them: their name, else their email, the business's ID, or ours. */
  label: string;
  status: Status;
  statusSince: number;
  covered: boolean;
  joinedAt: number;
  endedAt: number | null;
  firstDataAt: number | null;
  lastCheckInAt: number | null;
  lastSentAt: number | null;
  appVersion: string | null;
  /** "27.0" on an iPhone, "Android 17" on Android (onAndroid in help.ts). */
  iosVersion: string | null;
  backgroundRefresh: boolean | null;
  readableSince: number | null;
  serverError: string | null;
  pausedBy: "person" | "business" | null;
  consentVersion: string;
  types: MemberType[];
  /** Asked for, and not on their phone: its iOS is too old, or Android has no such type. */
  unavailable: string[];
  /** Agreed to when joining, and turned off since. */
  turnedOff: string[];
  /** Bytes for each of the last 14 days (UTC), oldest first. */
  days: number[];
  weekRecords: number;
  weekBytes: number;
}

type Row = Record<string, unknown> & { selection: string[]; agreed: string[]; unavailable: string[]; type_rows: { type: string; sent: number | null; empty: boolean }[] | null; day_rows: Record<string, number> | null };
const ms = (v: unknown): number | null => (v instanceof Date ? v.getTime() : null);
export const utcDay = (t: number): string => new Date(t).toISOString().slice(0, 10);

const SELECT = `
  SELECT m.*,
    (SELECT json_agg(json_build_object('type', t.type, 'sent', round(extract(epoch FROM t.last_sent_at) * 1000), 'empty', t.empty_since IS NOT NULL))
       FROM member_types t WHERE t.member_id = m.id) AS type_rows,
    (SELECT json_object_agg(d.day, d.bytes) FROM (SELECT day, sum(bytes) AS bytes FROM member_days
       WHERE member_id = m.id AND day > (now() AT TIME ZONE 'UTC')::date - 14 GROUP BY day) d) AS day_rows,
    (SELECT coalesce(sum(records), 0) FROM member_days WHERE member_id = m.id AND day > (now() AT TIME ZONE 'UTC')::date - 7) AS week_records,
    (SELECT coalesce(sum(bytes), 0) FROM member_days WHERE member_id = m.id AND day > (now() AT TIME ZONE 'UTC')::date - 7) AS week_bytes
  FROM members m`;

function toMember(r: Row): Member {
  const now = Date.now();
  const sent = new Map((r.type_rows ?? []).map((t) => [t.type, t]));
  return {
    id: r.id as string,
    publicId: r.public_id as string,
    collectionId: r.collection_id as string,
    personId: r.person_id as string,
    ref: r.ref as string | null,
    name: r.name as string,
    email: r.email as string,
    label: (r.name as string) || (r.email as string) || (r.ref as string | null) || (r.public_id as string),
    status: r.status as Status,
    statusSince: ms(r.status_since)!,
    covered: r.covered as boolean,
    joinedAt: ms(r.joined_at)!,
    endedAt: ms(r.ended_at),
    firstDataAt: ms(r.first_data_at),
    lastCheckInAt: ms(r.last_checkin_at),
    lastSentAt: ms(r.last_sent_at),
    appVersion: r.app_version as string | null,
    iosVersion: r.ios_version as string | null,
    backgroundRefresh: r.background_refresh as boolean | null,
    readableSince: ms(r.readable_since),
    serverError: r.server_error as string | null,
    pausedBy: r.paused_by as Member["pausedBy"],
    consentVersion: r.consent_version as string,
    types: r.selection.map((type) => {
      const t = sent.get(type);
      return { type, access: t?.empty ? "probably_off" : t?.sent ? "ok" : "waiting", lastSent: t?.sent == null ? null : Number(t.sent) };
    }),
    unavailable: r.unavailable,
    turnedOff: r.agreed.filter((key) => !r.selection.includes(key)),
    days: Array.from({ length: 14 }, (_, i) => Number(r.day_rows?.[utcDay(now - (13 - i) * 86_400_000)] ?? 0)),
    weekRecords: Number(r.week_records),
    weekBytes: Number(r.week_bytes),
  };
}

export async function memberById(q: QueryFn, id: string): Promise<Member | null> {
  const [row] = await q<Row>(`${SELECT} WHERE m.id = $1`, [id]);
  return row ? toMember(row) : null;
}

/** By our id (`mem_…`) or the business's own; the most recent when an ID was used again. */
export async function memberByRef(q: QueryFn, collectionId: string, ref: string): Promise<Member | null> {
  const [row] = await q<Row>(`${SELECT} WHERE m.collection_id = $1 AND (m.public_id = $2 OR m.ref = $2) ORDER BY m.public_id = $2 DESC, m.joined_at DESC LIMIT 1`, [collectionId, ref]);
  return row ? toMember(row) : null;
}

export const FILTERS = ["all", "help", "active", "paused", "waiting", "asked", "gone"] as const;
export type Filter = (typeof FILTERS)[number];
const FILTER_STATUSES: Record<Filter, readonly Status[] | null> = {
  all: ["active", "waiting", "quiet", "check_access", "limited", "server_refused", "paused", "done"],
  help: NEEDS_HELP,
  active: ["active", "done"],
  paused: ["paused"],
  waiting: ["waiting"],
  asked: ["asked"],
  gone: ["left", "removed"],
};

export interface Page {
  members: Member[];
  total: number;
}

/** One collection ($1), or with null every collection still running. */
const IN_SCOPE = `(m.collection_id = $1::uuid OR ($1::uuid IS NULL AND m.collection_id IN
  (SELECT id FROM collections WHERE status = 'open' AND (ends_at IS NULL OR ends_at > now()))))`;

export async function listMembers(
  q: QueryFn,
  collectionId: string | null,
  o: { filter?: Filter; status?: Status; search?: string; limit: number; offset: number },
): Promise<Page> {
  const statuses = o.status ? [o.status] : FILTER_STATUSES[o.filter ?? "all"];
  // LIKE's own wildcards are searched for as typed.
  const like = `%${(o.search ?? "").trim().toLowerCase().replace(/[\\%_]/g, "\\$&")}%`;
  const where = `WHERE ${IN_SCOPE} AND m.status = ANY($2) AND (lower(m.name) LIKE $3 OR m.email LIKE $3 OR lower(coalesce(m.ref, '')) LIKE $3)`;
  const params = [collectionId, statuses, like];
  // One connection, so one after the other.
  const rows = await q<Row>(
    `${SELECT} ${where} ORDER BY array_position(ARRAY['check_access','server_refused','quiet','limited'], m.status) NULLS LAST, m.last_sent_at DESC NULLS LAST, m.joined_at DESC, m.id LIMIT $4 OFFSET $5`,
    [...params, o.limit, o.offset],
  );
  const [{ n }] = await q<{ n: string }>(`SELECT count(*) AS n FROM members m ${where}`, params);
  return { members: rows.map(toMember), total: Number(n) };
}

export interface Overview {
  counts: Record<Filter, number>;
  byStatus: Partial<Record<Status, number>>;
  invited: number;
  lastSentAt: number | null;
  weekRecords: number;
  weekBytes: number;
  /** Bytes for each of the last 30 days (UTC), oldest first. */
  days: { day: string; bytes: number }[];
  /** People whose join fell in each of the last 12 weeks, running total, oldest first. */
  joined: { week: string; total: number }[];
}

export async function overview(q: QueryFn, collectionId: string | null): Promise<Overview> {
  const rows = await q<{ status: Status; n: string; last: Date | null }>(`SELECT m.status, count(*) AS n, max(m.last_sent_at) AS last FROM members m WHERE ${IN_SCOPE} GROUP BY m.status`, [collectionId]);
  const byStatus = Object.fromEntries(rows.map((r) => [r.status, Number(r.n)])) as Overview["byStatus"];
  const daily = await q<{ day: string; records: string; bytes: string }>(
    `SELECT d.day::text, sum(d.records) AS records, sum(d.bytes) AS bytes FROM member_days d JOIN members m ON m.id = d.member_id
      WHERE ${IN_SCOPE} AND d.day > (now() AT TIME ZONE 'UTC')::date - 30 GROUP BY d.day`,
    [collectionId],
  );
  const joined = await q<{ week: string; total: string }>(
    `SELECT w::date::text AS week, (SELECT count(*) FROM members m WHERE ${IN_SCOPE} AND m.state <> 'asked' AND m.joined_at < w + interval '7 days') AS total
       FROM generate_series(date_trunc('week', now()) - interval '11 weeks', date_trunc('week', now()), interval '1 week') w ORDER BY w`,
    [collectionId],
  );
  const [{ n: invited }] = await q<{ n: string }>(`SELECT count(*) AS n FROM invites m WHERE ${IN_SCOPE} AND kind = 'personal' AND revoked_at IS NULL`, [collectionId]);
  const now = Date.now();
  const byDay = new Map(daily.map((d) => [d.day, d]));
  const week = Array.from({ length: 7 }, (_, i) => byDay.get(utcDay(now - i * 86_400_000)));
  const last = rows.map((r) => r.last?.getTime() ?? 0).reduce((a, b) => Math.max(a, b), 0);
  return {
    counts: Object.fromEntries(FILTERS.map((f) => [f, (FILTER_STATUSES[f] ?? []).reduce((n, s) => n + (byStatus[s] ?? 0), 0)])) as Overview["counts"],
    byStatus,
    invited: Number(invited),
    lastSentAt: last || null,
    weekRecords: week.reduce((n, d) => n + Number(d?.records ?? 0), 0),
    weekBytes: week.reduce((n, d) => n + Number(d?.bytes ?? 0), 0),
    days: Array.from({ length: 30 }, (_, i) => {
      const day = utcDay(now - (29 - i) * 86_400_000);
      return { day, bytes: Number(byDay.get(day)?.bytes ?? 0) };
    }),
    joined: joined.map((j) => ({ week: j.week, total: Number(j.total) })),
  };
}

/** The last 30 days of each data type for one person: `bytes[type][day]`. */
export async function memberTypeDays(q: QueryFn, memberId: string): Promise<Record<string, { days: number[]; weekRecords: number }>> {
  const rows = await q<{ type: string; day: string; records: string }>("SELECT type, day::text, records FROM member_days WHERE member_id = $1 AND day > (now() AT TIME ZONE 'UTC')::date - 30", [memberId]);
  const now = Date.now();
  const days = Array.from({ length: 30 }, (_, i) => utcDay(now - (29 - i) * 86_400_000));
  const out: Record<string, { days: number[]; weekRecords: number }> = {};
  for (const r of rows) {
    const t = (out[r.type] ??= { days: days.map(() => 0), weekRecords: 0 });
    const i = days.indexOf(r.day);
    if (i < 0) continue;
    t.days[i] = Number(r.records);
    if (i >= 23) t.weekRecords += Number(r.records);
  }
  return out;
}

export interface HistoryEvent {
  id: string;
  type: string;
  detail: string;
  at: number;
}
export async function memberEvents(q: QueryFn, memberId: string): Promise<HistoryEvent[]> {
  const rows = await q<{ id: string; type: string; detail: string; created_at: Date }>("SELECT id, type, detail, created_at FROM events WHERE member_id = $1 ORDER BY created_at DESC LIMIT 30", [memberId]);
  return rows.map((r) => ({ id: r.id, type: r.type, detail: r.detail, at: r.created_at.getTime() }));
}

export interface Activity extends HistoryEvent {
  member: string;
  memberId: string;
  collectionId: string;
  iosVersion: string | null;
}
/** What happened last, to anyone. */
export async function recentActivity(q: QueryFn, limit: number): Promise<Activity[]> {
  const rows = await q<{ id: string; type: string; detail: string; created_at: Date; label: string; public_id: string; collection_id: string; ios_version: string | null }>(
    `SELECT e.id, e.type, e.detail, e.created_at, coalesce(nullif(m.name, ''), nullif(m.email, ''), m.ref, m.public_id) AS label, m.public_id, e.collection_id, m.ios_version
       FROM events e JOIN members m ON m.id = e.member_id ORDER BY e.created_at DESC LIMIT $1`,
    [limit],
  );
  return rows.map((r) => ({ id: r.id, type: r.type, detail: r.detail, at: r.created_at.getTime(), member: r.label, memberId: r.public_id, collectionId: r.collection_id, iosVersion: r.ios_version }));
}

export interface CollectionCounts {
  people: number;
  help: number;
  lastSentAt: number | null;
}
/** The people in each collection who joined and have not left, by the collection's id. */
export async function countByCollection(q: QueryFn): Promise<Map<string, CollectionCounts>> {
  const rows = await q<{ collection_id: string; people: string; help: string; last: Date | null }>(
    `SELECT collection_id, count(*) FILTER (WHERE status <> ALL($1)) AS people, count(*) FILTER (WHERE status = ANY($2)) AS help, max(last_sent_at) AS last
       FROM members GROUP BY collection_id`,
    [["asked", ...FILTER_STATUSES.gone!], NEEDS_HELP],
  );
  return new Map(rows.map((r) => [r.collection_id, { people: Number(r.people), help: Number(r.help), lastSentAt: ms(r.last) }]));
}

export const fixUrl = (c: BusinessConfig, memberId: string): string => `${c.base}/fix/${fixCode(c.secret, memberId)}`;

/** One person as the API and the webhooks give them. Never a reading: there is none here. */
export function memberJson(m: Member) {
  return {
    id: m.publicId,
    ref: m.ref,
    name: m.name || null,
    email: m.email || null,
    status: m.status,
    statusSince: m.statusSince,
    joinedAt: m.joinedAt,
    lastCheckIn: m.lastCheckInAt,
    lastSent: m.lastSentAt,
    covered: m.covered,
    types: m.types,
    unavailable: m.unavailable,
    turnedOff: m.turnedOff,
    userId: m.personId,
    fixUrl: fixUrl(requireBusiness(), m.id),
  };
}

/** Records what happened, and queues it for every webhook. */
export async function emit(q: QueryFn, orgId: string, memberId: string, type: string, detail = ""): Promise<void> {
  const m = await memberById(q, memberId);
  if (!m) return;
  const [event] = await q<{ id: string; created_at: Date }>(
    "INSERT INTO events (org_id, collection_id, member_id, type, detail) VALUES ($1, $2, $3, $4, $5) RETURNING id, created_at",
    [orgId, m.collectionId, memberId, type, detail],
  );
  const [collection] = await q<{ public_id: string }>("SELECT public_id FROM collections WHERE id = $1", [m.collectionId]);
  const payload = { id: event.id, type, createdAt: event.created_at.getTime(), collection: collection.public_id, ...(detail ? { detail } : {}), member: memberJson(m) };
  await q("INSERT INTO deliveries (org_id, webhook_id, event_id, payload) SELECT $1, w.id, $2, $3 FROM webhooks w", [orgId, event.id, JSON.stringify(payload)]);
}

/** Works out the status again after something changed, and reports the change. */
export async function refreshStatus(q: QueryFn, orgId: string, memberId: string, now = Date.now()): Promise<Status> {
  const [r] = await q<Record<string, unknown>>(
    `SELECT m.*, c.definition, EXISTS (SELECT 1 FROM member_types t WHERE t.member_id = m.id AND t.empty_since IS NOT NULL) AS some_empty
       FROM members m JOIN collections c ON c.id = m.collection_id WHERE m.id = $1`,
    [memberId],
  );
  const before = r.status as Status;
  const after = statusOf(
    {
      state: r.state as StatusFacts["state"],
      firstDataAt: ms(r.first_data_at),
      lastCheckInAt: ms(r.last_checkin_at),
      serverError: r.server_error as string | null,
      someTypeEmpty: r.some_empty as boolean,
      readableSince: ms(r.readable_since),
      wantedSince: historyStart((r.definition as Definition).history, ms(r.joined_at)!),
    },
    now,
  );
  if (after !== before) {
    await q("UPDATE members SET status = $2, status_since = now() WHERE id = $1", [memberId, after]);
    const event = eventFor(before, after);
    // A type going silent is reported per type, by the check-in that says so.
    if (event && event !== "member.check_access") await emit(q, orgId, memberId, event);
  }
  return after;
}

type Change = "approve" | "pause" | "resume" | "leave" | "remove";

/** What the person (from their phone) or the business (from the console or API) does. Doing it twice is harmless. */
export async function changeMember(q: QueryFn, orgId: string, memberId: string, change: Change, by: "person" | "business"): Promise<boolean> {
  const [m] = await q<{ state: StatusFacts["state"]; paused_by: string | null }>("SELECT state, paused_by FROM members WHERE id = $1 FOR UPDATE", [memberId]);
  if (!m || m.state === "left" || m.state === "removed") return false;
  if (change === "approve" && m.state === "asked" && by === "business") {
    // joined_at stays when they asked: that is what their history counts back from.
    await q("UPDATE members SET state = 'joined' WHERE id = $1", [memberId]);
  } else if (change === "pause" && m.state === "joined") {
    await q("UPDATE members SET state = 'paused', paused_by = $2 WHERE id = $1", [memberId, by]);
  } else if (change === "resume" && m.state === "paused" && m.paused_by === by) {
    // Whoever paused resumes: a business cannot restart what a person stopped.
    // Its silence while paused was asked for, so it does not count as quiet.
    await q("UPDATE members SET state = 'joined', paused_by = NULL, last_checkin_at = CASE WHEN last_checkin_at IS NULL THEN NULL ELSE now() END WHERE id = $1", [memberId]);
  } else if (change === "leave" || change === "remove") {
    // Someone who only asked was never there for a message sent meanwhile.
    await q("UPDATE members SET state = $2, joined_at = CASE WHEN state = 'asked' THEN now() ELSE joined_at END, ended_at = now(), paused_by = NULL WHERE id = $1", [memberId, change === "leave" ? "left" : "removed"]);
  } else {
    return false;
  }
  await refreshStatus(q, orgId, memberId);
  if (change === "approve" || change === "leave" || change === "remove") await q("SELECT rebalance($1)", [orgId]);
  await emit(q, orgId, memberId, { approve: "member.joined", pause: "member.paused", resume: "member.resumed", leave: "member.left", remove: "member.removed" }[change], change === "approve" ? "" : by);
  return true;
}

export const EVENT_LABELS: Record<string, string> = {
  "member.asked": "Asked to join",
  "member.joined": "Joined",
  "member.first_data": "First data arrived",
  "member.check_access": "Marked “Check Health access”",
  "member.quiet": "Went quiet",
  "member.server_refused": "Your server refused the phone",
  "member.limited": "iPhone shares less history than asked",
  "member.recovered": "Data is back",
  "member.paused": "Paused",
  "member.resumed": "Resumed",
  "member.item_off": "Turned off",
  "member.item_on": "Turned on",
  "member.item_added": "Also shares",
  "member.survey_answered": "Answered",
  "member.done": "Sent their one copy",
  "member.left": "Left",
  "member.removed": "Removed",
};

/** `version` is what the person's phone runs, as they last checked in. */
export function eventLabel(e: HistoryEvent, version: string | null): string {
  if (e.type === "member.limited" && onAndroid(version)) return "Phone shares less history than asked";
  const label = EVENT_LABELS[e.type] ?? e.type;
  if (e.type === "member.check_access" && e.detail) return `${itemName(e.detail)} stopped arriving`;
  if (e.type === "member.item_off" || e.type === "member.item_on") return `${itemName(e.detail)} turned ${e.type === "member.item_on" ? "back on" : "off"} by them`;
  if (e.type === "member.item_added") return `Also shares ${itemName(e.detail)}`;
  if (e.type === "member.survey_answered") return `Answered “${e.detail}”`;
  if ((e.type === "member.paused" || e.type === "member.resumed") && e.detail) return `${label} by ${e.detail === "person" ? "them" : "you"}`;
  return label;
}

export const typeCount = (d: Definition): number => items(d).length;
