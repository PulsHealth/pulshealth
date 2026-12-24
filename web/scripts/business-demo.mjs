// PulsHealth for businesses to click through on one machine, with made-up
// businesses and people (scripts/business-demo.sh starts it with a throwaway
// database). It runs the viewer from this checkout, seeds it through the same
// API an iPhone uses (pretend-iphone.mjs), then keeps a few iPhones sending.
// Nothing here is for a real server: the passwords and the secret are below.
//
//   ADMIN_DATABASE_URL=… WEB_DB_PASSWORD=… BUSINESS_DB_PASSWORD=… node scripts/business-demo.mjs

import { spawn } from "node:child_process";
import { randomUUID } from "node:crypto";
import http from "node:http";
import net from "node:net";
import { fileURLToPath } from "node:url";

import pg from "pg";

import { hashPassword } from "../lib/accounts/password.ts";
import { collectionKey, inviteCode, newPublicId, personToken, sha256 } from "../lib/business/tokens.ts";
import { PretendIphone } from "./pretend-iphone.mjs";
import { PretendStripe } from "./pretend-stripe.mjs";
import { setUp } from "./stripe-setup.mjs";

const ADMIN_URL = process.env.ADMIN_DATABASE_URL;
if (!ADMIN_URL) throw new Error("ADMIN_DATABASE_URL is not set; start this with scripts/business-demo.sh");
const PORT = Number(process.env.DEMO_PORT ?? 4000);
const SERVER_PORT = PORT + 1;
const NEXT_PORT = PORT + 2;
const ORIGIN = `http://localhost:${PORT}`;
// A test key of your own uses Stripe's real test mode instead of the stand-in.
const OWN_STRIPE = process.env.WEB_STRIPE_KEY;
const STRIPE_SECRET = "whsec_business_demo";
const STRIPE_URL = `http://localhost:${PORT + 3}`;
const PASSWORD = "try pulshealth";
const SECRET = "business-demo-secret-business-demo-secret";
const role = (user, password) => {
  const url = new URL(ADMIN_URL);
  Object.assign(url, { username: user, password });
  return url.href;
};
const sql = new pg.Pool({ connectionString: ADMIN_URL, max: 6 });

// ── the viewer, and a front door that stands in for its TLS proxy ──────────
const viewer = spawn(process.execPath, [fileURLToPath(new URL("../node_modules/next/dist/bin/next", import.meta.url)), "dev", "-p", String(NEXT_PORT)], {
  cwd: fileURLToPath(new URL("..", import.meta.url)),
  // Its warnings about development mode are nobody's business here; DEMO_LOG=1 shows them.
  stdio: ["ignore", "pipe", process.env.DEMO_LOG ? "inherit" : "ignore"],
  env: {
    ...process.env, NEXT_TELEMETRY_DISABLED: "1", WEB_DEMO_QUIET: "true", WEB_ACCOUNTS: "true", WEB_SIGNUPS: "true", TRUST_PROXY_HEADERS: "true", WEB_PUBLIC_URL: ORIGIN, DATABASE_URL: role("web_app", process.env.WEB_DB_PASSWORD),
    WEB_BUSINESS: "true", WEB_BUSINESS_ALLOW_PRIVATE: "true", WEB_BUSINESS_SECRET: SECRET, WEB_BUSINESS_DATABASE_URL: role("business_app", process.env.BUSINESS_DB_PASSWORD),
    WEB_STRIPE_KEY: OWN_STRIPE || "sk_test_demo", WEB_STRIPE_WEBHOOK_SECRET: STRIPE_SECRET, WEB_STRIPE_API: OWN_STRIPE ? "" : STRIPE_URL,
  },
});
viewer.stdout.on("data", (d) => {
  const code = /agreement code is (\d{6})/.exec(String(d));
  if (code) console.log(`\n  The code to sign the agreement is ${code[1]} (a real server emails it).\n`);
});
viewer.on("exit", (code) => process.exit(code ?? 1));
for (const signal of ["SIGINT", "SIGTERM"]) process.on(signal, () => viewer.kill() && process.exit(0));

http
  .createServer((q, r) => {
    // Accounts mode refuses anything but https, which a TLS proxy would say.
    const headers = { ...q.headers, host: `localhost:${PORT}`, "x-forwarded-proto": "https", "x-forwarded-for": "198.51.100.7" };
    const up = http.request({ host: "127.0.0.1", port: NEXT_PORT, method: q.method, path: q.url, headers }, (s) => {
      const out = { ...s.headers };
      delete out["strict-transport-security"];
      const csp = out["content-security-policy"];
      if (csp) out["content-security-policy"] = String(csp).replace(/upgrade-insecure-requests;?/, "");
      r.writeHead(s.statusCode, out);
      s.pipe(r);
    });
    up.on("error", () => r.writeHead(503, { "Retry-After": "2" }).end("Starting. Reload in a moment."));
    q.pipe(up);
  })
  .on("upgrade", (q, socket, head) => {
    const headers = { ...q.headers, host: `localhost:${NEXT_PORT}`, origin: `http://localhost:${NEXT_PORT}` };
    const up = net.connect(NEXT_PORT, "127.0.0.1", () => {
      up.write(`${q.method} ${q.url} HTTP/1.1\r\n${Object.entries(headers).map(([k, v]) => `${k}: ${v}`).join("\r\n")}\r\n\r\n`);
      up.write(head);
      up.pipe(socket).pipe(up);
    });
    up.on("error", () => socket.destroy());
    socket.on("error", () => up.destroy());
  })
  .listen(PORT, "0.0.0.0");

// ── payments ───────────────────────────────────────────────────────────────
if (!OWN_STRIPE) {
  const webhook = (body, signature) => fetch(`${ORIGIN}/api/business/stripe`, { method: "POST", body, headers: { "Stripe-Signature": signature } });
  await new PretendStripe({ url: STRIPE_URL, webhook, secret: STRIPE_SECRET }).listen(PORT + 3);
}
await setUp({ key: OWN_STRIPE || "sk_test_demo", api: OWN_STRIPE ? undefined : STRIPE_URL, log: () => {} });

// ── a business's own server: takes readings from people with a good token ──
http
  .createServer(async (q, r) => {
    const user = String(q.headers["x-user-id"] ?? "");
    const token = String(q.headers.authorization ?? "").replace("Bearer ", "");
    const { rows } = await sql.query("SELECT id::text, key_version FROM business.collections");
    const ok = rows.some((c) => token === personToken(collectionKey(SECRET, c.id, c.key_version), user));
    q.resume().on("end", () => r.writeHead(ok ? 200 : 401, { "Content-Type": "application/json" }).end(JSON.stringify(ok ? { ok: true, stored: true, features: ["batches", "surveys", "surveyEvents"] } : { error: "unauthorized" })));
  })
  .listen(SERVER_PORT);
const serverUrl = `http://localhost:${SERVER_PORT}`;

// ── made-up businesses ─────────────────────────────────────────────────────
const TERMS = /TERMS_VERSION = "([^"]+)"/.exec(await (await import("node:fs/promises")).readFile(new URL("../lib/business/terms.ts", import.meta.url), "utf8"))[1];
async function account(email, admin = false) {
  const user = randomUUID();
  await sql.query("INSERT INTO users (id) VALUES ($1)", [user]);
  await sql.query("INSERT INTO auth.accounts (user_id, email, password_hash, is_admin) VALUES ($1, $2, $3, $4)", [user, email, await hashPassword(PASSWORD), admin]);
  return user;
}
async function business({ name, email, plan, title, definition, ethicsRef = "", endsAt = null }) {
  const [user, org, collection, group] = [await account(email), randomUUID(), randomUUID(), randomUUID()];
  const publicId = newPublicId("col");
  await sql.query("INSERT INTO auth.business_users (user_id) VALUES ($1)", [user]);
  await sql.query("INSERT INTO business.organizations (id, name, plan, contact_email, privacy_url, created_at) VALUES ($1, $2, $3, $4, 'https://example.com/privacy', now() - interval '60 days')", [org, name, plan, email]);
  await sql.query("INSERT INTO business.staff (user_id, org_id) VALUES ($1, $2)", [user, org]);
  await sql.query("INSERT INTO business.agreements (org_id, name, email, version) VALUES ($1, 'Jonas Weber', $2, $3)", [org, email, TERMS]);
  await sql.query("INSERT INTO business.collections (id, org_id, public_id, title, definition, server_url, ethics_ref, ends_at, server_checked_at, server_result, created_at) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, now(), 'ok', now() - interval '60 days')", [
    collection, org, publicId, title, definition, serverUrl, ethicsRef, endsAt,
  ]);
  await sql.query("INSERT INTO business.invites (id, org_id, collection_id, kind, code_hash) VALUES ($1, $2, $3, 'group', $4)", [group, org, collection, sha256(inviteCode(SECRET, group, "group"))]);
  const link = async (label, ref) => {
    const id = randomUUID();
    await sql.query("INSERT INTO business.invites (id, org_id, collection_id, kind, short, code_hash, label, ref, person_id) VALUES ($1, $2, $3, 'personal', true, $4, $5, $6, gen_random_uuid())", [id, org, collection, sha256(inviteCode(SECRET, id, "personal")), label, ref]);
    return `${ORIGIN}/join/${inviteCode(SECRET, id, "personal")}`;
  };
  return { org, collection, publicId, link, everyone: `${ORIGIN}/join/${inviteCode(SECRET, group, "group")}` };
}
const emailOf = (name) => `${name.split(" ")[0].toLowerCase()}@example.com`;
/** Joins, sends, and then has done so for `days` days. */
async function person(b, name, ref, days, options = {}) {
  const phone = new PretendIphone({ link: await b.link(name, ref) });
  await phone.join({ name, email: emailOf(name), routes: options.routes ?? true });
  await phone.sync({ days });
  const id = (await sql.query("SELECT id::text FROM business.members WHERE install_id = $1", [phone.installId])).rows[0].id;
  // The invitation went out and was used back then, too.
  await sql.query("UPDATE business.members SET joined_at = now() - make_interval(days => $2), first_data_at = now() - make_interval(days => $2) WHERE id = $1", [id, days]);
  await sql.query("UPDATE business.invites i SET created_at = now() - make_interval(days => $2 + 1), opened_at = now() - make_interval(days => $2), used_at = now() - make_interval(days => $2) FROM business.members m WHERE m.id = $1 AND i.id = m.invite_id", [id, days]);
  await sql.query("UPDATE business.events SET created_at = created_at - make_interval(days => $2) WHERE member_id = $1", [id, days]);
  await sql.query("DELETE FROM business.member_days WHERE member_id = $1", [id]);
  await sql.query(
    `INSERT INTO business.member_days (org_id, member_id, day, type, records, bytes)
     SELECT t.org_id, t.member_id, d::date, t.type, n, n * CASE WHEN t.type = 'HKWorkoutTypeIdentifier' THEN 48000 WHEN t.type = 'routes' THEN 90000 ELSE 400 END
       FROM business.member_types t, generate_series(current_date - least($2, 40), current_date, interval '1 day') d,
            LATERAL (SELECT CASE WHEN t.type IN ('HKWorkoutTypeIdentifier', 'routes') THEN (hashtext(t.member_id::text || d::text) % 3 = 0)::int ELSE 1 + abs(hashtext(t.type || t.member_id::text || d::text)) % 4 END AS n) x
      WHERE t.member_id = $1 AND n > 0 AND d::date <= current_date - $3::int`,
    [id, days, options.stopped ?? 0],
  );
  phone.memberId = id;
  return phone;
}

console.log("Starting the viewer and making up some businesses…");
for (let i = 0; i < 120; i += 1) {
  if (await fetch(`${ORIGIN}/api/healthz`).then((r) => r.ok, () => false)) break;
  await new Promise((done) => setTimeout(done, 1000));
}
await account("admin@example.com", true);
await sql.query("SELECT business.join_waitlist('hello@tidewater.example', 'Tidewater Running Club', 'up_to_50', 'Weekly training for 30 runners')");

const [WORKOUT, WEIGHT, FAT, STEPS] = ["HKWorkoutTypeIdentifier", "HKQuantityTypeIdentifierBodyMass", "HKQuantityTypeIdentifierBodyFatPercentage", "HKQuantityTypeIdentifierStepCount"];
const gym = await business({
  name: "Northside Strength", email: "gym@example.com", plan: "team", title: "Share your training with your coach",
  definition: { types: [WORKOUT, WEIGHT, FAT], daily: [STEPS], workouts: ["enhanced"], routes: "optional", cadence: "ongoing", history: "12m", known: "name_email" },
});
const people = [];
for (const [name, ref, days, options] of [
  ["Marco Vidal", "c-1042", 58], ["Lena Fischer", "c-1007", 55, { stopped: 6 }], ["Ana Souza", "c-1018", 51], ["Priya Raman", "c-1027", 46], ["Noah Lindqvist", "c-1015", 44], ["Jun Watanabe", "c-1009", 41],
  ["Elena Rossi", "c-1033", 33], ["Ida Holm", "c-1031", 30, { routes: false }], ["Rosa Klein", "c-1072", 21], ["Theo Baptiste", "c-1073", 17], ["Sam Okafor", "c-1060", 12], ["Mina Park", "c-1061", 8], ["Oscar Nilsen", "c-1064", 3], ["Dana Cole", "c-1066", 2],
]) people.push(await person(gym, name, ref, days, options));
const by = Object.fromEntries(people.map((p, i) => [["marco", "lena", "ana", "priya", "noah", "jun"][i] ?? i, p]));
await by.marco.sync({ silent: [WEIGHT] });
await sql.query("UPDATE business.member_types SET last_sent_at = now() - interval '9 days' WHERE member_id = $1 AND type = $2", [by.marco.memberId, WEIGHT]);
await sql.query("DELETE FROM business.member_days WHERE member_id = $1 AND type = $2 AND day > current_date - 9", [by.marco.memberId, WEIGHT]);
await by.ana.sync({ readableSince: Date.now() - 30 * 86_400_000 });
await by.noah.change("pause");
await by.jun.change("leave");
// The viewer's own clock notices the silence within a quarter of a minute.
await sql.query("UPDATE business.members SET last_checkin_at = now() - interval '6 days', last_sent_at = now() - interval '6 days' WHERE id = $1", [by.lena.memberId]);
await gym.link("Elio Greco", "c-1074");
await gym.link("Hana Sato", "c-1075");
// Two people found the link for everyone, and wait for a yes.
await sql.query("UPDATE business.collections SET approve = true, listed = 'anyone' WHERE id = $1", [gym.collection]);
for (const [name, email] of [["Bram de Vries", "bram@example.com"], ["Nadia Haddad", "nadia@example.com"]]) await new PretendIphone({ link: gym.everyone }).join({ name, email });

// What the gym sent: messages, surveys, and a request for sleep.
const inbox = (statement, params) => sql.query(statement, params);
const DAY = 86_400_000;
const number = (text, help) => ({ kind: "number", text, unit: "cm", required: false, ...(help && { help }) });
const SURVEYS = [
  ["Weekly reflection", { repeat: "weekly", start: -29, dueDays: 2 }, 30, [
    { kind: "scale", text: "How hard did training feel this week?", min: 1, max: 10, minLabel: "very easy", maxLabel: "all I had", required: true },
    { kind: "choice", text: "How did you sleep?", options: ["Well", "OK", "Badly"], multiple: false, required: true },
    { kind: "text", text: "Anything sore or painful?", required: false },
  ]],
  ["Measurements", { repeat: "monthly", start: -3, dueDays: 5 }, 20, [number("Waist", "Around your belly button."), number("Hips", "At the widest point."), number("Chest")]],
  ["How did it feel?", { repeat: "event", when: { kind: "workout" }, lockScreen: true, start: null, dueDays: 1 }, 12, [
    { kind: "choice", text: "How did it feel?", options: ["Great", "Good", "Hard", "Too much"], multiple: false, required: true },
    { kind: "text", text: "Anything to add?", required: false },
  ]],
  ["Pain or injury", { repeat: "event", when: { kind: "anytime" }, lockScreen: false, start: null, dueDays: 1 }, 11, [{ kind: "text", text: "Where does it hurt?", required: true }]],
  ["About you", { repeat: "joining", start: null, dueDays: 14 }, 25, [{ kind: "text", text: "What do you want to achieve?", required: true }, { kind: "yesno", text: "Any injuries to work around?", required: true }]],
];
const day = (n) => new Date(Date.now() + n * DAY).toISOString().slice(0, 10);
for (const [words, days, to] of [["The gym is closed on January 1. Your plan moves to the 2nd.", 1, null], ["Great week! I moved your long run to Sunday.", 3, [people[8].memberId]], ["New plan from Monday: three strength days, two easy runs.", 9, null]]) {
  await inbox("INSERT INTO business.messages (org_id, collection_id, text, people, sent_at) VALUES ($1, $2, $3, $4, now() - make_interval(days => $5))", [gym.org, gym.collection, words, to, days]);
}
for (const [title, when, from, questions] of SURVEYS) {
  const schedule = { ...when, start: when.start && day(when.start), time: when.start ? "07:00" : "00:00" };
  await inbox("INSERT INTO business.surveys (org_id, collection_id, title, questions, schedule, created_at) VALUES ($1, $2, $3, $4, $5, now() - make_interval(days => $6))", [
    gym.org, gym.collection, title, JSON.stringify(questions.map((q, i) => ({ ...q, id: `q${i + 1}` }))), JSON.stringify(schedule), from,
  ]);
}
const SLEEP = "HKCategoryTypeIdentifierSleepAnalysis";
await inbox("UPDATE business.collections SET inbox_at = now(), definition = jsonb_set(jsonb_set(definition, '{types}', definition -> 'types' || $2::jsonb), '{optional}', $2::jsonb) WHERE id = $1", [gym.collection, JSON.stringify([SLEEP])]);
await inbox("INSERT INTO business.requests (org_id, collection_id, note, keys, created_at) VALUES ($1, $2, 'Your sleep helps me plan your rest days.', $3, now() - interval '1 day')", [gym.org, gym.collection, JSON.stringify([SLEEP])]);
for (const [i, p] of people.entries()) {
  const found = await p.inbox().catch(() => null);
  if (!found) continue;
  if (found.request && i % 4 !== 1) await p.answerRequest(found.request, i % 5 !== 2);
  for (const s of found.surveys) for (const r of s.rounds) if (r.opens.slice(0, 10) <= day(0) && (i + s.title.length) % 3 !== 0) await p.answerSurvey(s, r, { answeredAt: Date.now() - (i + 1) * 5_000_000 });
}

const study = await business({
  name: "Harbor Sleep Study", email: "study@example.com", plan: "organization", title: "How sleep changes with age", ethicsRef: "ERB 2026-114", endsAt: new Date(Date.now() + 200 * 86_400_000),
  definition: { types: ["HKQuantityTypeIdentifierRestingHeartRate", "HKQuantityTypeIdentifierHeartRateVariabilitySDNN"], daily: [STEPS], workouts: [], routes: "off", cadence: "ongoing", history: "all", known: "code" },
});

// Approved to pay, and has not chosen a plan yet.
const club = await business({
  name: "Tidewater Runners", email: "club@example.com", plan: "solo", title: "Your training with Tidewater",
  definition: { types: [WORKOUT], daily: [STEPS], workouts: [], routes: "off", cadence: "ongoing", history: "30d", known: "name" },
});
await sql.query("UPDATE business.organizations SET billing = 'paid' WHERE id = $1", [club.org]);

const COUNT = Number(process.env.DEMO_STUDY_PEOPLE ?? 180);
for (let i = 0; i < COUNT; i += 6) {
  const some = await Promise.all(Array.from({ length: Math.min(6, COUNT - i) }, (_, j) => person(study, "", `HS-${4001 + i + j}`, 2 + Math.floor(((COUNT - i - j) / COUNT) ** 1.6 * 80))));
  if (i % 48 === 0) await some[0].sync({ silent: [STEPS] });
  if (i % 60 === 0) await sql.query("UPDATE business.members SET last_checkin_at = now() - interval '5 days' WHERE id = $1", [some[1].memberId]);
}

console.log(`
  The public page        ${ORIGIN}/business
  Password for everyone  ${PASSWORD}

  You, approving         admin@example.com   ${ORIGIN}/admin/businesses
  A gym on Team          gym@example.com     ${ORIGIN}/business/home
  A sleep study          study@example.com   ${ORIGIN}/business/home

  A club that pays       club@example.com    ${ORIGIN}/business/settings/plan
  ${OWN_STRIPE ? "Payments use your Stripe account's test mode: card 4242 4242 4242 4242." : "Payments go to a pretend Stripe. With WEB_STRIPE_KEY=sk_test_… they use Stripe's own test mode."}

  A made-up iPhone joins from any invitation link:
    docker exec puls-business-demo node scripts/pretend-iphone.mjs '<link>' --name "Your name"

  A new collection's server address: ${serverUrl}
  Use a private window for each account. Press Ctrl+C to stop and delete it all.
`);
// Six iPhones keep sending, so the pages move.
setInterval(() => {
  const phone = people[6 + Math.floor(Math.random() * (people.length - 6))];
  phone.sync().catch(() => {});
}, 20_000);
