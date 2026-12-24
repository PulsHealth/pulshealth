import { amount, type Fn } from "../business/definition";
import { CATALOG, typeByIdentifier } from "../catalog";

export const COLLECTION_TYPES = CATALOG.filter(t => t.kind === "quantity" || t.kind === "category");
/**
 * How long each value of an aggregate is for, and of which device. A day and all
 * devices are never written out: requests and apps from before the others have
 * neither field, and what they send and store stays the same.
 */
export const INTERVALS = ["hour", "week", "month"] as const;
export const DEVICES = ["watch", "iphone"] as const;
interface Series { interval?: (typeof INTERVALS)[number]; devices?: (typeof DEVICES)[number] }
export interface CollectionMetric extends Series { type: string; function: string; required: boolean; unit: string | null }
/** Tells apart two values asked of one type. */
export const metricKey = (m: Pick<CollectionMetric, "type" | "function"> & Series): string =>
  [m.type, m.function, m.interval, m.devices].filter(Boolean).join(":");
/** What is sent of a type, as the app says it. */
export function metricText(m: Pick<CollectionMetric, "function"> & Series): string {
  if (m.function === "raw") return "Every reading";
  const period = m.interval ?? "day";
  const text = m.function === "duration" ? `Time covered each ${period}` : amount({ fn: m.function as Fn, period });
  return text + (m.devices ? ` from ${m.devices === "watch" ? "Apple Watch" : "iPhone"}` : "");
}
function series(v: Record<string, unknown>): Series {
  const read = <T extends string>(value: unknown, name: string, known: readonly T[], usual: string): T | undefined => {
    if (value === undefined || value === null || (value === usual && v.function !== "raw")) return undefined;
    if (v.function === "raw" || !known.includes(value as T)) throw new Error(`Unsupported ${name}.`);
    return value as T;
  };
  const interval = read(v.interval, "period", INTERVALS, "day"), devices = read(v.devices, "device", DEVICES, "all");
  return { ...(interval && { interval }), ...(devices && { devices }) };
}
const HOUR = 3_600_000;
/** The shortest and longest an aggregate's period can be, with slack for a clock change. */
const SPANS = { hour: [HOUR / 2, 2 * HOUR], day: [23 * HOUR, 25 * HOUR], week: [167 * HOUR, 169 * HOUR], month: [671 * HOUR, 745 * HOUR] } as const;
export interface RequestDefinition {
  title: string; organizer: string; kind: "general" | "group" | "study";
  purpose: string; contact: string; consentText: string;
  mode: "once" | "ongoing"; historyDays: number; durationDays: number; retentionDays: number;
  startAt?: number; endAt?: number;
  metrics: CollectionMetric[];
}
export interface CollectionRequest extends RequestDefinition { id: string; version: number; status: string; listing: string }
export interface Enrollment {
  id: string; request: CollectionRequest; status: string; metrics: CollectionMetric[];
  start: number; end: number; generation: number; lastReceived: number | null; consentedAt: number;
}
/**
 * The end of a request that has none: the last millisecond accepted. The app
 * reads the same number (`CollectionRequest.noEnd`), and a version that does not
 * know it shows the year 9999, so nobody agrees to less than they get.
 */
export const NO_END = 253402300799999;
/** When a request with its own dates collects. `openEnd` suits whoever reads it. */
export function periodText(startAt: number, endAt: number, openEnd: string): string {
  const start = new Date(startAt).toLocaleString();
  return endAt === NO_END ? `From ${start}, ${openEnd}` : `From ${start} to ${new Date(endAt).toLocaleString()}`;
}
/**
 * How long PulsHealth keeps what arrives when a request sets no time: a hundred
 * years, so everything that counts days goes on counting. The app reads the same
 * number (`CollectionRequest.openRetention`), and a version that does not know it
 * shows the days, so nobody agrees to less than they get.
 */
export const OPEN_RETENTION = 36500;
export function retentionText(days: number): string {
  return days === OPEN_RETENTION ? "Kept for: not specified" : `Retained for ${days} days after receipt`;
}
/**
 * What the app writes where whoever asks left out what it is for
 * (`DataRequest.notGiven`): a request always has every field.
 */
export const NOT_GIVEN = "Not given";
export interface CollectionList { requests: CollectionRequest[]; enrollments: Enrollment[] }
export function object(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Expected an object.");
  return value as Record<string, unknown>;
}
function string(value: unknown, name: string, max: number, required = true): string {
  if (typeof value !== "string" || value.trim().length > max || (required && !value.trim())) throw new Error(`Check ${name}.`);
  return value.trim();
}
function integer(value: unknown, name: string, max: number): number {
  if (typeof value !== "number" || !Number.isInteger(value) || value < 1 || value > max) throw new Error(`Check ${name} (1–${max}).`);
  return value;
}
export function metrics(value: unknown): CollectionMetric[] {
  if (!Array.isArray(value) || !value.length || value.length > 30) throw new Error("Choose 1–30 metrics.");
  const result = value.map(v => {
    const m = object(v), t = typeByIdentifier(String(m.type));
    if (!t || !COLLECTION_TYPES.includes(t)) throw new Error("Unsupported metric.");
    if (m.function !== "raw" && !t.allowedAggregateFunctions.some(f => f === m.function)) throw new Error("Unsupported aggregate.");
    if (typeof m.required !== "boolean") throw new Error("Choose required or optional.");
    return { type: t.identifier, function: String(m.function), required: m.required, unit: m.function === "duration" ? "s" : t.unit, ...series(m) };
  });
  if (new Set(result.map(metricKey)).size !== result.length) throw new Error("Remove duplicate metrics.");
  return result;
}
export function definition(value: unknown): RequestDefinition {
  const v = object(value);
  if (!["general", "group", "study"].includes(String(v.kind)) || !["once", "ongoing"].includes(String(v.mode))) throw new Error("Choose a request type and collection mode.");
  const dated = v.startAt !== undefined || v.endAt !== undefined;
  if (dated && (v.mode !== "ongoing" || ![v.startAt, v.endAt].every(n => typeof n === "number" && Number.isSafeInteger(n) && n >= 0 && n <= NO_END)
    || Number(v.endAt) <= Number(v.startAt) || Number(v.endAt) <= Date.now())) {
    throw new Error("Choose a start and end date, with the end after the start and in the future.");
  }
  const asked = metrics(v.metrics);
  // Only whole periods are sent, and the first starts at the first midnight inside the dates.
  const days = dated ? (Number(v.endAt) - Number(v.startAt)) / (24 * HOUR) : Number(v.historyDays) + (v.mode === "ongoing" ? Number(v.durationDays) : 0);
  for (const [interval, least, word] of [["month", 32, "monthly"], ["week", 8, "weekly"]] as const) {
    if (days < least && asked.some(m => m.interval === interval)) throw new Error(`Choose at least ${least} days for a ${word} value.`);
  }
  return {
    ...(dated ? { startAt: Number(v.startAt), endAt: Number(v.endAt) } : {}),
    title: string(v.title, "title", 120), organizer: string(v.organizer, "organizer", 120),
    kind: v.kind as RequestDefinition["kind"], mode: v.mode as RequestDefinition["mode"],
    purpose: string(v.purpose, "purpose", 2000), contact: string(v.contact, "contact", 254),
    consentText: string(v.consentText, "consent details", 5000),
    historyDays: integer(v.historyDays, "history days", 3650), durationDays: integer(v.durationDays, "duration days", 365),
    retentionDays: v.retentionDays === OPEN_RETENTION ? OPEN_RETENTION : integer(v.retentionDays, "retention days", 365),
    metrics: asked,
  };
}
export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function uuid(v: unknown): string { if (typeof v !== "string" || !UUID.test(v)) throw new Error("Invalid identifier."); return v; }

/** Allowlist the collection envelope; profile, device, source and arbitrary metadata never enter storage. */
export function batch(value: unknown) {
  const v = object(value);
  const batchID = uuid(v.batchID);
  if (!Array.isArray(v.records) || v.records.length > 5000 || !Array.isArray(v.deletions) || v.deletions.length > 5000) throw new Error("Invalid batch size.");
  const records = v.records.map(input => {
    const r = object(input), t = typeByIdentifier(String(r.type));
    if (!t || !COLLECTION_TYPES.includes(t)) throw new Error("Unsupported record type.");
    if (Object.keys(r).some(k => !["key", "type", "function", "start", "end", "value", "category", "unit", "interval", "devices"].includes(k))) throw new Error("Unexpected record field.");
    if (r.function !== "raw" && !t.allowedAggregateFunctions.some(f => f === r.function)) throw new Error("Unsupported function.");
    if (![r.start, r.end].every(n => typeof n === "number" && Number.isSafeInteger(n) && n >= 0) || Number(r.end) < Number(r.start)) throw new Error("Invalid dates.");
    const of = series(r), [least, most] = SPANS[of.interval ?? "day"], span = Number(r.end) - Number(r.start);
    if (r.function !== "raw" && (span < least || span > most)) throw new Error("Aggregates must contain a complete period.");
    const unit = r.function === "duration" ? "s" : t.unit;
    if ((r.unit ?? null) !== unit) throw new Error("Non-canonical unit.");
    if (t.kind === "category") {
      if (r.function !== "raw" || !Number.isSafeInteger(r.category) || r.value != null) throw new Error("Invalid category.");
    } else if (r.category != null || !(typeof r.value === "number" && Number.isFinite(r.value) || r.value === null && r.function !== "raw")) throw new Error("Invalid quantity.");
    const key = r.function === "raw" ? uuid(r.key).toLowerCase() : `${metricKey({ type: t.identifier, function: String(r.function), ...of })}:${r.start}`;
    if (r.key !== key) throw new Error("Invalid record key.");
    return { key, type: t.identifier, function: r.function, start: r.start, end: r.end,
      value: r.value ?? null, category: r.category ?? null, unit, ...of };
  });
  return { batchID, records, deletions: v.deletions.map(d => uuid(d).toLowerCase()) };
}

/** What the app writes where whoever asks gave no name (`DataRequest.noName`). */
export const NO_NAME = "No name given";
const day = (at: number) => new Date(at).toLocaleDateString(undefined, { day: "numeric", month: "short", year: "numeric" });
/** A request as the page for someone without the app says it. */
export function requestWords(r: CollectionRequest): { name: string | null; heading: string; message: string | null; facts: [string, string][] } {
  const kind = r.kind === "general" ? "" : ` with this ${r.kind}`;
  const facts: [string, string][] = [];
  // A title of its own, unlike the ones the app writes (`DataRequest.ownTitle`).
  if (r.title !== "Request for health data" && !r.title.toLowerCase().includes(r.organizer.toLowerCase())) facts.push(["Request", r.title]);
  facts.push(["How often", r.mode === "once" ? "Once" : "Keeps sending"]);
  if (r.startAt != null && r.endAt != null) {
    facts.push(["Dates", r.endAt === NO_END ? `${day(r.startAt)}, until you stop` : `${day(r.startAt)} to ${day(r.endAt)}`]);
  } else {
    facts.push(["Dates", r.mode === "once" ? `Last ${r.historyDays} days` : `Last ${r.historyDays} days, and the next ${r.durationDays}`]);
  }
  facts.push(["Kept for", r.retentionDays === OPEN_RETENTION ? "Not specified" : `${r.retentionDays} days`]);
  if (r.contact !== NOT_GIVEN) facts.push(["Contact", r.contact]);
  return {
    name: r.organizer === NO_NAME ? null : r.organizer,
    heading: !kind && r.mode === "once" ? "Share a copy of your health data?" : `Share your health data${kind}?`,
    message: r.purpose === NOT_GIVEN ? null : r.purpose,
    facts,
  };
}
