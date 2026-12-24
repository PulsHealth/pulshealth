// What a business sends the people in a collection: messages, surveys and
// requests for more data (043_business_inbox.sql). The phone asks for all of it
// at once when `inboxAt` changed. What people answer to a survey never comes
// here, only that they did. Every function takes `q` from inOrg. Server-only.

import type { QueryFn } from "../db";
import { isUuid } from "../uuid";
import { type Collection, collectionById, isOver, type Org } from "./collections";
import { type Definition, InvalidInput, items, type More, narrow, parseDefinition, typesOf, widen, WORKOUT } from "./definition";
import { askedRounds, canNotice, dayOver, hasSurveys, isOneTap, joinedRound, parseQuestions, parseSchedule, type Question, type Round, roundsFor, type Schedule, scheduleLabel } from "./surveys";

const HERE = "('joined', 'paused', 'done')";
const ms = (v: unknown): number | null => (v instanceof Date ? v.getTime() : null);

/** Tells every phone of the collection to look again; always a later moment than the last. */
const changed = (q: QueryFn, collectionId: string) =>
  q("UPDATE collections SET inbox_at = greatest(date_trunc('milliseconds', clock_timestamp()), inbox_at + interval '1 millisecond') WHERE id = $1", [collectionId]);

export interface Person {
  id: string;
  publicId: string;
  label: string;
}
/** Everyone still connected, by name. */
export async function peopleOf(q: QueryFn, collectionId: string, limit = 1000): Promise<Person[]> {
  const rows = await q<{ id: string; public_id: string; label: string }>(
    `SELECT id, public_id, coalesce(nullif(name, ''), nullif(email, ''), ref, public_id) AS label FROM members WHERE collection_id = $1 AND state IN ${HERE} ORDER BY lower(coalesce(nullif(name, ''), nullif(email, ''), ref, public_id)), id LIMIT $2`,
    [collectionId, limit],
  );
  return rows.map((r) => ({ id: r.id, publicId: r.public_id, label: r.label }));
}

/** The members chosen by their `mem_` ids, or null for everyone. */
async function chosen(q: QueryFn, collectionId: string, people: string[] | null): Promise<string[] | null> {
  if (people === null) return null;
  const wanted = [...new Set(people)];
  if (wanted.length === 0) throw new InvalidInput("Choose at least one person.");
  const rows = await q<{ id: string }>(`SELECT id FROM members WHERE collection_id = $1 AND public_id = ANY($2) AND state IN ${HERE}`, [collectionId, wanted]);
  if (rows.length < wanted.length) throw new InvalidInput("Someone you chose has left. Choose again.");
  return rows.map((r) => r.id);
}
function open(c: Collection) {
  if (isOver(c)) throw new InvalidInput("That collection is closed.");
}

// ── messages ───────────────────────────────────────────────────────────────

export const MESSAGE_MAX = 2000;
export interface Message {
  id: string;
  collectionId: string;
  text: string;
  sentAt: number;
  /** The name of the one it went to, or how many. */
  to: string | number;
  everyone: boolean;
}

export async function sendMessage(q: QueryFn, org: Org, c: Collection, text: string, people: string[] | null): Promise<void> {
  open(c);
  const clean = text.replaceAll("\r\n", "\n").replace(/[\u0000-\u0009\u000b-\u001f\u007f]+/g, " ").trim();
  if (!clean) throw new InvalidInput("Write a message.");
  if (clean.length > MESSAGE_MAX) throw new InvalidInput(`Keep it under ${MESSAGE_MAX.toLocaleString("en-US")} characters.`);
  const to = await chosen(q, c.id, people);
  if (to === null && (await peopleOf(q, c.id, 1)).length === 0) throw new InvalidInput("Nobody has joined yet.");
  await q("INSERT INTO messages (org_id, collection_id, text, people) VALUES ($1, $2, $3, $4)", [org.id, c.id, clean, to]);
  await changed(q, c.id);
}

export async function listMessages(q: QueryFn, limit: number, offset: number): Promise<{ messages: Message[]; total: number }> {
  const rows = await q<Record<string, unknown>>(
    `SELECT s.*, CASE WHEN s.people IS NULL THEN (SELECT count(*) FROM members m WHERE m.collection_id = s.collection_id AND m.state <> 'asked' AND m.joined_at <= s.sent_at AND (m.ended_at IS NULL OR m.ended_at > s.sent_at)) ELSE cardinality(s.people) END AS n,
            CASE WHEN cardinality(s.people) = 1 THEN (SELECT coalesce(nullif(m.name, ''), nullif(m.email, ''), m.ref, m.public_id) FROM members m WHERE m.id = s.people[1]) END AS one
       FROM messages s ORDER BY s.sent_at DESC, s.id LIMIT $1 OFFSET $2`,
    [limit, offset],
  );
  const [{ n }] = await q<{ n: string }>("SELECT count(*) AS n FROM messages");
  return {
    total: Number(n),
    messages: rows.map((r) => ({ id: r.id as string, collectionId: r.collection_id as string, text: r.text as string, sentAt: ms(r.sent_at)!, to: (r.one as string | null) ?? Number(r.n), everyone: r.people === null })),
  };
}

export async function deleteMessage(q: QueryFn, id: string): Promise<void> {
  const [row] = isUuid(id) ? await q<{ collection_id: string }>("DELETE FROM messages WHERE id = $1 RETURNING collection_id", [id]) : [];
  if (row) await changed(q, row.collection_id);
}

// ── surveys ────────────────────────────────────────────────────────────────

export interface Survey {
  id: string;
  collectionId: string;
  title: string;
  questions: Question[];
  schedule: Schedule;
  /** Members it is for, or null for everyone. */
  people: string[] | null;
  createdAt: number;
  stoppedAt: number | null;
  remindedAt: number | null;
}
const toSurvey = (r: Record<string, unknown>): Survey => ({
  id: r.id as string,
  collectionId: r.collection_id as string,
  title: r.title as string,
  questions: r.questions as Question[],
  schedule: r.schedule as Schedule,
  people: r.people as string[] | null,
  createdAt: ms(r.created_at)!,
  stoppedAt: ms(r.stopped_at),
  remindedAt: ms(r.reminded_at),
});

export interface SurveyInput {
  title: string;
  questions: unknown;
  schedule: unknown;
  /** `mem_` ids, or null for everyone. */
  people: string[] | null;
}
export const NEEDS_TEAM = "Surveys are part of Team and Organization.";
const MAX_RUNNING = 20;

/** Checks one without saving it, so the server is only asked about a survey that can start. */
export function parseSurvey(org: Org, c: Collection, input: SurveyInput) {
  if (!hasSurveys(org.plan)) throw new InvalidInput(NEEDS_TEAM);
  open(c);
  const title = input.title.replace(/[\u0000-\u001f\u007f]+/g, " ").trim();
  if (!title || title.length > 120) throw new InvalidInput("Give it a title of up to 120 characters.");
  const questions = parseQuestions(input.questions);
  const schedule = parseSchedule(input.schedule);
  if (schedule.when && !canNotice(schedule.when, items(parseDefinition(c.definition)))) throw new InvalidInput("People in this collection do not share the data that would tell. Choose something else to ask after.");
  if (schedule.lockScreen && (schedule.when?.kind === "anytime" || !isOneTap(questions))) schedule.lockScreen = false;
  return { title, questions, schedule };
}

export async function startSurvey(q: QueryFn, org: Org, c: Collection, input: SurveyInput): Promise<string> {
  const s = parseSurvey(org, c, input);
  const [{ n }] = await q<{ n: string }>("SELECT count(*) AS n FROM surveys WHERE collection_id = $1 AND stopped_at IS NULL", [c.id]);
  if (Number(n) >= MAX_RUNNING) throw new InvalidInput(`A collection can have ${MAX_RUNNING} surveys at a time. Stop one first.`);
  const people = await chosen(q, c.id, input.people);
  if (people !== null && s.schedule.repeat === "joining") throw new InvalidInput("A survey for new people goes to everyone who joins.");
  const [{ id }] = await q<{ id: string }>("INSERT INTO surveys (org_id, collection_id, title, questions, schedule, people) VALUES ($1, $2, $3, $4, $5, $6) RETURNING id", [
    org.id, c.id, s.title, JSON.stringify(s.questions), JSON.stringify(s.schedule), people,
  ]);
  await changed(q, c.id);
  return id;
}

export async function findSurvey(q: QueryFn, id: string): Promise<Survey | null> {
  const [r] = isUuid(id) ? await q("SELECT * FROM surveys WHERE id = $1", [id]) : [];
  return r ? toSurvey(r) : null;
}

export async function stopSurvey(q: QueryFn, id: string): Promise<void> {
  const [row] = isUuid(id) ? await q<{ collection_id: string }>("UPDATE surveys SET stopped_at = now() WHERE id = $1 AND stopped_at IS NULL RETURNING collection_id", [id]) : [];
  if (row) await changed(q, row.collection_id);
}

const REMIND_AGAIN_MS = 20 * 3_600_000;
export const canRemind = (s: Survey, now = Date.now()): boolean => s.stoppedAt === null && (s.remindedAt === null || s.remindedAt < now - REMIND_AGAIN_MS);
export async function remindSurvey(q: QueryFn, id: string): Promise<void> {
  const s = await findSurvey(q, id);
  if (!s || s.stoppedAt !== null) throw new InvalidInput("That survey was stopped.");
  if (s.schedule.when) throw new InvalidInput("Nobody here knows who was asked, so nobody can be reminded.");
  if (!canRemind(s)) throw new InvalidInput("They were reminded today. Try again tomorrow.");
  await q("UPDATE surveys SET reminded_at = date_trunc('milliseconds', now()) WHERE id = $1", [id]);
  await changed(q, s.collectionId);
}

export interface Asked {
  member: string;
  label: string;
  answeredAt: number | null;
}
/** Who a round was for, those who have not answered first. For `joined`, everyone who joined since. */
export async function askedPeople(q: QueryFn, s: Survey, round: Round | null): Promise<Asked[]> {
  const joining = s.schedule.repeat === "joining";
  if (!joining && round === null) return [];
  // As roundsFor has it, so nobody counts as asked who never was.
  const before = joining ? null : new Date(dayOver(s.schedule.repeat === "once" ? round!.due : round!.round));
  const rows = await q<{ public_id: string; label: string; answered_at: Date | null }>(
    `SELECT m.public_id, coalesce(nullif(m.name, ''), nullif(m.email, ''), m.ref, m.public_id) AS label, d.answered_at
       FROM members m LEFT JOIN survey_done d ON d.member_id = m.id AND d.survey_id = $1 AND d.round = $2
      WHERE m.collection_id = $3 AND ($4::uuid[] IS NULL OR m.id = ANY($4)) AND (d.answered_at IS NOT NULL OR (m.state IN ('joined', 'done')
            AND ($5::timestamptz IS NULL OR m.joined_at < $5) AND ($6::timestamptz IS NULL OR m.joined_at >= $6)))
      ORDER BY d.answered_at DESC NULLS FIRST, lower(coalesce(nullif(m.name, ''), nullif(m.email, ''), m.ref, m.public_id)), m.id`,
    [s.id, joining ? "joined" : round!.round, s.collectionId, s.people, before, joining ? new Date(s.createdAt) : null],
  );
  return rows.map((r) => ({ member: r.public_id, label: r.label, answeredAt: ms(r.answered_at) }));
}

export interface SurveyRow extends Survey {
  round: Round | null;
  asked: number;
  answered: number;
}
export async function listSurveys(q: QueryFn): Promise<SurveyRow[]> {
  const rows = (await q("SELECT * FROM surveys ORDER BY stopped_at IS NOT NULL, created_at DESC LIMIT 200")).map(toSurvey);
  const out: SurveyRow[] = [];
  for (const s of rows) {
    const round = askedRounds(s.schedule)[0] ?? null;
    const people = await askedPeople(q, s, round);
    out.push({ ...s, round, asked: people.length, answered: people.filter((p) => p.answeredAt !== null).length });
  }
  return out;
}

// ── more data ──────────────────────────────────────────────────────────────

export interface MoreRequest {
  id: string;
  note: string;
  keys: string[];
  createdAt: number;
  withdrawnAt: number | null;
  yes: number;
  no: number;
  waiting: number;
}

/** Asks everyone who joined for more. The collection has it from now on, so new people are asked when they join. */
export async function askForMore(q: QueryFn, org: Org, c: Collection, more: More, note: string): Promise<void> {
  open(c);
  const definition = parseDefinition(c.definition);
  if (definition.cadence !== "ongoing") throw new InvalidInput("People sent this collection one copy. Create a new collection to ask for more.");
  if (c.members === 0) throw new InvalidInput("Nobody has joined yet, so you can change what is collected.");
  if (typesOf(more).length === 0) throw new InvalidInput("Choose at least one data type.");
  const clean = note.replace(/[\u0000-\u001f\u007f]+/g, " ").trim();
  if (clean.length > 300) throw new InvalidInput("Keep the reason under 300 characters.");
  // As an edit to the collection does: a join in progress finishes first.
  await q("SELECT 1 FROM collections WHERE id = $1 FOR UPDATE", [c.id]);
  const wide = widen(parseDefinition((await collectionById(q, c.id))!.definition), more);
  await q("UPDATE collections SET definition = $2 WHERE id = $1", [c.id, JSON.stringify(wide.definition)]);
  await q("INSERT INTO requests (org_id, collection_id, note, keys) VALUES ($1, $2, $3, $4)", [org.id, c.id, clean, JSON.stringify(wide.keys)]);
  await changed(q, c.id);
}

export async function listRequests(q: QueryFn, collectionId: string): Promise<MoreRequest[]> {
  const rows = await q<Record<string, unknown>>(
    `SELECT r.*, (SELECT count(*) FROM request_answers a WHERE a.request_id = r.id AND a.accepted <> '[]') AS yes,
            (SELECT count(*) FROM request_answers a WHERE a.request_id = r.id AND a.accepted = '[]') AS no,
            (SELECT count(*) FROM members m WHERE m.collection_id = r.collection_id AND m.state IN ${HERE} AND m.joined_at < r.created_at
               AND NOT EXISTS (SELECT 1 FROM request_answers a WHERE a.request_id = r.id AND a.member_id = m.id)) AS waiting
       FROM requests r WHERE r.collection_id = $1 ORDER BY r.created_at DESC LIMIT 50`,
    [collectionId],
  );
  return rows.map((r) => ({ id: r.id as string, note: r.note as string, keys: r.keys as string[], createdAt: ms(r.created_at)!, withdrawnAt: ms(r.withdrawn_at), yes: Number(r.yes), no: Number(r.no), waiting: Number(r.waiting) }));
}

/** Stops asking. Whoever said yes goes on sharing; what nobody shares leaves the collection. */
export async function withdrawRequest(q: QueryFn, id: string): Promise<void> {
  const [found] = isUuid(id) ? await q<{ collection_id: string }>("SELECT collection_id FROM requests WHERE id = $1", [id]) : [];
  if (!found) return;
  // The collection first, as everywhere else, so a join and this cannot wait for each other.
  await q("SELECT 1 FROM collections WHERE id = $1 FOR UPDATE", [found.collection_id]);
  const [r] = await q<{ keys: string[] }>("UPDATE requests SET withdrawn_at = now() WHERE id = $1 AND withdrawn_at IS NULL RETURNING keys", [id]);
  if (!r) return;
  const shared = await q<{ key: string }>("SELECT DISTINCT k AS key FROM members m, jsonb_array_elements_text(m.agreed) k WHERE m.collection_id = $1 AND k = ANY($2)", [found.collection_id, r.keys]);
  const unused = r.keys.filter((key) => !shared.some((s) => s.key === key));
  const c = (await collectionById(q, found.collection_id))!;
  if (unused.length > 0) await q("UPDATE collections SET definition = $2 WHERE id = $1", [c.id, JSON.stringify(narrow(parseDefinition(c.definition), unused))]);
  await changed(q, c.id);
}

/** The request one member has not answered yet, the first asked first. */
export async function requestFor(q: QueryFn, member: { id: string; collectionId: string; joinedAt: Date }, definition: Definition) {
  const rows = await q<{ id: string; note: string; keys: string[] }>(
    `SELECT r.id, r.note, r.keys FROM requests r WHERE r.collection_id = $1 AND r.withdrawn_at IS NULL AND r.created_at > $3
        AND NOT EXISTS (SELECT 1 FROM request_answers a WHERE a.request_id = r.id AND a.member_id = $2) ORDER BY r.created_at LIMIT 1`,
    [member.collectionId, member.id, member.joinedAt],
  );
  if (rows.length === 0) return null;
  const { id, note, keys } = rows[0];
  const asked = items(definition).filter((i) => keys.includes(i.key));
  const has = (key: string) => asked.some((i) => i.key === key);
  const aggregates = (definition.aggregates ?? []).filter((a) => has(`aggregate:${a}`));
  return {
    id,
    note,
    items: asked,
    types: definition.types.filter(has),
    daily: definition.daily.filter((t) => has(`daily:${t}`)),
    ...(aggregates.length > 0 && { aggregates }),
    // How to send workouts, when they are among what is asked.
    workouts: has(WORKOUT) ? definition.workouts : [],
  };
}

// ── what one phone gets ────────────────────────────────────────────────────

export async function inboxFor(q: QueryFn, org: Org, memberId: string, now = Date.now()) {
  const [m] = await q<{ id: string; collection_id: string; state: string; joined_at: Date }>("SELECT id, collection_id, state, joined_at FROM members WHERE id = $1", [memberId]);
  const c = (await collectionById(q, m.collection_id))!;
  if (m.state === "asked") return { inboxAt: c.inboxAt, messages: [], request: null, surveys: [] };
  const messages = await q<{ id: string; text: string; sent_at: Date }>(
    "SELECT id, text, sent_at FROM messages WHERE collection_id = $1 AND sent_at >= $3 AND (people IS NULL OR $2 = ANY(people)) ORDER BY sent_at DESC, id LIMIT 100",
    [c.id, m.id, m.joined_at],
  );
  const surveys = hasSurveys(org.plan) && m.state !== "paused" ? (await q("SELECT * FROM surveys WHERE collection_id = $1 AND stopped_at IS NULL AND (people IS NULL OR $2 = ANY(people)) ORDER BY created_at, id", [c.id, m.id])).map(toSurvey) : [];
  const done = await q<{ survey_id: string; round: string; answered_at: Date }>("SELECT survey_id, round, answered_at FROM survey_done WHERE member_id = $1", [m.id]);
  return {
    inboxAt: c.inboxAt,
    messages: messages.map((x) => ({ id: x.id, text: x.text, sentAt: x.sent_at.getTime() })),
    request: await requestFor(q, { id: m.id, collectionId: c.id, joinedAt: m.joined_at }, parseDefinition(c.definition)),
    surveys: surveys
      .map((s) => ({
        id: s.id,
        title: s.title,
        questions: s.questions,
        repeats: scheduleLabel(s.schedule, true),
        rounds: roundsFor(s.schedule, { joinedAt: m.joined_at.getTime(), sentAt: s.createdAt, done: Object.fromEntries(done.filter((d) => d.survey_id === s.id).map((d) => [d.round, d.answered_at.getTime()])) }, now),
        remindedAt: s.remindedAt,
        // The phone notices it and names the round itself. It answers to the
        // business's server only: `done` here would say what happened to them.
        ...(s.schedule.when && { when: s.schedule.when, lockScreen: s.schedule.lockScreen === true }),
      }))
      .filter((s) => s.when || s.rounds.length > 0),
  };
}

/** Whether `round` is one this survey asked, so a phone cannot make one up. */
export function wasAsked(s: Survey, round: string, joinedAt: number, now = Date.now()): boolean {
  if (s.schedule.repeat === "joining") return round === joinedRound(s.schedule, joinedAt).round;
  // A day ahead of here is today somewhere.
  return askedRounds(s.schedule, now + 86_400_000).some((r) => r.round === round);
}
