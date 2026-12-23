// The businesses on PulsHealth Share's first screen: collections whose business
// chose to have them listed, for anyone to join or for people with a code from
// it. Public, and the same for everyone who asks, so it is read at most once a
// minute. Server-only.

import type { QueryFn } from "../db";
import { collectionById, coverage, readOrg } from "./collections";
import { requireBusiness } from "./config";
import { inOrg, lookup } from "./db";
import { items, parseDefinition } from "./definition";
import { describeBusiness, takesPeople } from "./phone";
import { inviteCode } from "./tokens";

export const MAX_OPEN = 50;
const MAX_DETAIL = 60;

export interface OpenPlace {
  /** The code of its link for everyone, as if typed. Missing: people need one from the business. */
  code?: string;
  business: ReturnType<typeof describeBusiness>;
  title: string;
  detail: string;
}

/** "Workouts, weight and 2 more", as many names as fit. */
export function detailOf(names: string[]): string {
  // "Heart Rate" reads as "heart rate" in a sentence; "VO2" and "iPhone" stay.
  const words = names.map((n) => n.replace(/\b[A-Z][a-z]*\b/g, (w) => w.toLowerCase())).map((n, i) => (i === 0 ? n.charAt(0).toUpperCase() + n.slice(1) : n));
  for (let shown = words.length; shown > 0; shown--) {
    const parts = shown < words.length ? [...words.slice(0, shown), `${words.length - shown} more`] : words;
    const line = parts.length === 1 ? parts[0] : `${parts.slice(0, -1).join(", ")} and ${parts.at(-1)}`;
    if (line.length <= MAX_DETAIL) return line;
  }
  return names.length === 1 ? "1 kind of data" : `${names.length} kinds of data`;
}

async function placeOf(q: QueryFn, collectionId: string): Promise<OpenPlace | null> {
  const org = await readOrg(q);
  const c = await collectionById(q, collectionId);
  if (!org || !c?.listed || !takesPeople(org, c)) return null;
  const place = { business: describeBusiness(org), title: c.title, detail: detailOf(items(parseDefinition(c.definition)).map((i) => i.name)) };
  if (c.listed === "code") return place;
  const { covered, limit } = await coverage(q, org.plan);
  // Full: a stranger would join outside the plan, which nobody expects.
  if (limit !== null && covered >= limit) return null;
  const [link] = await q<{ id: string }>("SELECT id FROM invites WHERE collection_id = $1 AND kind = 'group' AND revoked_at IS NULL", [c.id]);
  return link ? { code: inviteCode(requireBusiness().secret, link.id, "group"), ...place } : null;
}

export async function readOpen(): Promise<OpenPlace[]> {
  const places: OpenPlace[] = [];
  for (const row of await lookup<{ org_id: string; collection_id: string }>("SELECT * FROM find_open()")) {
    const place = await inOrg(row.org_id, (q) => placeOf(q, row.collection_id));
    if (place && places.push(place) === MAX_OPEN) break;
  }
  return places;
}

const FRESH_MS = 60_000;
const shared = globalThis as typeof globalThis & { __pulsBusinessOpen?: { at: number; places: Promise<OpenPlace[]> } };
/** One read a minute, shared by everyone who asks meanwhile; a failed one is not kept. */
export function openPlaces(now = Date.now()): Promise<OpenPlace[]> {
  const kept = shared.__pulsBusinessOpen;
  if (kept && now - kept.at < FRESH_MS) return kept.places;
  const next = { at: now, places: readOpen() };
  shared.__pulsBusinessOpen = next;
  next.places.catch(() => {
    if (shared.__pulsBusinessOpen === next) shared.__pulsBusinessOpen = undefined;
  });
  return next.places;
}
