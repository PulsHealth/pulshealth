// An iPhone that is not one: joins a business's collection from an invitation
// link, sends made-up readings to the business's server and checks in here,
// exactly as docs/business.md, "For the iPhone app", describes. For trying
// PulsHealth for businesses, and for a business testing its own server.
//
//   node scripts/pretend-iphone.mjs <invitation link> [--name "Rosa Klein"]
//     [--email rosa@example.com]
//     [--code HS-4471] [--days 14] [--no-routes] [--id <uuid>]
//     [--silent <type>]    sends nothing of that type and reports it empty
//     [--then pause|resume|leave]
//     [--answer]           answers every open survey and says yes to more data
//
// The same --id is the same iPhone, so running it again sends the next data.

import { createHash, randomUUID } from "node:crypto";
import { parseArgs } from "node:util";

const DAY = 86_400_000;
const WORKOUT = "HKWorkoutTypeIdentifier";
/** Middle and spread of a made-up reading; anything else gets around 50 "count". */
const READINGS = {
  HKQuantityTypeIdentifierBodyMass: [78, 1.2, "kg"],
  HKQuantityTypeIdentifierBodyFatPercentage: [0.21, 0.01, "%"],
  HKQuantityTypeIdentifierStepCount: [8200, 3000, "count"],
  HKQuantityTypeIdentifierHeartRate: [68, 12, "count/min"],
  HKQuantityTypeIdentifierRestingHeartRate: [56, 3, "count/min"],
  HKQuantityTypeIdentifierHeartRateVariabilitySDNN: [48, 14, "ms"],
};

/** A straight run through the sea, so a made-up route is at nobody's home. */
const route = (workout) => ({
  route: { workoutUUID: workout.uuid, points: Array.from({ length: 30 }, (_, i) => ({ t: workout.start + i * 10_000, lat: i / 5000, lon: i / 5000, alt: 0, hAcc: 5, vAcc: 5, speed: 3, course: 45 })) },
});

/** What a question was asked after, with times and a name where there would be some. */
function about({ kind }, now) {
  if (kind === "workout") return { kind, start: now - 3_600_000, end: now - 600_000, id: randomUUID(), name: "running" };
  if (kind === "shortSleep") return { kind, start: now - 8 * 3_600_000, end: now - 3 * 3_600_000 };
  return { kind };
}

export class PretendIphone {
  /** @param {{ link: string, base?: string, installId?: string, fetch?: typeof fetch }} options */
  constructor({ link, base, installId = randomUUID(), fetch: send = fetch }) {
    const url = new URL(link);
    this.base = base ?? url.origin;
    this.code = url.pathname.split("/").pop();
    this.installId = installId;
    this.send = send;
  }

  async call(method, path, body, headers = {}) {
    const response = await this.send(`${this.base}/v1${path}`, {
      method,
      headers: { "Content-Type": "application/json", ...(this.token ? { Authorization: `Bearer ${this.token}` } : {}), ...headers },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const answer = await response.json();
    if (!response.ok) throw Object.assign(new Error(answer.message ?? `HTTP ${response.status}`), { status: response.status, code: answer.error, answer });
    return answer;
  }

  invitation() {
    return this.call("GET", `/join/${this.code}`);
  }
  /**
   * Asking twice is fine: the answer to the first may have been lost.
   * @param {{ name?: string, email?: string, code?: string, routes?: boolean, unavailable?: string[] }} person
   */
  async join({ name, email, code, routes = true, unavailable = [] }) {
    const invitation = (this.read ??= await this.invitation());
    const joined = await this.call("POST", `/join/${this.code}`, {
      installId: this.installId,
      consentVersion: invitation.consentVersion,
      adult: true,
      // Only what is asked for; without an email, as an app that does not know the field.
      ...(invitation.known === "code" ? { code: code ?? invitation.code } : { name, ...(invitation.asksEmail && email && { email }) }),
      selection: invitation.collection.items.filter((i) => (!i.optional || routes) && !unavailable.includes(i.key)).map((i) => i.key),
      ...(unavailable.length > 0 && { unavailable }),
    });
    this.token = joined.memberToken;
    this.connection = joined;
    return joined;
  }
  /** Messages, surveys, and a request for more data. */
  inbox() {
    return this.call("GET", "/connection/inbox");
  }
  /** Yes to everything asked for, or no. */
  async answerRequest(request, accept = true) {
    this.connection = await this.call("POST", "/connection/request", { id: request.id, accept, selection: accept ? request.items.map((i) => i.key) : [] });
    return this.connection;
  }
  /**
   * Answers one round of a survey: to the business's server, and once that
   * has it, to PulsHealth only that it was answered. One with `when` has no
   * rounds: the phone names it, says what it is about, and tells PulsHealth nothing.
   */
  async answerSurvey(survey, round = { round: `${survey.when.kind === "anytime" ? "log" : "event"}-${randomUUID()}` }, { answeredAt = Date.now(), person = "Pretend Person" } = {}) {
    const { server } = this.connection;
    const value = { scale: (q) => q.max - 2, number: () => 82, text: () => "All good.", yesno: () => true, choice: (q) => [q.options[0]] };
    const response = await this.send(`${server.url}/v1/surveys`, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${server.token}`, "X-User-ID": server.user },
      body: JSON.stringify({ id: randomUUID(), survey: survey.id, title: survey.title, round: round.round, person, answeredAt, ...(survey.when && { about: about(survey.when, answeredAt) }), answers: survey.questions.map((q) => ({ id: q.id, text: q.text, kind: q.kind, value: value[q.kind](q) })) }),
    });
    if (!response.ok) throw new Error(`${server.url} did not take the answers: ${response.status}`);
    if (survey.when) return this.connection;
    this.connection = await this.call("POST", `/connection/surveys/${survey.id}/done`, { round: round.round, answeredAt });
    return this.connection;
  }
  async change(what) {
    this.connection = await this.call("POST", `/connection/${what}`);
    return this.connection;
  }

  /** Turns optional items off or on: every key to share from now on. */
  async select(selection) {
    this.connection = await this.call("POST", "/connection/selection", { selection });
    return this.connection;
  }

  /** The readings of one item over the last `days` days, as sync protocol lines. */
  readings(key, days, now) {
    const daily = key.startsWith("daily:");
    // One value of an hour, week or month stands for the rest: this phone sends one a day.
    const [type, fn, period] = key.startsWith("aggregate:") ? key.split(":").slice(1) : [key.replace("daily:", "")];
    const [middle, spread, unit] = READINGS[type] ?? [50, 10, "count"];
    const lines = [];
    for (let d = days; d >= 1; d -= 1) {
      const start = Math.floor(now / DAY) * DAY - (d - 1) * DAY;
      // The same phone, item and day give the same reading, so resending repeats it.
      const hash = createHash("sha256").update(`${this.installId}:${key}:${start}`).digest();
      const value = middle + spread * (hash[0] / 128 - 1);
      const uuid = [hash.toString("hex", 0, 4), hash.toString("hex", 4, 6), `4${hash.toString("hex", 6, 8).slice(1)}`, `8${hash.toString("hex", 8, 10).slice(1)}`, hash.toString("hex", 10, 16)].join("-");
      const at = Math.min(start + 7 * 3_600_000, now - 60_000);
      if (daily || fn) {
        lines.push({ aggregate: { type, func: fn ?? (type.endsWith("StepCount") ? "sum" : "average"), intervalValue: 1, intervalUnit: period ?? "day", deviceFilter: "all", bucketStart: start, bucketEnd: start + (period === "hour" ? DAY / 24 : DAY), value: Math.round(value), unit } });
      } else if (type === WORKOUT) {
        if (hash[1] % 3 === 0) continue;
        const duration = 1800 + hash[2] * 10;
        lines.push({ uuid, type, kind: "workout", start: at - duration * 1000, end: at, sourceName: "Pretend iPhone", workout: { activityType: hash[3] % 2 ? "running" : "functionalStrengthTraining", duration, totalEnergyKcal: duration / 6 } });
      } else if (type in READINGS) {
        lines.push({ uuid, type, kind: "quantity", start: at, end: at, value, unit, sourceName: "Pretend iPhone" });
      }
    }
    return lines;
  }

  /**
   * Sends to the business's server, then tells PulsHealth how much, and nothing else.
   * @param {{ days?: number, silent?: string[], now?: number, finished?: boolean, readableSince?: number }} [options]
   */
  async sync({ days = 1, silent = [], now = Date.now(), finished = false, ...facts } = {}) {
    const { server, selection, sending } = this.connection;
    const report = [];
    let serverError = null;
    for (const key of sending ? selection : []) {
      const type = key.split(":").find((part) => part.startsWith("HK")) ?? key;
      if (key === "routes") continue; // a route travels with its workout, below
      if (silent.includes(key) || silent.includes(type)) {
        report.push({ type: key, empty: true });
        continue;
      }
      const lines = this.readings(key, days, now);
      if (lines.length === 0) continue;
      const aggregates = lines.filter((l) => l.aggregate).length;
      const routes = type === WORKOUT && selection.includes("routes") ? lines.filter((l) => l.workout.activityType === "running").map(route) : [];
      const header = {
        schemaVersion: 1, clientVersion: "pretend-iphone/1", batchID: randomUUID(), deviceID: this.installId, type, reason: days > 1 ? "backfill" : "incremental", exportedAt: now,
        sampleCount: lines.length - aggregates, deletionCount: 0, routeCount: routes.length, seriesCount: 0, aggregateCount: aggregates, activitySummaryCount: 0, profileCount: 0,
      };
      const body = [header, ...lines, ...routes].map((l) => JSON.stringify(l)).join("\n") + "\n";
      try {
        const response = await this.send(`${server.url}/v1/batches`, {
          method: "POST",
          headers: { "Content-Type": "application/x-ndjson", Authorization: `Bearer ${server.token}`, "X-User-ID": server.user, "X-Puls-Protocol": "1" },
          body,
        });
        await response.arrayBuffer();
        if (!response.ok) serverError = response.status === 401 || response.status === 403 ? "unauthorized" : "error";
      } catch {
        serverError = "unreachable";
      }
      if (serverError) break;
      report.push({ type: key, records: lines.length, bytes: Buffer.byteLength(body), lastSent: now });
      if (routes.length > 0) report.push({ type: "routes", records: routes.length, bytes: Buffer.byteLength(JSON.stringify(routes)), lastSent: now });
    }
    this.connection = await this.call("POST", "/connection", { id: randomUUID(), types: report, appVersion: "2.8", iosVersion: "27.0", backgroundRefresh: true, serverError, finished, ...facts });
    return { report, serverError, connection: this.connection };
  }
}

if (import.meta.main) {
  const { values: o, positionals } = parseArgs({
    allowPositionals: true,
    allowNegative: true,
    options: { name: { type: "string", default: "Pretend Person" }, email: { type: "string", default: "pretend@example.com" }, code: { type: "string" }, days: { type: "string", default: "14" }, routes: { type: "boolean", default: true }, id: { type: "string" }, silent: { type: "string", multiple: true }, then: { type: "string" }, answer: { type: "boolean", default: false } },
  });
  if (positionals.length !== 1) {
    console.error('usage: node scripts/pretend-iphone.mjs <invitation link> [--name "Rosa Klein"] [--email rosa@example.com] [--days 14] [--silent <type>] [--then pause|resume|leave] [--answer] [--id <uuid>]');
    process.exit(2);
  }
  try {
    const phone = new PretendIphone({ link: positionals[0], installId: o.id });
    const { business, collection } = await phone.join({ name: o.name, email: o.email, code: o.code, routes: o.routes });
    console.log(`Joined “${collection.title}” from ${business.name}. This iPhone is --id ${phone.installId}`);
    if (phone.connection.waiting) {
      console.log("Waiting for the business to approve it. Run this again with the same --id after that.");
      process.exit(0);
    }
    const { report, serverError, connection } = await phone.sync({ days: Number(o.days), silent: o.silent });
    for (const r of report) console.log(`  ${r.type}: ${r.empty ? "nothing (silent)" : `${r.records} records`}`);
    if (serverError) console.log(`  ${connection.server.url} did not take the readings: ${serverError}`);
    const inbox = await phone.inbox();
    for (const m of inbox.messages) console.log(`  Message: ${m.text}`);
    if (inbox.request) console.log(`  Asked for more: ${inbox.request.items.map((i) => i.name).join(", ")}`);
    if (inbox.request && o.answer) await phone.answerRequest(inbox.request);
    const today = new Date().toISOString().slice(0, 16);
    for (const s of inbox.surveys) {
      const open = s.rounds.filter((r) => r.answeredAt === null && r.opens <= today).pop();
      console.log(`  Survey: ${s.title}, ${s.when ? s.repeats.toLowerCase() : open ? "open" : "nothing to answer now"}`);
      if ((open || s.when) && o.answer) await phone.answerSurvey(s, open, { person: o.name });
    }
    if (o.then) await phone.change(o.then);
    console.log(`Status: ${phone.connection.status}`);
  } catch (e) {
    console.error(e.message);
    process.exit(1);
  }
}
