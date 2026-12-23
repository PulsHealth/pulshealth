// One made-up business on a real viewer, for trying PulsHealth Share and for
// App Review (docs/business.md, "A made-up business to try"). Prints SQL for
// the database's superuser and changes nothing itself; what to send to whom
// goes to stderr. Needs Node only, no packages.
//
//   sample-business.mjs create --server https://… --url https://<viewer> [--email …]
//   sample-business.mjs key       the PULS_COLLECTION_KEYS line for its test server
//   sample-business.mjs remove    deletes all of it from the viewer
//
// WEB_BUSINESS_SECRET must be the viewer's. The ids are fixed, so `create`
// again keeps the links and everyone who joined, and signs the current terms.

import { readFileSync } from "node:fs";
import { parseArgs } from "node:util";

import { collectionKey, displayCode, inviteCode, sha256 } from "../lib/business/tokens.ts";

const { values: o, positionals: [command] } = parseArgs({
  allowPositionals: true,
  options: { server: { type: "string" }, url: { type: "string" }, email: { type: "string", default: "sample-studio@example.com" } },
});
const SECRET = process.env.WEB_BUSINESS_SECRET ?? "";
const quit = (why) => {
  console.error(why);
  process.exit(2);
};
if (!["create", "key", "remove"].includes(command)) quit("usage: sample-business.mjs create --server https://… --url https://… [--email …] | key | remove");
if (command !== "remove" && SECRET.length < 32) quit("WEB_BUSINESS_SECRET is not set to the viewer's.");

const id = (n) => `5a3b1e00-0000-4000-8000-${String(n).padStart(12, "0")}`;
const [USER, ORG] = [id(1), id(2)];
const quote = (value) => `'${String(value).replaceAll("'", "''")}'`;
const json = (value) => `${quote(JSON.stringify(value))}::jsonb`;

const [WORKOUT, WEIGHT, HEART, STEPS, SLEEP] = ["HKWorkoutTypeIdentifier", "HKQuantityTypeIdentifierBodyMass", "HKQuantityTypeIdentifierHeartRate", "HKQuantityTypeIdentifierStepCount", "HKCategoryTypeIdentifierSleepAnalysis"];
const base = { types: [WORKOUT, WEIGHT, HEART], daily: [STEPS], workouts: [], routes: "off", cadence: "ongoing", history: "30d", optional: [HEART] };
// One for each app: PulsHealth itself shows no message, survey or request.
const COLLECTIONS = [
  { id: id(11), invite: id(12), publicId: "col_SAMPLE000001", app: "PulsHealth", title: "Try sharing with a made-up studio", definition: { ...base, known: "name" } },
  { id: id(21), invite: id(22), publicId: "col_SAMPLE000002", app: "PulsHealth Share", title: "Try coaching with a made-up studio", definition: { ...base, types: [...base.types, SLEEP], optional: [HEART, SLEEP], later: [SLEEP], known: "name_email" } },
];
const share = COLLECTIONS[1];
const NOTICE = `Sample Studio is not a real business. It was made up by the developer of PulsHealth, so that people can try joining one.

What you share goes to a test server run by the developer. It is used for nothing, shown to nobody else, and deleted when the test ends.

Please use a made-up name and email. You can leave at any time in the app. To have your data deleted sooner, write to the developer at the support address on pulshealth.com.`;
const WELCOME = "Welcome! This studio is made up, so nobody will write back. Your survey is open, and we ask how each workout felt.";
const SURVEYS = [
  ["About you", { repeat: "joining", start: null, time: "00:00", dueDays: 14 }, [
    { id: "q1", kind: "text", text: "What do you want to achieve?", required: true },
    { id: "q2", kind: "yesno", text: "Any injuries to work around?", required: true },
    { id: "q3", kind: "scale", text: "How active are you?", min: 1, max: 10, minLabel: "not at all", maxLabel: "very", required: false },
  ]],
  ["Daily check-in", { repeat: "daily", start: new Date(Date.now() - 86_400_000).toISOString().slice(0, 10), time: "00:00", dueDays: 0 }, [
    { id: "q1", kind: "choice", text: "How did you sleep?", options: ["Well", "OK", "Badly"], multiple: false, required: true },
    { id: "q2", kind: "number", text: "How many glasses of water yesterday?", unit: "glasses", required: false },
  ]],
  ["How did it feel?", { repeat: "event", when: { kind: "workout" }, lockScreen: true, start: null, time: "00:00", dueDays: 1 }, [
    { id: "q1", kind: "choice", text: "How did it feel?", options: ["Easy", "Good", "Hard"], multiple: false, required: true },
    { id: "q2", kind: "scale", text: "How hard was it?", min: 1, max: 10, minLabel: "very easy", maxLabel: "all I had", required: false },
    { id: "q3", kind: "text", text: "Anything to add?", required: false },
  ]],
  ["Pain or injury", { repeat: "event", when: { kind: "anytime" }, lockScreen: false, start: null, time: "00:00", dueDays: 1 }, [
    { id: "q1", kind: "text", text: "Where does it hurt?", required: true },
    { id: "q2", kind: "scale", text: "How bad is it?", min: 0, max: 10, minLabel: "nothing", maxLabel: "the worst", required: true },
    { id: "q3", kind: "yesno", text: "Did it stop you from training?", required: false },
  ]],
];

// A message or a request reaches only those who had joined, so each new person
// gets theirs a few seconds after joining, from a job of the database's own.
const JOB = "business.sample_welcome";
const dropJob = `
SELECT public.delete_job(job_id) FROM timescaledb_information.jobs WHERE proc_schema = 'business' AND proc_name = 'sample_welcome';
DROP PROCEDURE IF EXISTS ${JOB}(integer, jsonb);`;
const remove = `${dropJob}
DELETE FROM business.organizations WHERE id = ${quote(ORG)};
DELETE FROM auth.invites WHERE user_id = ${quote(USER)};
DELETE FROM auth.accounts WHERE user_id = ${quote(USER)};
DELETE FROM public.users WHERE id = ${quote(USER)};`;

function create() {
  for (const [name, value] of [["--server", o.server], ["--url", o.url]]) {
    if (!URL.canParse(value ?? "") || new URL(value).pathname !== "/") quit(`${name} needs an address without a path, such as https://sample.example.com.`);
  }
  const [server, url] = [new URL(o.server).origin, new URL(o.url).origin];
  const email = quote(o.email.trim().toLowerCase());
  const terms = /TERMS_VERSION = "([^"]+)"/.exec(readFileSync(new URL("../lib/business/terms.ts", import.meta.url), "utf8"))[1];
  console.error(`Sample Studio, signing in as ${o.email}\nUser for its password link (make web-invite): ${USER}\n`);
  for (const c of COLLECTIONS) {
    const code = inviteCode(SECRET, c.invite, "group");
    console.error(`${c.app}: ${url}/join/${code}\n  code ${displayCode(code)}, for any number of people`);
  }
  return `
INSERT INTO public.users (id) VALUES (${quote(USER)}) ON CONFLICT DO NOTHING;
INSERT INTO auth.business_users (user_id) VALUES (${quote(USER)}) ON CONFLICT DO NOTHING;
-- No alerts: nobody reads that address.
INSERT INTO business.organizations (id, name, plan, contact_email, privacy_text, alerts) VALUES (${quote(ORG)}, 'Sample Studio', 'organization', ${email}, ${quote(NOTICE)}, false)
  ON CONFLICT (id) DO UPDATE SET contact_email = EXCLUDED.contact_email, privacy_text = EXCLUDED.privacy_text;
INSERT INTO business.staff (user_id, org_id) VALUES (${quote(USER)}, ${quote(ORG)}) ON CONFLICT DO NOTHING;
INSERT INTO business.agreements (org_id, name, email, version)
  SELECT ${quote(ORG)}, 'PulsHealth (made-up business)', ${email}, ${quote(terms)}
   WHERE ${quote(terms)} IS DISTINCT FROM (SELECT version FROM business.agreements WHERE org_id = ${quote(ORG)} ORDER BY id DESC LIMIT 1);
${COLLECTIONS.map((c) => `
INSERT INTO business.collections (id, org_id, public_id, title, definition, server_url) VALUES (${quote(c.id)}, ${quote(ORG)}, ${quote(c.publicId)}, ${quote(c.title)}, ${json(c.definition)}, ${quote(server)})
  ON CONFLICT (id) DO UPDATE SET server_url = EXCLUDED.server_url, definition = EXCLUDED.definition;
INSERT INTO business.invites (id, org_id, collection_id, kind, code_hash) VALUES (${quote(c.invite)}, ${quote(ORG)}, ${quote(c.id)}, 'group', '\\x${sha256(inviteCode(SECRET, c.invite, "group")).toString("hex")}')
  ON CONFLICT (id) DO UPDATE SET revoked_at = NULL;`).join("")}
${SURVEYS.map(([title, schedule, questions], i) => `
INSERT INTO business.surveys (id, org_id, collection_id, title, questions, schedule) VALUES (${quote(id(31 + i))}, ${quote(ORG)}, ${quote(share.id)}, ${quote(title)}, ${json(questions)}, ${json(schedule)})
  ON CONFLICT (id) DO UPDATE SET questions = EXCLUDED.questions, schedule = EXCLUDED.schedule || jsonb_build_object('start', surveys.schedule -> 'start');`).join("")}
INSERT INTO business.requests (id, org_id, collection_id, note, keys) VALUES (${quote(id(41))}, ${quote(ORG)}, ${quote(share.id)}, 'Your sleep would help us plan your rest days.', ${json([SLEEP])}) ON CONFLICT DO NOTHING;
UPDATE business.collections SET inbox_at = greatest(now(), inbox_at + interval '1 millisecond') WHERE id = ${quote(share.id)};
${dropJob}
CREATE PROCEDURE ${JOB}(job_id integer, config jsonb) LANGUAGE plpgsql AS $$
DECLARE fresh uuid[];
BEGIN
  SELECT array_agg(m.id) INTO fresh FROM business.members m
   WHERE m.collection_id = ${quote(share.id)} AND m.state = 'joined'
     AND NOT EXISTS (SELECT 1 FROM business.messages x WHERE x.collection_id = m.collection_id AND x.people = ARRAY[m.id] AND x.sent_at >= m.joined_at);
  IF fresh IS NULL THEN RETURN; END IF;
  INSERT INTO business.messages (org_id, collection_id, text, people)
    SELECT ${quote(ORG)}, ${quote(share.id)}, ${quote(WELCOME)}, ARRAY[f] FROM unnest(fresh) f;
  -- Whoever answered it is not asked again, unless they left and joined once more.
  DELETE FROM business.request_answers WHERE request_id = ${quote(id(41))} AND member_id = ANY(fresh);
  UPDATE business.requests SET created_at = now() WHERE id = ${quote(id(41))};
  UPDATE business.collections SET inbox_at = greatest(now(), inbox_at + interval '1 millisecond') WHERE id = ${quote(share.id)};
END $$;
REVOKE ALL ON PROCEDURE ${JOB}(integer, jsonb) FROM PUBLIC;
SELECT public.add_job('${JOB}', INTERVAL '10 seconds');`;
}

if (command === "key") console.log(`PULS_COLLECTION_KEYS=${COLLECTIONS.map((c) => collectionKey(SECRET, c.id, 1)).join(",")}`);
else console.log(`\\set ON_ERROR_STOP on\nBEGIN;${command === "remove" ? remove : create()}\nCOMMIT;`);
