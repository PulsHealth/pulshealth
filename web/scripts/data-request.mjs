#!/usr/bin/env node
// Makes a data request and prints its link, as the app's Settings → Request
// data and the viewer's Data requests page do (accounts mode).
//
//   docker compose exec web node scripts/data-request.mjs --user <uuid> --ask StepCount:sum:hour
//   make data-request ARGS='--user <uuid> --ask StepCount:sum:hour --ask RestingHeartRate:average'
//
// --ask is type:function[:period][:device], once for each type: the HealthKit
// identifier (its HKQuantityTypeIdentifier may be left out); raw, or a function
// the type allows; hour, day (the default), week or month; watch or iphone (all
// devices by default). --types lists what can be asked for, without a database.
//
// The request belongs to --user's viewer account, so only that person sees what
// arrives, on /requests. Whoever opens the link reads what is asked and by whom,
// and nothing is sent before they agree. The invitation code is stored only as
// its SHA-256 and printed here once.
//
// collections.command() acts for a session, so this makes one inside the same
// transaction and deletes it before the commit: it is never visible to anyone,
// signs nobody in and leaves nothing behind. Connects with the container's
// DATABASE_URL, the web_app role, as the viewer itself does.

import { createHash, randomBytes } from "node:crypto";
import { pathToFileURL } from "node:url";
import { GENERATED_CATALOG } from "../lib/catalog.generated.ts";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const PERIODS = ["hour", "day", "week", "month"];
const DEVICES = ["watch", "iphone"];
// lib/collections/model.ts: no end date, no set time for keeping it, no message.
const NO_END = 253402300799999;
const OPEN_RETENTION = 36500;
const NOT_GIVEN = "Not given";
const TYPES = GENERATED_CATALOG.filter((t) => t.kind === "quantity" || t.kind === "category");

export const USAGE = `usage: node scripts/data-request.mjs --user <uuid> --ask <type>:<function>[:<period>][:<device>] [--ask …]
         [--optional <type>:…] [--name <who asks>] [--message <what for>]
         [--days <days of history>] [--time-zone <zone>] [--once] [--url https://<viewer host>] [--json]
       node scripts/data-request.mjs --types`;

/** One --ask as the service stores it. Throws with a message for the operator. */
export function metric(text, required = true) {
  const [name, fn, ...rest] = text.split(":");
  const type = TYPES.find((t) => t.identifier === name || t.identifier.replace(/^HK(Quantity|Category)TypeIdentifier/, "") === name);
  if (!type) throw new Error(`unknown type: ${name} (--types lists them)`);
  const allowed = ["raw", ...type.allowedAggregateFunctions];
  if (!allowed.includes(fn)) throw new Error(`${name} takes ${allowed.join(", ")}`);
  const result = { type: type.identifier, function: fn, required, unit: fn === "duration" ? "s" : type.unit };
  for (const part of rest) {
    const key = PERIODS.includes(part) ? "interval" : DEVICES.includes(part) ? "devices" : null;
    if (!key || fn === "raw" || key in result) throw new Error(`cannot read ${text}`);
    result[key] = part;
  }
  // A day is never written out (lib/collections/model.ts).
  if (result.interval === "day") delete result.interval;
  return result;
}

/** The first moment of the day `days` before now's, in `zone`. */
export function startOfDay(now, days, zone) {
  const parts = (at) => Object.fromEntries(new Intl.DateTimeFormat("en-US", {
    timeZone: zone, hourCycle: "h23", year: "numeric", month: "numeric", day: "numeric", hour: "numeric", minute: "numeric", second: "numeric",
  }).formatToParts(at).map((p) => [p.type, Number(p.value)]));
  const today = parts(now);
  const wall = Date.UTC(today.year, today.month - 1, today.day - days);
  let at = wall;
  // Twice: the zone's offset can differ between the first guess and the answer.
  for (let i = 0; i < 2; i++) {
    const p = parts(at);
    at += wall - Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second);
  }
  return at;
}

/** Parsed options, or { error } with a message for the operator. */
export function parseArgs(argv, env = {}) {
  const o = { user: null, metrics: [], name: null, message: null, days: 0, zone: env.PULS_TIME_ZONE || "UTC", once: false, url: env.WEB_PUBLIC_URL || null, json: false };
  try {
    for (let i = 0; i < argv.length; i++) {
      const arg = argv[i];
      const value = () => {
        const next = argv[++i];
        if (next === undefined || next.startsWith("--")) throw new Error(`${arg} needs a value`);
        return next;
      };
      if (arg === "--user") o.user = value().toLowerCase();
      else if (arg === "--ask") o.metrics.push(metric(value()));
      else if (arg === "--optional") o.metrics.push(metric(value(), false));
      else if (arg === "--name") o.name = value().trim();
      else if (arg === "--message") o.message = value().trim();
      else if (arg === "--days") o.days = Number(value());
      else if (arg === "--time-zone") o.zone = value();
      else if (arg === "--url") o.url = value();
      else if (arg === "--once") o.once = true;
      else if (arg === "--json") o.json = true;
      else if (arg === "--types") return { types: true };
      else if (arg === "--help" || arg === "-h") return { help: true };
      else throw new Error(`unknown argument: ${arg}`);
    }
    if (!o.user || !UUID.test(o.user)) throw new Error("--user must be the UUID of whoever asks");
    if (!o.metrics.length || o.metrics.length > 30) throw new Error("--ask for 1 to 30 types");
    if (new Set(o.metrics.map((m) => m.type)).size !== o.metrics.length) throw new Error("ask for each type once");
    if (!Number.isInteger(o.days) || o.days < (o.once ? 1 : 0) || o.days > 3650) throw new Error(`--days must be ${o.once ? 1 : 0} to 3650`);
    if (o.once && o.days < 32 && o.metrics.some((m) => m.interval === "month")) throw new Error("a monthly value needs --days 32 or more");
    if (o.once && o.days < 8 && o.metrics.some((m) => m.interval === "week")) throw new Error("a weekly value needs --days 8 or more");
    if ((o.name ?? "").length > 60 || (o.message ?? "").length > 300) throw new Error("--name takes up to 60 characters, --message up to 300");
    try { new Intl.DateTimeFormat("en-US", { timeZone: o.zone }); } catch { throw new Error(`unknown time zone: ${o.zone}`); }
    if (!o.url || !URL.canParse(o.url) || new URL(o.url).protocol !== "https:") throw new Error("--url (or WEB_PUBLIC_URL) must be the viewer's https:// address");
    o.url = new URL(o.url).origin;
    return { options: o };
  } catch (e) {
    return { error: e.message };
  }
}

/** The request as the app writes it (RequestDraft.swift). */
export function requestDefinition(o, now = Date.now()) {
  return {
    title: o.name ? `Request from ${o.name}` : "Request for health data",
    organizer: o.name || "No name given",
    kind: "general",
    purpose: o.message || NOT_GIVEN,
    contact: NOT_GIVEN,
    consentText: [
      ...(o.message ? [`What it’s for: ${o.message}`] : []),
      "No time is set for how long PulsHealth keeps your data. You can stop at any time, and ask in the app for what you sent to be deleted.",
    ].join("\n"),
    mode: o.once ? "once" : "ongoing",
    historyDays: o.once ? o.days : 30,
    durationDays: 90,
    retentionDays: OPEN_RETENTION,
    metrics: o.metrics,
    ...(o.once ? {} : { startAt: startOfDay(now, o.days, o.zone), endAt: NO_END }),
  };
}

/** Creates the request on a connected client; answers its id and link. */
export async function createRequest(client, o, now = Date.now()) {
  const code = randomBytes(32).toString("base64url");
  const session = randomBytes(32);
  await client.query("BEGIN");
  try {
    const made = await client.query(
      `INSERT INTO auth.sessions (id, account_id, expires_at)
       SELECT $1, id, now() + interval '1 minute' FROM auth.accounts
        WHERE user_id = $2 AND disabled_at IS NULL AND password_hash IS NOT NULL`,
      [session, o.user],
    );
    if (made.rowCount !== 1) throw new Error("that user has no viewer account that can sign in (make web-invite)");
    const { rows } = await client.query("SELECT collections.command('create', $1, $2::jsonb) AS result", [
      session,
      // Same hash as lib/accounts/session.ts tokenHash: over the 32 bytes.
      JSON.stringify({ definition: requestDefinition(o, now), listed: false, inviteHash: createHash("sha256").update(Buffer.from(code, "base64url")).digest("hex") }),
    ]);
    await client.query("DELETE FROM auth.sessions WHERE id = $1", [session]);
    await client.query("COMMIT");
    return { id: rows[0].result.id, link: `${o.url}/collect/${rows[0].result.id}#${code}` };
  } catch (e) {
    await client.query("ROLLBACK");
    throw e;
  }
}

export async function main(argv = process.argv.slice(2)) {
  const parsed = parseArgs(argv, process.env);
  if (parsed.help) {
    console.log(USAGE);
    return 0;
  }
  if (parsed.types) {
    for (const t of TYPES) console.log(`${t.identifier}\t${t.displayName}\t${["raw", ...t.allowedAggregateFunctions].join(",")}`);
    return 0;
  }
  if (parsed.error) {
    console.error(`data-request: ${parsed.error}\n${USAGE}`);
    return 2;
  }
  if (!process.env.DATABASE_URL) {
    console.error("data-request: DATABASE_URL is not set (run this inside the web container: docker compose exec web …)");
    return 1;
  }
  const { default: pg } = await import("pg");
  const client = new pg.Client({ connectionString: process.env.DATABASE_URL });
  await client.connect();
  try {
    const made = await createRequest(client, parsed.options);
    console.log(parsed.options.json ? JSON.stringify(made) : `${made.link}\n\nAnyone with this link can join until you close the request on ${parsed.options.url}/requests.`);
    return 0;
  } finally {
    await client.end();
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().then(
    (code) => process.exit(code),
    (e) => {
      console.error("data-request: failed:", e instanceof Error ? e.message : e);
      process.exit(1);
    },
  );
}
