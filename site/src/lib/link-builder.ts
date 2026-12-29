import { encode } from "uqr";

import type { CatalogType } from "@/lib/catalog";
import { readSetupLink, type LinkKind } from "@/lib/setup-link";

/**
 * Writes the links `readSetupLink` reads. The format is `docs/setup-links.md`.
 */
export const WORKOUTS = "HKWorkoutTypeIdentifier";

/** The kinds of value and the periods the app's own menus offer (`AggregateChoices.swift`). */
export const FUNCTIONS = { sum: "Total", average: "Average", min: "Minimum", max: "Maximum", mostRecent: "Latest" } as const;
export const PERIODS = { hour: "Hourly", day: "Daily", week: "Weekly", month: "Monthly" } as const;
export type Fn = keyof typeof FUNCTIONS;
export type Period = keyof typeof PERIODS;

/** "readings" sends each one as recorded, anything else one value for each period. */
export type Detail = "readings" | { fn: Fn; period: Period };

export interface LinkType {
  id: string;
  name: string;
  /** The values it can be sent as, the usual one first. None for sleep and the like. */
  functions: Fn[];
}

export interface LinkDraft {
  kind: LinkKind;
  server: string;
  token: string;
  user: string;
  data: Record<string, Detail>;
  enhanced: boolean;
  routes: boolean;
  /** `yyyy-mm-dd` or empty. Used for a one-time link only. */
  from: string;
  to: string;
}

/** `FUNCTIONS` is in the order of the app's rule for a daily value: a total if it adds up, else an average. */
export function linkType(type: Pick<CatalogType, "identifier" | "displayName" | "allowedAggregateFunctions">): LinkType {
  const functions = (Object.keys(FUNCTIONS) as Fn[]).filter((fn) => type.allowedAggregateFunctions.includes(fn));
  return { id: type.identifier, name: type.displayName, functions };
}

/** What a newly added type starts as: a total is what people want of steps, a reading of weight. */
export function defaultDetail(type: LinkType): Detail {
  return type.functions[0] === "sum" ? { fn: "sum", period: "day" } : "readings";
}

/** The address to send, or null while something is missing or the app would refuse it. */
export function buildLink(draft: LinkDraft): string | null {
  const types: string[] = [];
  const daily: string[] = [];
  const aggregates: string[] = [];
  for (const id of Object.keys(draft.data).sort()) {
    const detail = draft.data[id];
    if (detail === "readings") types.push(id);
    // An older app reads `daily` and not `aggregates`, so the usual value goes there.
    else if (detail.period === "day" && (detail.fn === "sum" || detail.fn === "average")) daily.push(id);
    else aggregates.push(`${id}:${detail.fn}:${detail.period}`);
  }
  // Without data a setup link would be a plain pairing link, which is not what this makes.
  if (!types.length && !daily.length && !aggregates.length) return null;
  const workouts = types.includes(WORKOUTS)
    ? [draft.enhanced && "enhanced", draft.routes && "routes"].filter(Boolean)
    : [];
  const items: [string, string][] = [
    ["url", draft.server.trim()],
    ["token", draft.token.trim()],
    ["user", draft.user.trim()],
    ["types", types.join(",")],
    ["daily", daily.join(",")],
    ["aggregates", aggregates.join(",")],
    ["workouts", workouts.join(",")],
  ];
  if (draft.kind === "once") items.push(["from", draft.from], ["to", draft.to]);
  const hash = items
    .filter(([, value]) => value)
    .map(([name, value]) => `${name}=${encodeURIComponent(value).replaceAll("%2C", ",")}`)
    .join("&");
  if (readSetupLink(hash, draft.kind).state !== "ready") return null;
  return `https://pulshealth.com/${draft.kind}/#${hash}`;
}

/**
 * The server, token and person in a pairing link, as `make devices` and
 * `bootstrap.sh` print it, or null if the text holds none. The three belong
 * together: a server refuses a token that arrives with another person's ID.
 */
export function readPairing(text: string): Pick<LinkDraft, "server" | "token" | "user"> | null {
  const hash = /puls:\/\/pair\?([^\s<>"'`]+)/i.exec(text)?.[1];
  const link = hash ? readSetupLink(hash) : undefined;
  if (link?.state !== "ready") return null;
  // Rebuilt by readSetupLink from the first three items, percent-encoded.
  const values = new Map(link.appLink.split("?")[1].split("&").map((item) => {
    const at = item.indexOf("=");
    return [item.slice(0, at), decodeURIComponent(item.slice(at + 1))];
  }));
  return { server: values.get("url") ?? "", token: values.get("token") ?? "", user: values.get("user") ?? "" };
}

/** Longer than this, a QR code is too fine for a phone to read off a screen. */
const QR_LIMIT = 1000;

/** The rows of a QR code, true for a dark square, or null for a link too long for one. */
export function qrRows(link: string, limit = QR_LIMIT): boolean[][] | null {
  return link.length > limit ? null : encode(link, { border: 4 }).data;
}

/** Whether the app would take this address, whatever else is still missing. */
export function isUsableServer(server: string): boolean {
  return readSetupLink(`url=${encodeURIComponent(server.trim())}&token=t&user=00000000-0000-4000-8000-000000000000`).state === "ready";
}

export function isUserID(user: string): boolean {
  return readSetupLink(`url=https%3A%2F%2Fa.example&token=t&user=${encodeURIComponent(user.trim())}`).state === "ready";
}
