#!/usr/bin/env node
// Every page, as someone with only an iPhone sees it, from two built checkouts
// of the viewer: they must be the same. Android's pages are new, but nobody who
// has only an iPhone may notice (docs/protocol/records.md).
//
//   node scripts/compare-pages.mjs <base>/web <changed>/web
//
// Both need `npm ci && npm run build`, and the database the newer schema:
//
//   ADMIN_DATABASE_URL     the superuser: adds two made-up people
//   DATABASE_URL           grafana, for the viewer without accounts
//   WEB_APP_DATABASE_URL   web_app, for accounts mode
//   BUSINESS_APP_DATABASE_URL  business_app, for the pages for businesses
//
// The database is a throwaway one: the made-up people stay in it. The other
// person has an Android phone, so a page that shows a wrong person's data, or
// asks whether anyone has Android, differs too. Compared are the pages' HTML
// and styles, without what changes on every request or build. A page of the base
// with neither an address in PAGES nor a line in WITHOUT_ADDRESS is an error,
// so that a new page is not forgotten.

import { spawn } from "node:child_process";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { existsSync, globSync, readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { setTimeout as sleep } from "node:timers/promises";
import { join, resolve } from "node:path";

const { Client } = createRequire(import.meta.url)("pg");
const [base, head] = process.argv.slice(2).map((d) => resolve(d));
const { ADMIN_DATABASE_URL, DATABASE_URL, WEB_APP_DATABASE_URL, BUSINESS_APP_DATABASE_URL } = process.env;
if (!head || !ADMIN_DATABASE_URL || !DATABASE_URL || !WEB_APP_DATABASE_URL || !BUSINESS_APP_DATABASE_URL) {
  console.error("usage: ADMIN_DATABASE_URL=… DATABASE_URL=… WEB_APP_DATABASE_URL=… BUSINESS_APP_DATABASE_URL=… node scripts/compare-pages.mjs <base>/web <changed>/web");
  process.exit(2);
}

const ZONE = "America/Los_Angeles";
const IPHONE = randomUUID();
const ANDROID = randomUUID();
const WORKOUT = randomUUID();
const TOKEN = randomBytes(32).toString("base64url");
const catalog = JSON.parse(readFileSync(join(head, "../docs/protocol/catalog.json"), "utf8"));
const groups = [...new Set(catalog.types.map((t) => t.group))];
const SEVERAL_RANGES = ["HKQuantityTypeIdentifierStepCount", "HKQuantityTypeIdentifierHeartRate", "HKCategoryTypeIdentifierSleepAnalysis"];

const plain = (path) => [path];
const PAGES = {
  "category/[group]": groups.map((g) => `/category/${g}`),
  "type/[id]": [
    ...catalog.types.map((t) => `/type/${t.identifier}`),
    ...SEVERAL_RANGES.flatMap((id) => ["D", "7D", "90D", "6M", "Y", "ALL"].map((r) => `/type/${id}?range=${r}`)),
  ],
  "workouts/[uuid]": plain(`/workouts/${WORKOUT}`),
};
// Pages with an address of their own that nothing here creates: a request, an
// invitation or a business. They show a made-up address's answer instead.
const WITHOUT_ADDRESS = ["collect/[id]", "deletion/[token]", "fix/[code]", "invite/[token]", "join/[code]", "reset-password/[token]",
  "business/c/[id]/collected", "business/c/[id]/developers", "business/c/[id]/invite", "business/c/[id]/more",
  "business/c/[id]/people/[member]", "business/c/[id]/people", "business/notice/[org]", "business/surveys/[id]"];

const paths = globSync("app/**/page.tsx", { cwd: base }).map((f) => f.replace(/^app\/|\/?page\.tsx$/g, "")).sort().flatMap((route) => {
  if (PAGES[route]) return PAGES[route];
  if (WITHOUT_ADDRESS.includes(route)) return plain("/" + route.replace(/\[\w+\]/g, IPHONE));
  if (route.includes("[")) throw new Error(`app/${route} is not in scripts/compare-pages.mjs: add an address for it to PAGES`);
  return plain("/" + route);
});

async function addPeople() {
  const db = new Client({ connectionString: ADMIN_DATABASE_URL });
  await db.connect();
  const q = (text, ...values) => db.query(text, values);
  await q("SELECT setseed(0.4)");
  await q("INSERT INTO users (id, name, time_zone) VALUES ($1, 'Only iPhone', $3), ($2, 'Only Android', $3)", IPHONE, ANDROID, ZONE);
  for (const t of catalog.types.filter((t) => t.kind === "quantity" || t.kind === "category")) {
    await q("INSERT INTO sample_types (identifier, kind, unit) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING", t.identifier, t.kind, t.unit ?? "");
  }
  const { rows: [{ source }] } = await q("INSERT INTO sources (name, bundle_id) VALUES ('Apple Watch', $1) RETURNING source_id AS source", `com.apple.health.${IPHONE}`);
  // Every type once a day, and the ones people look at most by the hour.
  await q(`INSERT INTO quantity_samples (uuid, type_id, start_ts, end_ts, value, source_id, user_id)
    SELECT gen_random_uuid(), type_id, d, d + interval '10 minutes', 20 + random() * 60, $2, $1
      FROM sample_types, generate_series(now() - interval '100 days', now() - interval '20 minutes', interval '1 day') d WHERE kind = 'quantity'`, IPHONE, source);
  await q(`INSERT INTO quantity_samples (uuid, type_id, start_ts, end_ts, value, source_id, user_id)
    SELECT gen_random_uuid(), type_id, d, d + interval '10 minutes', 50 + random() * 90, $2, $1
      FROM sample_types, generate_series(now() - interval '40 days', now() - interval '20 minutes', interval '1 hour') d
     WHERE identifier IN ('HKQuantityTypeIdentifierStepCount', 'HKQuantityTypeIdentifierHeartRate', 'HKQuantityTypeIdentifierActiveEnergyBurned')`, IPHONE, source);
  await q(`INSERT INTO category_samples (uuid, type_id, start_ts, end_ts, value, source_id, user_id)
    SELECT gen_random_uuid(), type_id, d, d + interval '10 minutes', 1, $2, $1
      FROM sample_types, generate_series(now() - interval '60 days', now() - interval '20 minutes', interval '3 days') d
     WHERE kind = 'category' AND identifier <> 'HKCategoryTypeIdentifierSleepAnalysis'`, IPHONE, source);
  await q(`INSERT INTO category_samples (uuid, type_id, start_ts, end_ts, value, source_id, user_id)
    SELECT gen_random_uuid(), type_id, d + make_interval(mins => s.a), d + make_interval(mins => s.b), s.v, $2, $1
      FROM sample_types, generate_series(date_trunc('day', now(), '${ZONE}') - interval '60 days 40 minutes', now() - interval '10 hours', interval '1 day') d,
           (VALUES (0, 70, 3), (70, 115, 4), (115, 150, 5), (150, 275, 3), (275, 282, 2), (282, 330, 5), (330, 400, 3), (400, 440, 5)) s (a, b, v)
     WHERE identifier = 'HKCategoryTypeIdentifierSleepAnalysis'`, IPHONE, source);
  const heart = "HKQuantityTypeIdentifierHeartRate";
  await q(`INSERT INTO workouts (uuid, activity_type, start_ts, end_ts, duration_s, energy_kcal, distance_m, stats_detail, events, metadata, source_id, user_id)
    SELECT CASE n WHEN 1 THEN $3::uuid ELSE gen_random_uuid() END, CASE n % 2 WHEN 1 THEN 'running' ELSE 'cycling' END,
           now() - make_interval(days => n), now() - make_interval(days => n) + interval '45 minutes', 2700, 420 + n, 7800 + n * 90, $4, $5, '{"HKIndoorWorkout": false}', $2, $1
      FROM generate_series(1, 20) n`, IPHONE, source, WORKOUT, { [heart]: { min: 98, avg: 141, max: 168, sum: null } },
    JSON.stringify([{ type: "lap", start: Date.now() - 86_400_000, end: Date.now() - 85_800_000 }]));
  await q(`INSERT INTO workout_route_points (workout_uuid, ts, lat, lon, altitude_m, speed_mps, user_id)
    SELECT $2, now() - interval '1 day' + make_interval(secs => n * 10), 37.77 + n * 0.0002, -122.45 + (n % 40) * 0.0002, 40 + n % 30, 2.8, $1 FROM generate_series(0, 260) n`, IPHONE, WORKOUT);
  await q(`INSERT INTO workout_series_points (workout_uuid, type_id, ts, value, user_id)
    SELECT $2, type_id, now() - interval '1 day' + make_interval(secs => n * 10), 120 + n % 40, $1 FROM sample_types, generate_series(0, 260) n WHERE identifier = $3`, IPHONE, WORKOUT, heart);
  await q(`INSERT INTO activity_summaries (date, user_id, move_kcal, move_goal_kcal, exercise_min, exercise_goal_min, stand_hours, stand_goal_hours)
    SELECT (now() AT TIME ZONE '${ZONE}')::date - n, $1, 478, 600, 34, 30, 9, 12 FROM generate_series(0, 20) n`, IPHONE);

  await q("INSERT INTO external_types (platform, name) VALUES ('health_connect', 'StepsRecord') ON CONFLICT DO NOTHING");
  const { rows: [{ store }] } = await q("INSERT INTO data_stores (user_id, platform, arrival) VALUES ($1, 'health_connect', 'phone') RETURNING store_id AS store", ANDROID);
  await q(`INSERT INTO platform_totals (user_id, store_id, installation_id, external_type_id, field, metric_id, day, time_zone, value)
    SELECT $1, $2, 'made-up', external_type_id, 'count', (SELECT metric_id FROM metrics WHERE key = 'steps'), (now() AT TIME ZONE $3)::date, $3, 1234
      FROM external_types WHERE name = 'StepsRecord'`, ANDROID, store, ZONE);

  // An administrator, who may open every page there is.
  const { rows: [{ id }] } = await q("INSERT INTO auth.accounts (user_id, email, password_hash, is_admin) VALUES ($1, $2, 'none', true) RETURNING id", IPHONE, `${IPHONE}@example.com`);
  await q("INSERT INTO auth.sessions (id, account_id, expires_at) VALUES ($1, $2, now() + interval '1 day')", createHash("sha256").update(Buffer.from(TOKEN, "base64url")).digest(), id);
  await q("CALL refresh_continuous_aggregate('quantity_rollups', now() - interval '400 days', now())");
  await db.end();
}

const servers = [];
async function start(dir, port, env) {
  const child = spawn(process.execPath, [join(dir, "node_modules/next/dist/bin/next"), "start", "-p", String(port), "-H", "127.0.0.1"],
    { cwd: dir, stdio: ["ignore", "ignore", process.env.VERBOSE ? "inherit" : "ignore"], env: { PATH: process.env.PATH, NODE_ENV: "production", PULS_TIME_ZONE: ZONE, ...env } });
  servers.push(child);
  for (let i = 0; i < 100; i++) {
    if (child.exitCode != null) break;
    if (await fetch(`http://127.0.0.1:${port}/api/healthz`).then(() => true, () => false)) return port;
    await sleep(200);
  }
  throw new Error(`${dir} did not start`);
}

const sheets = new Map();
async function get(port, path, headers) {
  // A crawler gets the finished page at once, not in pieces that arrive in any order.
  const res = await fetch(`http://127.0.0.1:${port}${path}`, { redirect: "manual", headers: { "user-agent": "Googlebot", ...headers } });
  const html = await res.text();
  const css = [];
  for (const [, href] of html.matchAll(/<link rel="stylesheet" href="([^"]+)"/g)) {
    const key = port + href;
    if (!sheets.has(key)) sheets.set(key, await (await fetch(`http://127.0.0.1:${port}${href}`)).text());
    css.push(sheets.get(key));
  }
  return { answer: `${res.status} ${res.headers.get("location") ?? ""}`, html: comparable(html), css: css.join("\n").replace(/\/_next\/static\/[^)"']+/g, "asset") };
}

/** Without scripts, nonces, hashed file names, form action IDs and React's own numbering. */
function comparable(html) {
  const ids = new Map();
  return html
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/g, "")
    .replace(/<link\b[^>]*>/g, "")
    .replace(/<!--[^>]*-->/g, "")
    .replace(/ nonce="[^"]*"/g, "")
    .replace(/&quot;id&quot;:&quot;[0-9a-f]{42}&quot;/g, "action")
    .replace(/\/_next\/static\/[^"')\s]+/g, "asset")
    .replace(/_R_\w*_|_S_\w*_/g, (id) => ids.get(id) ?? (ids.set(id, `id${ids.size}`), ids.get(id)))
    .replace(/></g, ">\n<");
}

/** Null when the same, else where they part. */
function difference(a, b) {
  if (a.answer !== b.answer) return `answers ${a.answer.trim()} and now ${b.answer.trim()}`;
  if (a.html !== b.html) {
    const [x, y] = [a.html.split("\n"), b.html.split("\n")];
    const i = x.findIndex((line, n) => line !== y[n]);
    const at = i < 0 ? x.length : i;
    return `\n    was ${(x[at] ?? "(end)").slice(0, 300)}\n    now ${(y[at] ?? "(end)").slice(0, 300)}`;
  }
  // New rules are fine; one that is gone or changed is not.
  const rules = new Set(b.css.split("}"));
  const gone = a.css.split("}").find((rule) => !rules.has(rule));
  return gone == null ? null : `a style is gone or changed: ${gone.trim().slice(0, 200)}`;
}

async function compare(what, [was, now], list, headers, home = "200") {
  // Without this, two viewers that both refuse everything would look the same.
  const { answer } = await get(was, "/", headers);
  if (!answer.startsWith(home)) throw new Error(`${what}: the base answers / with ${answer}`);
  const queue = [...list];
  const different = [];
  let pages = 0;
  await Promise.all(Array.from({ length: 4 }, async () => {
    for (let path; (path = queue.shift()) != null;) {
      // "3 minutes ago" can turn between the two answers, so a difference counts
      // only when it stays.
      let found;
      for (let tries = 0; tries < 3; tries++) {
        if (tries) await sleep(1000);
        const [a, b] = await Promise.all([get(was, path, headers), get(now, path, headers)]);
        found = difference(a, b);
        if (a.answer.startsWith("5")) throw new Error(`${what} ${path}: the base answers ${a.answer}`);
        if (a.answer.startsWith("200")) pages += tries ? 0 : 1;
        if (!found) break;
      }
      if (found) different.push(`  ${path}: ${found}`);
    }
  }));
  console.log(`${what}: ${list.length} addresses, ${pages} of them pages, ${different.length} different`);
  if (different.length) console.log(different.sort().slice(0, 20).join("\n"));
  if (different.length > 20) console.log(`  and ${different.length - 20} more`);
  return different.length;
}

let failed = 1;
try {
  for (const dir of [base, head]) if (!existsSync(join(dir, ".next/BUILD_ID"))) throw new Error(`${dir} is not built`);
  await addPeople();
  const pair = (port, env) => Promise.all([start(base, port, env), start(head, port + 1, env)]);
  const accounts = {
    DATABASE_URL: WEB_APP_DATABASE_URL, WEB_ACCOUNTS: "true", WEB_SIGNUPS: "true", TRUST_PROXY_HEADERS: "true",
    WEB_PUBLIC_URL: "https://viewer.example", PULS_PUBLIC_INGEST_URL: "https://sync.example",
    WEB_BUSINESS: "true", WEB_BUSINESS_DATABASE_URL: BUSINESS_APP_DATABASE_URL, WEB_BUSINESS_SECRET: "made-up".repeat(6),
  };
  const https = { host: "viewer.example", "x-forwarded-proto": "https", "x-forwarded-for": "198.51.100.1" };
  const [open, signedIn] = [await pair(4310, { DATABASE_URL }), await pair(4320, accounts)];
  failed = await compare("without accounts", open, paths, { cookie: `puls-user=${IPHONE}` });
  failed += await compare("signed in", signedIn, paths, { ...https, cookie: `__Host-puls-session=${TOKEN}` });
  failed += await compare("signed out", signedIn, paths.filter((p) => !p.startsWith("/type/")), https, "303");
} finally {
  for (const s of servers) s.kill();
}
process.exitCode = failed ? 1 : 0;
