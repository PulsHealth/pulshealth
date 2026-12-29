/**
 * Reads the address of `/request/`, the page a request for a file is shared as:
 *
 *   https://pulshealth.com/request/#data=<base64url-json>
 *
 * The format is `docs/requests.md`; the rules are the app's
 * (`DataRequest.validate`). What only the app can say, such as whether a type
 * exists on that iPhone, is left to it. Everything in a request is what its
 * author typed, so none of it is checked, and all of it stays in the browser.
 */
export interface RequestedType { type: string; detail: string }

export interface FileRequest {
  /** Null where the author gave none. */
  name: string | null;
  message: string | null;
  contact: string | null;
  title: string | null;
  types: RequestedType[];
  /** Whether the workouts are asked for with where they went. */
  routes: boolean;
  dates: string;
  /** A server or an email address. Null: whoever sends the file chooses. */
  goesTo: string | null;
}

export type RequestLink =
  /** The page was opened on its own, with no link in it. */
  | { state: "none" }
  /** There is a link, but the app would not take it. */
  | { state: "broken" }
  | { state: "expired" }
  /** `request` is null for a version from after this page: the app may know it. */
  | { state: "ready"; appLink: string; request: FileRequest | null };

export const WORKOUT = "HKWorkoutTypeIdentifier";
const RINGS = "HKActivitySummaryTypeIdentifier";
const DAY = 86_400_000;
const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
/** `DataRequest.noName` and `notGiven`, which the app writes for an empty field. */
const LEFT_OUT = ["No name given", "Not given"];
const PERIODS = ["hour", "day", "week", "month"];
const DEVICES: Record<string, string> = { all: "", watch: " from Apple Watch", iphone: " from iPhone" };

type Fields = Record<string, unknown>;

export function readRequestLink(hash: string, now = Date.now()): RequestLink {
  const items = hash.replace(/^#/, "");
  if (!items) return { state: "none" };
  const data = /^data=([A-Za-z0-9_-]+)$/.exec(items)?.[1];
  const appLink = `puls://request?data=${data}`;
  // The app reads no longer link (`DataRequest.maximumLinkBytes`).
  if (!data || appLink.length > 2800) return { state: "broken" };
  try {
    const fields = fieldsOf(JSON.parse(decode(data)));
    if (typeof fields.version === "number" && fields.version > 2) return { state: "ready", appLink, request: null };
    const request = readRequest(fields, now);
    return (fields.expiresAt as number) <= now ? { state: "expired" } : { state: "ready", appLink, request };
  } catch {
    return { state: "broken" };
  }
}

function decode(base64url: string): string {
  const bytes = atob(base64url.replaceAll("-", "+").replaceAll("_", "/"));
  return new TextDecoder("utf-8", { fatal: true }).decode(Uint8Array.from(bytes, (byte) => byte.charCodeAt(0)));
}

function readRequest(fields: Fields, now: number): FileRequest {
  need(fields.version === 1 || fields.version === 2);
  need(typeof fields.id === "string" && UUID.test(fields.id));
  need(["csv", "json", "jsonl"].includes(fields.format as string));
  const [title, requester, purpose, contact] =
    [text(fields.title, 80), text(fields.requester, 80), text(fields.purpose, 300), text(fields.contact, 120)];
  need(typeof fields.expiresAt === "number" && fields.expiresAt < now + 366 * DAY);

  const { startDay, endDay } = fields;
  need(isDay(startDay) && isDay(endDay) && startDay >= "1900-01-01" && startDay <= endDay);
  // Today where the reader is can be a day ahead of UTC.
  need(Date.parse(endDay) <= now + DAY);

  const goesTo = readDestination(fields);
  const workouts = list(fields.workouts);
  const name = given(requester);
  return {
    name,
    message: given(purpose),
    contact: given(contact),
    title: ownTitle(title, name),
    ...readTypes(fields, workouts),
    dates: dayRange(startDay, endDay),
    goesTo,
  };
}

function readTypes(fields: Fields, workouts: unknown[]): Pick<FileRequest, "types" | "routes"> {
  need(Array.isArray(fields.metrics) && fields.metrics.length >= 1 && fields.metrics.length <= 30);
  const seen = new Set<string>();
  const amounts = new Map<string, string[]>();
  let routes = false;
  for (const metric of fields.metrics.map(fieldsOf)) {
    const { type, function: fn, interval, devices } = metric;
    need(typeof type === "string" && /^HK[A-Za-z0-9]{1,100}$/.test(type));
    need(fn != null || (interval == null && devices == null));
    need(fields.version === 2 || (interval == null && devices == null && !amounts.has(type)));
    const id = [type, fn, interval, devices].join(":");
    need(!seen.has(id));
    seen.add(id);
    const mine = amounts.get(type) ?? [];
    if (fn == null) mine.unshift(everything(type, workouts, fields.workouts != null));
    else mine.push(amount(fn, interval ?? "day", devices ?? "all"));
    amounts.set(type, mine);
    if (fn == null && type === WORKOUT && workouts.includes("routes")) routes = true;
  }
  return { types: [...amounts].map(([type, mine]) => ({ type, detail: sentence(mine) })), routes };
}

/** How much of a type, in the app's words (`DataRequest.detail`, `AggregateConfig.amount`). */
function everything(type: string, workouts: unknown[], describesWorkouts: boolean): string {
  if (type === RINGS) return "every day";
  if (type !== WORKOUT) return "every reading";
  if (!describesWorkouts) return "every workout, without its route";
  return workouts.includes("enhanced")
    ? "each workout, with heart rate, pace and splits" : "each workout’s type, time, distance and energy";
}

function amount(fn: unknown, period: unknown, devices: unknown): string {
  need(typeof period === "string" && PERIODS.includes(period));
  need(typeof devices === "string" && Object.hasOwn(DEVICES, devices));
  const every = `${period === "hour" ? "an" : "a"} ${period}`;
  const words: Record<string, string> = {
    sum: `one total ${every}`, average: `one average ${every}`, min: `the lowest of each ${period}`,
    max: `the highest of each ${period}`, mostRecent: `the latest of each ${period}`, duration: `time covered each ${period}`,
  };
  need(typeof fn === "string" && Object.hasOwn(words, fn));
  return words[fn] + DEVICES[devices];
}

function sentence(amounts: string[]): string {
  const last = amounts.at(-1) ?? "";
  const all = amounts.length > 1 ? `${amounts.slice(0, -1).join(", ")}, and ${last}` : last;
  return all.charAt(0).toUpperCase() + all.slice(1);
}

function readDestination({ destination, email }: Fields): string | null {
  if (email != null) {
    need(destination == null && typeof email === "string" && email.length <= 120);
    need(/^[A-Za-z0-9._%+'-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$/.test(email));
    return email;
  }
  if (destination == null) return null;
  // The name it gives itself is only what its author typed; the host is where the file goes.
  const { name, url: address } = fieldsOf(destination);
  text(name, 80);
  need(typeof address === "string" && address.length <= 400 && !/[?#\\\s]/.test(address));
  const url = new URL(address);
  need(url.protocol === "https:" && url.hostname && !url.username && !url.password);
  return url.host;
}

/** A title of its own, unlike the ones the app writes (`DataRequest.ownTitle`). */
function ownTitle(title: string, name: string | null): string | null {
  if (title === "Request for health data") return null;
  return name && title.toLowerCase().includes(name.toLowerCase()) ? null : title;
}

/** "Dec 21 to Dec 27, 2026", as the app writes it. */
function dayRange(start: string, end: string): string {
  const day = (text: string, year: boolean) => new Date(`${text}T00:00:00Z`).toLocaleDateString(
    "en-US", { timeZone: "UTC", month: "short", day: "numeric", ...(year && { year: "numeric" }) });
  if (start === end) return day(end, true);
  return `${day(start, start.slice(0, 4) !== end.slice(0, 4))} to ${day(end, true)}`;
}

const given = (value: string) => (LEFT_OUT.includes(value) ? null : value);
const list = (value: unknown): unknown[] => (Array.isArray(value) ? value : []);

function fieldsOf(value: unknown): Fields {
  need(typeof value === "object" && value !== null && !Array.isArray(value));
  return value as Fields;
}

/** The author's words, without characters that could reorder the page's own around them. */
function text(value: unknown, limit: number): string {
  need(typeof value === "string" && value.trim() && new TextEncoder().encode(value).length <= limit);
  need(!/[\u0000-\u001f]/.test(value));
  const words = value.replace(/[\u007f-\u009f\u200e\u200f\u2028\u2029\u202a-\u202e\u2066-\u2069]/g, "").trim();
  need(words);
  return words;
}

function isDay(value: unknown): value is string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const day = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(day.getTime()) && day.toISOString().startsWith(value);
}

function need(condition: unknown): asserts condition {
  if (!condition) throw new Error("Not a request the app would open");
}
