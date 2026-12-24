// What a collection asks for. Shared by the form, the invitation, the API and
// the phone; no secrets and no database here, so the browser may import it.
//
// `types` and `daily` mean what they do in a setup link (docs/setup-links.md):
// identifiers sent as recorded, and identifiers sent as one value a day.

import { CATALOG, typeByIdentifier, type HealthType } from "../catalog";

export const WORKOUT = "HKWorkoutTypeIdentifier";
export const ROUTES = "routes";
export const DAILY = "daily:";

export interface Definition {
  types: string[];
  daily: string[];
  /** `enhanced`: heart rate, pace and splits during each workout. */
  workouts: "enhanced"[];
  routes: "off" | "optional" | "required";
  cadence: "ongoing" | "once";
  history: "today" | "30d" | "12m" | "all";
  /** How the business knows people: what the app asks them to type, or a code it gave them. */
  known: Known;
  /** Items asked for after people had joined, which nobody has to share; absent when there are none. */
  optional?: string[];
  /** Of those, the ones the invitation leaves out, because a request asks for them after joining (only the made-up business does this). */
  later?: string[];
}

export const KNOWN = ["name_email", "name", "email", "code"] as const;
export type Known = (typeof KNOWN)[number];
export const KNOWN_LABELS: Record<Known, string> = { name_email: "Name and email", name: "Name", email: "Email", code: "Participant code" };
/** "The app asks each person for …" */
export const KNOWN_ASKS: Record<Known, string> = { name_email: "their name and email", name: "their name", email: "their email", code: "their participant code" };
export const asksName = (k: Known): boolean => k === "name_email" || k === "name";
export const asksEmail = (k: Known): boolean => k === "name_email" || k === "email";

export const HISTORY_LABELS: Record<Definition["history"], string> = { today: "From today", "30d": "30 days", "12m": "12 months", all: "Everything" };

/** What the form offers. Rings are left out: they are not a sample type a link can ask for. */
export const REQUESTABLE: HealthType[] = CATALOG.filter((t) => t.kind !== "activitySummary").sort((a, b) => a.name.localeCompare(b.name));

export const hasDaily = (t: HealthType): boolean => t.kind === "quantity" && t.allowedAggregateFunctions.length > 0;

/** Characters in a privacy notice given as text. */
export const NOTICE_MAX = 50_000;

export class InvalidInput extends Error {}

const oneOf = <T extends string>(value: unknown, allowed: readonly T[], name: string): T => {
  if (typeof value !== "string" || !allowed.includes(value as T)) throw new InvalidInput(`${name} must be one of ${allowed.join(", ")}.`);
  return value as T;
};

function identifiers(value: unknown, name: string, ok: (t: HealthType) => boolean): string[] {
  if (!Array.isArray(value)) throw new InvalidInput(`${name} must be a list.`);
  const ids = [...new Set(value)];
  for (const id of ids) {
    const type = typeof id === "string" ? REQUESTABLE.find((t) => t.identifier === id) : undefined;
    if (!type || !ok(type)) throw new InvalidInput(`${name} has a data type PulsHealth cannot send that way.`);
  }
  return ids as string[];
}

/** Checks a definition from the form or a stored row; throws InvalidInput with a sentence to show. */
export function parseDefinition(value: unknown): Definition {
  if (!value || typeof value !== "object") throw new InvalidInput("Choose what to collect.");
  const v = value as Record<string, unknown>;
  const types = identifiers(v.types, "types", () => true);
  const daily = identifiers(v.daily, "daily", hasDaily);
  if (types.length + daily.length === 0) throw new InvalidInput("Choose at least one data type.");
  if (types.some((t) => daily.includes(t))) throw new InvalidInput("Choose each reading or one value a day, not both.");
  const workouts = types.includes(WORKOUT);
  const optional = Array.isArray(v.optional) ? v.optional.filter((k): k is string => typeof k === "string" && (types.includes(k) || daily.includes(k.replace(DAILY, "")))) : [];
  const later = Array.isArray(v.later) ? optional.filter((k) => (v.later as unknown[]).includes(k)) : [];
  return {
    types,
    daily,
    workouts: workouts && Array.isArray(v.workouts) && v.workouts.includes("enhanced") ? ["enhanced"] : [],
    routes: workouts ? oneOf(v.routes, ["off", "optional", "required"], "routes") : "off",
    cadence: oneOf(v.cadence, ["ongoing", "once"], "cadence"),
    history: oneOf(v.history, ["today", "30d", "12m", "all"], "history"),
    known: oneOf(v.known, KNOWN, "known"),
    // Left out when empty: consentVersion hashes this, and must not change for a collection that did not.
    ...(optional.length > 0 && { optional }),
    ...(later.length > 0 && { later }),
  };
}

export interface Item {
  /** An identifier, `daily:` and an identifier, or `routes`: what the phone and the API call it. */
  key: string;
  name: string;
  detail: string;
  /** The person may switch it off and still join. */
  optional: boolean;
}

/** The data types a person sees, in order; routes right after workouts. */
export function items(d: Definition): Item[] {
  const list: Item[] = [];
  const extra = d.optional ?? [];
  for (const id of d.types) {
    const type = typeByIdentifier(id);
    if (!type) continue;
    const workout = id === WORKOUT;
    list.push({
      key: id,
      name: type.name,
      detail: workout ? (d.workouts.length ? "With heart rate and splits" : "Time, distance and energy") : "Each reading",
      optional: extra.includes(id),
    });
    if (workout && d.routes !== "off") {
      list.push({ key: ROUTES, name: "Workout routes", detail: "GPS maps, including near home", optional: d.routes === "optional" });
    }
  }
  for (const id of d.daily) {
    const type = typeByIdentifier(id);
    if (type) list.push({ key: DAILY + id, name: type.name, detail: type.aggregationStyle === "cumulative" ? "One total a day" : "One average a day", optional: extra.includes(DAILY + id) });
  }
  return list;
}

/** Some of a collection's items, in its order. */
export function parseKeys(d: Definition, value: unknown, name: string): string[] {
  const all = items(d);
  if (!Array.isArray(value)) throw new InvalidInput(`${name} must be a list.`);
  if (value.some((key) => !all.some((i) => i.key === key))) throw new InvalidInput(`${name} names something this collection does not ask for.`);
  return all.filter((i) => value.includes(i.key)).map((i) => i.key);
}

/** The items a person shares: at least everything required that their iPhone has. */
export function parseSelection(d: Definition, value: unknown, unavailable: readonly string[] = []): string[] {
  // A route is part of a workout, and nothing without one.
  const selection = parseKeys(d, value, "selection").filter((key, _, all) => key !== ROUTES || all.includes(WORKOUT));
  const both = selection.find((key) => unavailable.includes(key));
  if (both) throw new InvalidInput(`${both} is both in selection and unavailable.`);
  const missing = items(d).find((i) => !i.optional && !selection.includes(i.key) && !unavailable.includes(i.key));
  if (missing) throw new InvalidInput(`selection leaves out ${missing.key}, which this collection needs.`);
  if (selection.length === 0) throw new InvalidInput("selection is empty, so there is nothing to share.");
  return selection;
}

/** What is asked of people who already joined, as the form and the phone have it. */
export type More = Pick<Definition, "types" | "daily" | "workouts" | "routes">;

/** The collection with more in it, all of that optional, and the keys that are new. */
export function widen(d: Definition, more: More): { definition: Definition; keys: string[] } {
  if ([...more.types, ...more.daily].some((id) => d.types.includes(id) || d.daily.includes(id))) throw new InvalidInput("People share some of that already.");
  const workouts = more.types.includes(WORKOUT);
  const definition = parseDefinition({
    ...d,
    types: [...d.types, ...more.types],
    daily: [...d.daily, ...more.daily],
    ...(workouts && { workouts: more.workouts, routes: more.routes === "off" ? "off" : "optional" }),
    optional: [...(d.optional ?? []), ...more.types, ...more.daily.map((id) => DAILY + id)],
  });
  const before = items(d).map((i) => i.key);
  return { definition, keys: items(definition).map((i) => i.key).filter((key) => !before.includes(key)) };
}

/** The collection without `keys`, which nobody shares. */
export function narrow(d: Definition, keys: readonly string[]): Definition {
  return parseDefinition({
    ...d,
    types: d.types.filter((id) => !keys.includes(id)),
    daily: d.daily.filter((id) => !keys.includes(DAILY + id)),
    routes: keys.includes(ROUTES) ? "off" : d.routes,
    optional: (d.optional ?? []).filter((key) => !keys.includes(key)),
  });
}

/** What the invitation asks for. */
export const atJoining = (d: Definition): Definition => (d.later ? narrow(d, d.later) : d);

/** First moment the collection asks for, in ms; null for everything. */
export function historyStart(history: Definition["history"], joined: number): number | null {
  if (history === "all") return null;
  if (history === "12m") {
    const d = new Date(joined);
    d.setUTCFullYear(d.getUTCFullYear() - 1);
    return d.getTime();
  }
  return history === "30d" ? joined - 30 * 86_400_000 : joined;
}

export function itemName(key: string): string {
  if (key === ROUTES) return "Workout routes";
  return typeByIdentifier(key.replace(DAILY, ""))?.name ?? key;
}
