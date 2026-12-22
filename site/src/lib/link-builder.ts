import { encode } from "uqr";

import type { CatalogType } from "@/lib/catalog";
import { readSetupLink, type LinkKind } from "@/lib/setup-link";

/**
 * Writes the links `readSetupLink` reads. The format is `docs/setup-links.md`.
 */
export const WORKOUTS = "HKWorkoutTypeIdentifier";

/** "readings" sends each one as recorded, "daily" one value a day. */
export type Detail = "readings" | "daily";

export interface LinkType {
  id: string;
  name: string;
  /** What a daily value of it is. Null for a type that has none, such as sleep. */
  daily: "total" | "average" | null;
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

/** The app's rule (`AggregateConfig.dailyDefault`): a total if it adds up, else an average. */
export function linkType(type: Pick<CatalogType, "identifier" | "displayName" | "allowedAggregateFunctions">): LinkType {
  const functions = type.allowedAggregateFunctions;
  const daily = functions.includes("sum") ? "total" : functions.includes("average") ? "average" : null;
  return { id: type.identifier, name: type.displayName, daily };
}

/** What a newly added type starts as: a total is what people want of steps, a reading of weight. */
export function defaultDetail(type: LinkType): Detail {
  return type.daily === "total" ? "daily" : "readings";
}

/** The address to send, or null while something is missing or the app would refuse it. */
export function buildLink(draft: LinkDraft): string | null {
  const chosen = (detail: Detail) => Object.keys(draft.data).filter((id) => draft.data[id] === detail).sort();
  const types = chosen("readings");
  const daily = chosen("daily");
  // Without data a setup link would be a plain pairing link, which is not what this makes.
  if (!types.length && !daily.length) return null;
  const workouts = types.includes(WORKOUTS)
    ? [draft.enhanced && "enhanced", draft.routes && "routes"].filter(Boolean)
    : [];
  const items: [string, string][] = [
    ["url", draft.server.trim()],
    ["token", draft.token.trim()],
    ["user", draft.user.trim()],
    ["types", types.join(",")],
    ["daily", daily.join(",")],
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
export function qrRows(link: string): boolean[][] | null {
  return link.length > QR_LIMIT ? null : encode(link, { border: 4 }).data;
}

/** Whether the app would take this address, whatever else is still missing. */
export function isUsableServer(server: string): boolean {
  return readSetupLink(`url=${encodeURIComponent(server.trim())}&token=t&user=00000000-0000-4000-8000-000000000000`).state === "ready";
}

export function isUserID(user: string): boolean {
  return readSetupLink(`url=https%3A%2F%2Fa.example&token=t&user=${encodeURIComponent(user.trim())}`).state === "ready";
}
