// PulsHealth for businesses against a real, migrated database
// (036_business.sql), through its own route handlers, connected as web_app
// and business_app: the waitlist creates nothing until an administrator
// approves; a phone joins, checks in, pauses and leaves; person 51 on Team is
// not covered and takes the next free place; one business sees nothing of
// another's; a webhook is retried; a reading is refused; a plan's end closes
// the pages and hands each person back to their own limits. Skipped without
// the connection strings. scripts/pretend-iphone.mjs is the phone.

import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import { randomUUID } from "node:crypto";
import { NextRequest } from "next/server";
import { Client } from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

import { requireIntegrationDatabases } from "./integrationEnv";

const { webUrl: WEB_URL, adminUrl: ADMIN_URL, required } = requireIntegrationDatabases();
const BUSINESS_URL = process.env.BUSINESS_APP_DATABASE_URL;
if (required && !BUSINESS_URL) throw new Error("BUSINESS_APP_DATABASE_URL is missing");

const BASE = "https://enterprise.example";
const WEIGHT = "HKQuantityTypeIdentifierBodyMass";
const STEPS = "HKQuantityTypeIdentifierStepCount";
const tag = randomUUID().slice(0, 8);
const definition = { types: ["HKWorkoutTypeIdentifier", WEIGHT], daily: [STEPS], workouts: ["enhanced"], routes: "optional", cadence: "ongoing", history: "30d", known: "name" };

describe.skipIf(!WEB_URL || !ADMIN_URL || !BUSINESS_URL)("PulsHealth for businesses (integration)", () => {
  let sql: Client;
  let adminSession: Buffer;
  let adminAccount: string;
  let receiver: Server;
  let receiverUrl: string;
  const hooks: { signature: string; body: string }[] = [];
  const surveyed: { user: string; body: Record<string, unknown> }[] = [];
  let hookStatus = 200;
  let collections: typeof import("./business/collections");
  let admin: typeof import("./business/admin");
  let members: typeof import("./business/members");
  let worker: typeof import("./business/worker");
  let db: typeof import("./business/db");
  let tokens: typeof import("./business/tokens");
  let PretendIphone: typeof import("../scripts/pretend-iphone.mjs").PretendIphone;
  type Org = import("./business/collections").Org;
  type Collection = import("./business/collections").Collection;
  type Handler = (request: NextRequest, context: { params: Promise<Record<string, string>> }) => Promise<Response>;
  let route: (method: string, path: string) => Promise<[Handler, Record<string, string>]>;

  /** The viewer's /v1/ routes for calls to BASE, and the network for the rest. */
  const net = (async (url: string, init: RequestInit = {}) => {
    if (!String(url).startsWith(BASE)) return fetch(url, init);
    const { pathname } = new URL(url);
    const [handler, params] = await route(init.method ?? "GET", pathname);
    const headers = new Headers(init.headers);
    headers.set("x-forwarded-for", "198.51.100.9");
    return handler(new NextRequest(url, { method: init.method, headers, body: init.body as string }), { params: Promise.resolve(params) });
  }) as typeof fetch;
  const phone = (link: string) => new PretendIphone({ link, fetch: net });
  const refusal = async (p: Promise<unknown>) => p.then(() => "none", (e: { status?: number; code?: string }) => `${e.status} ${e.code}`);

  beforeAll(async () => {
    Object.assign(process.env, {
      WEB_ACCOUNTS: "true", TRUST_PROXY_HEADERS: "true", DATABASE_URL: WEB_URL, WEB_PUBLIC_URL: BASE,
      WEB_BUSINESS: "true", WEB_BUSINESS_DATABASE_URL: BUSINESS_URL, WEB_BUSINESS_SECRET: "integration-secret-integration-secret", WEB_BUSINESS_ALLOW_PRIVATE: "true",
    });
    sql = new Client({ connectionString: ADMIN_URL });
    await sql.connect();
    const user = randomUUID();
    await sql.query("INSERT INTO users (id) VALUES ($1)", [user]);
    adminAccount = (await sql.query("INSERT INTO auth.accounts (user_id, email, password_hash, is_admin) VALUES ($1, $2, 'unused', true) RETURNING id::text", [user, `admin-${tag}@example.com`])).rows[0].id;
    [collections, admin, members, worker, db, tokens, { PretendIphone }] = await Promise.all([
      import("./business/collections"), import("./business/admin"), import("./business/members"), import("./business/worker"), import("./business/db"), import("./business/tokens"), import("../scripts/pretend-iphone.mjs"),
    ]);
    const { createSession } = await import("./accounts/session");
    const session = await createSession(adminAccount, { ip: null, userAgent: null } as never);
    adminSession = (await import("./accounts/session")).tokenHash(typeof session === "string" ? session : (session as { token: string }).token)!;

    receiver = createServer((request, response) => {
      let body = "";
      request.on("data", (d) => (body += d)).on("end", () => {
        if (request.url === "/v1/surveys") surveyed.push({ user: String(request.headers["x-user-id"]), body: JSON.parse(body) });
        if (request.url === "/hook") hooks.push({ signature: String(request.headers["puls-signature"]), body });
        response.writeHead(request.url === "/hook" ? hookStatus : 200).end("{}");
      });
    });
    await new Promise<void>((done) => receiver.listen(0, "127.0.0.1", done));
    receiverUrl = `http://127.0.0.1:${(receiver.address() as AddressInfo).port}`;

    const at = { join: await import("@/app/v1/join/[code]/route"), connection: await import("@/app/v1/connection/route"), own: await import("@/app/v1/connection/[action]/route"), done: await import("@/app/v1/connection/surveys/[survey]/done/route"), people: await import("@/app/v1/collections/[id]/members/route"), person: await import("@/app/v1/collections/[id]/members/[ref]/route"), act: await import("@/app/v1/collections/[id]/members/[ref]/[action]/route"), invites: await import("@/app/v1/collections/[id]/invites/route"), list: await import("@/app/v1/collections/route"), open: await import("@/app/v1/open/route") };
    route = async (method, path) => {
      const p = path.split("/").slice(2);
      const [module, params] =
        p[0] === "join" ? [at.join, { code: p[1] }]
        : p[0] === "open" ? [at.open, {}]
        : p[0] === "connection" && p[1] === "surveys" ? [at.done, { survey: p[2] }]
        : p[0] === "connection" ? (p[1] ? [at.own, { action: p[1] }] : [at.connection, {}])
        : p.length === 1 ? [at.list, {}]
        : p[2] === "invites" ? [at.invites, { id: p[1] }]
        : p.length === 3 ? [at.people, { id: p[1] }]
        : p.length === 4 ? [at.person, { id: p[1], ref: p[3] }]
        : [at.act, { id: p[1], ref: p[3], action: p[4] }];
      return [(module as unknown as Record<string, Handler>)[method], params as Record<string, string>];
    };
  }, 60_000);

  afterAll(async () => {
    receiver?.close();
    await (await import("./db")).getPool()?.end();
    await sql?.query("DELETE FROM business.organizations WHERE contact_email LIKE $1", [`%-${tag}@example.com`]);
    await sql?.end();
  });

  /** An approved business that signed, with one collection. */
  async function business(name: string, plan: "solo" | "team" | "organization", part: Record<string, unknown> = {}): Promise<{ org: Org; c: Collection; key: string; userId: string }> {
    const email = `${name.toLowerCase()}-${tag}@example.com`;
    await admin.joinWaitlist({ email, name, people: "up_to_50", note: "" });
    const entry = (await admin.waitlist(adminSession)).find((w) => w.email === email)!;
    expect((await admin.approve(adminSession, adminAccount, entry.id, name, plan)).inviteToken).toBeTruthy();
    const { id, user_id: userId } = (await sql.query("SELECT o.id::text, i.user_id::text FROM business.organizations o JOIN auth.invites i ON lower(i.email) = lower(o.contact_email) WHERE o.contact_email = $1", [email])).rows[0];
    const key = tokens.newApiKey();
    return db.inOrg(id, async (q) => {
      await q("UPDATE organizations SET privacy_url = 'https://example.com/privacy'");
      await q("INSERT INTO agreements (org_id, name, email, version) VALUES ($1, 'Jonas Weber', $2, $3)", [id, email, (await import("./business/terms")).TERMS_VERSION]);
      await q("INSERT INTO api_keys (org_id, key_hash, last4) VALUES ($1, $2, $3)", [id, tokens.sha256(key), key.slice(-4)]);
      const org = (await collections.readOrg(q))!;
      const c = await collections.createCollection(q, org, { title: "Share your training", serverUrl: receiverUrl, definition: { ...definition, ...part }, ethicsRef: "", endsAt: null } as never);
      return { org, c, key, userId };
    });
  }
  it("lists a collection for everyone only as its business chose", async () => {
    const open = await import("./business/open");
    const b = await business("Listed", "team", { known: "name_email" });
    const mine = async () => (await open.readOpen()).filter((p) => p.business.name === "Listed");
    const set = (listed: "anyone" | "code" | null) => db.inOrg(b.org.id, async (q) => collections.setListed(q, b.org, (await collections.collectionById(q, b.c.id))!, listed));
    expect(await mine()).toEqual([]);

    // Choosing it makes the link the app opens; the code works as if typed.
    await set("anyone");
    const [place] = await mine();
    expect(place).toEqual({ code: expect.stringMatching(/^[0-9A-Z]{8}$/), business: { name: "Listed", verified: true, logoUrl: null, privacyUrl: "https://example.com/privacy" }, title: "Share your training", detail: "Workouts, workout routes, body weight and steps" });
    expect((await phone(`${BASE}/join/${place.code}`).invitation()).collection.title).toBe(place.title);
    const response = await net(`${BASE}/v1/open`);
    expect([response.status, response.headers.get("cache-control")]).toEqual([200, "public, max-age=60"]);
    expect((await response.json()).open).toContainEqual(place);

    // Never the code when people need one, whatever links exist.
    await set("code");
    expect(await mine()).toEqual([{ business: place.business, title: place.title, detail: place.detail }]);

    // Off with the link for everyone, when the plan is full or over, and before new terms are signed.
    await set("anyone");
    const change = async (statement: string, back: string) => {
      await sql.query(statement, [b.org.id]);
      expect(await mine()).toEqual([]);
      await sql.query(back, [b.org.id]);
      expect(await mine()).toHaveLength(1);
    };
    await change("UPDATE business.organizations SET ends_at = now() WHERE id = $1", "UPDATE business.organizations SET ends_at = NULL WHERE id = $1");
    await change("UPDATE business.agreements SET version = 'old-' || version WHERE org_id = $1", "UPDATE business.agreements SET version = substr(version, 5) WHERE org_id = $1");
    await change("UPDATE business.collections SET status = 'closed' WHERE org_id = $1", "UPDATE business.collections SET status = 'open' WHERE org_id = $1");
    await db.inOrg(b.org.id, async (q) => collections.revokeInvite(q, b.c.id, (await collections.listInvites(q, b.c.id, "group", 1)).invites[0].id));
    expect(await mine()).toEqual([]);

    // One with participant codes is never open to anyone, and one delivery neither.
    const study = await business("Codes", "organization", { known: "code" });
    const listStudy = (listed: "anyone" | "code") => db.inOrg(study.org.id, (q) => collections.setListed(q, study.org, study.c, listed));
    await expect(listStudy("anyone")).rejects.toThrow("need a code");
    await listStudy("code");
    expect((await open.readOpen()).find((p) => p.business.name === "Codes")).not.toHaveProperty("code");
  });

  it("asks people who they are as the business chose", async () => {
    const b = await business("Known", "team", { known: "name_email" });
    const link = (await db.inOrg(b.org.id, async (q) => {
      await collections.createGroupLink(q, b.org, b.c);
      return (await collections.listInvites(q, b.c.id, "group", 1)).invites[0];
    })).url;
    const known = (k: string) => sql.query("UPDATE business.collections SET definition = jsonb_set(definition, '{known}', to_jsonb($2::text)) WHERE id = $1", [b.c.id, k]);
    const person = async (p: { installId: string }) => (await sql.query("SELECT name, email FROM business.members WHERE install_id = $1", [p.installId])).rows[0];
    const [both, old, bare] = [phone(link), phone(link), phone(link)];
    expect(await both.invitation()).toMatchObject({ known: "name", asksName: true, asksEmail: true });
    expect(await refusal(both.join({ name: "Rosa", email: "rosa@" }))).toBe("400 invalid");
    expect(await refusal(both.join({ name: "", email: "rosa@example.com" }))).toBe("400 invalid");
    const joined = await both.join({ name: "Rosa", email: " Rosa@Example.com " });
    expect(joined).toMatchObject({ waiting: false, sending: true });
    expect(JSON.stringify(joined)).not.toContain("example.com\",");
    expect(await person(both)).toEqual({ name: "Rosa", email: "rosa@example.com" });
    // An app from before the email field sends one line, with either in it.
    await old.join({ name: "Theo" });
    await bare.join({ name: "ida@example.com" });
    expect([await person(old), await person(bare)]).toEqual([{ name: "Theo", email: "" }, { name: "", email: "ida@example.com" }]);
    const list = (await api(b.key, `/collections/${b.c.publicId}/members`)).body.members;
    expect(list.map((m: { email: string | null }) => m.email).sort()).toEqual(["ida@example.com", "rosa@example.com", null].sort());
    expect((await db.inOrg(b.org.id, (q) => members.listMembers(q, b.c.id, { search: "IDA@", limit: 5, offset: 0 }))).members.map((m) => m.label)).toEqual(["ida@example.com"]);

    await known("email");
    const only = phone(link);
    expect(await only.invitation()).toMatchObject({ known: "name", asksName: false, asksEmail: true });
    expect(await refusal(only.join({}))).toBe("400 invalid");
    await only.join({ name: "not asked for", email: "sam@example.com" });
    expect(await person(only)).toEqual({ name: "", email: "sam@example.com" });
    await known("name");
    const named = phone(link);
    expect(await named.invitation()).toMatchObject({ asksName: true, asksEmail: false });
    await named.join({ name: "Lena" });
    expect(await person(named)).toEqual({ name: "Lena", email: "" });

    // The question may change for whoever comes next; to or from a code it may not.
    const edit = (k: string) => db.inOrg(b.org.id, async (q) => collections.updateCollection(q, b.org, b.c.publicId, { title: b.c.title, serverUrl: receiverUrl, definition: { ...definition, known: k } }));
    await edit("name_email");
    await sql.query("UPDATE business.organizations SET plan = 'organization' WHERE id = $1", [b.org.id]);
    b.org.plan = "organization";
    await expect(edit("code")).rejects.toThrow("People have joined");
  }, 30_000);

  it("holds back whoever waits for approval, and lets them in or turns them down", async () => {
    const inbox = await import("./business/inbox");
    const b = await business("Approve", "team");
    const links = await db.inOrg(b.org.id, async (q) => {
      await collections.createGroupLink(q, b.org, b.c);
      await collections.setApprove(q, b.c, true);
      return { group: (await collections.listInvites(q, b.c.id, "group", 1)).invites[0].url };
    });
    const [rosa, theo, ida] = [phone(links.group), phone(links.group), phone(links.group)];
    const act = (who: { installId: string }, action: string) => sql.query("SELECT public_id FROM business.members WHERE install_id = $1", [who.installId]).then(({ rows }) => api(b.key, `/collections/${b.c.publicId}/members/${rows[0].public_id}/${action}`, "POST"));
    const waits = { status: "asked", waiting: true, sending: false, pausedBy: null, covered: false, server: { token: "" } };
    const first = await rosa.join({ name: "Rosa" });
    expect(first).toMatchObject(waits);
    // Asking again, checking in and pausing change nothing; switching the setting off lets nobody in.
    expect(await rosa.join({ name: "Rosa" })).toMatchObject(waits);
    expect((await rosa.sync()).connection).toMatchObject(waits);
    expect(await rosa.change("pause")).toMatchObject(waits);
    await db.inOrg(b.org.id, (q) => collections.setApprove(q, b.c, false));
    expect(await rosa.call("GET", "/connection")).toMatchObject(waits);
    await db.inOrg(b.org.id, (q) => collections.setApprove(q, b.c, true));
    // They are not there yet for a message, nor in any count of people.
    await expect(db.inOrg(b.org.id, (q) => inbox.sendMessage(q, b.org, b.c, "Hello", null))).rejects.toThrow("Nobody has joined yet");
    const view = await db.inOrg(b.org.id, async (q) => ({ o: await members.overview(q, b.c.id), by: await members.countByCollection(q), cover: await collections.coverage(q, "team") }));
    expect(view.o.counts).toMatchObject({ all: 0, help: 0, waiting: 0, asked: 1 });
    expect([view.by.get(b.c.id)?.people, view.cover.people, view.o.joined.at(-1)?.total]).toEqual([0, 0, 0]);

    expect((await act(rosa, "approve")).body).toMatchObject({ status: "waiting", covered: true });
    const after = await rosa.call("GET", "/connection");
    expect(after).toMatchObject({ waiting: false, sending: true, covered: true, historyStart: first.historyStart });
    expect(after.server.token).toMatch(/^pcm_/);
    rosa.connection = after;
    await rosa.sync();
    expect((await act(rosa, "approve")).body.status).toBe("active");

    await theo.join({ name: "Theo" });
    await db.inOrg(b.org.id, (q) => inbox.sendMessage(q, b.org, b.c, "For whoever is here", null));
    expect((await theo.inbox()).messages).toEqual([]);
    await act(theo, "remove");
    expect(await refusal(theo.call("GET", "/connection"))).toBe("410 closed");
    expect(await refusal(theo.join({ name: "Theo" }))).toBe("410 closed");
    expect((await db.inOrg(b.org.id, (q) => inbox.listMessages(q, 5, 0))).messages[0].to).toBe(1);

    // A personal link is a yes of its own, also for someone who was waiting.
    await ida.join({ name: "Ida" });
    const own = phone((await invite(b, "Ida")).url);
    own.installId = ida.installId;
    expect(await own.join({ name: "Ida" })).toMatchObject({ waiting: false, sending: true });
    const events = (await sql.query("SELECT type FROM business.events WHERE org_id = $1 ORDER BY created_at, id", [b.org.id])).rows.map((r) => r.type);
    expect(events.slice(0, 3)).toEqual(["member.asked", "member.joined", "member.first_data"]);
  }, 30_000);

  it("sends messages to those who had joined, and to one person", async () => {
    const inbox = await import("./business/inbox");
    const b = await business("Messages", "solo");
    const [rosa, theo] = [phone((await invite(b, "Rosa")).url), phone((await invite(b, "Theo")).url)];
    // A code short enough to type.
    expect(rosa.code).toMatch(/^[0-9A-Z]{12}$/);
    expect((await rosa.join({ name: "Rosa" })).inboxAt).toBeNull();
    const send = (text: string, people: string[] | null) => db.inOrg(b.org.id, (q) => inbox.sendMessage(q, b.org, b.c, text, people));
    await send("Closed on January 1.\nSee you on the 2nd.", null);
    await theo.join({ name: "Theo" });
    const [{ public_id: theoId }] = (await sql.query("SELECT public_id FROM business.members WHERE install_id = $1", [theo.installId])).rows;
    await send("Only for you", [theoId]);
    const [forRosa, forTheo] = [await rosa.inbox(), await theo.inbox()];
    expect(forRosa.messages.map((m: { text: string }) => m.text)).toEqual(["Closed on January 1.\nSee you on the 2nd."]);
    expect(forTheo.messages.map((m: { text: string }) => m.text)).toEqual(["Only for you"]);
    expect(forRosa.inboxAt).toBeGreaterThan(0);
    await expect(send("  ", null)).rejects.toThrow("Write a message");
    await expect(send("x", ["mem_AAAAAAAAAAAA"])).rejects.toThrow("has left");
    // Deleted here, gone from the phone.
    const { messages } = await db.inOrg(b.org.id, (q) => inbox.listMessages(q, 10, 0));
    expect(messages.map((m) => m.to)).toEqual(["Theo", 1]);
    await db.inOrg(b.org.id, (q) => inbox.deleteMessage(q, messages[1].id));
    const after = await rosa.inbox();
    expect(after.messages).toEqual([]);
    expect(after.inboxAt).toBeGreaterThan(forRosa.inboxAt);
    // Solo has no surveys.
    await expect(db.inOrg(b.org.id, (q) => inbox.startSurvey(q, b.org, b.c, { title: "x", questions: [], schedule: {}, people: null }))).rejects.toThrow("Team and Organization");
  });

  it("knows who answered a survey, and never what", async () => {
    const inbox = await import("./business/inbox");
    const b = await business("Surveys", "team");
    const other = await business("Nosy", "team");
    const [rosa, theo, stranger] = [phone((await invite(b, "Rosa")).url), phone((await invite(b, "Theo")).url), phone((await invite(other, "Eve")).url)];
    await rosa.join({ name: "Rosa" });
    await theo.join({ name: "Theo" });
    await stranger.join({ name: "Eve" });
    const start = new Date().toISOString().slice(0, 10);
    const questions = [{ id: "q1", kind: "scale", text: "How hard?", min: 1, max: 10, required: true }];
    const id = await db.inOrg(b.org.id, (q) => inbox.startSurvey(q, b.org, b.c, { title: "Weekly", questions, schedule: { repeat: "weekly", start, time: "00:00", dueDays: 2 }, people: null }));
    const { surveys: [survey] } = await rosa.inbox();
    expect(survey).toMatchObject({ id, title: "Weekly", questions, remindedAt: null });
    expect(survey.rounds[0]).toMatchObject({ round: start, answeredAt: null });

    await rosa.answerSurvey(survey, survey.rounds[0], { person: "Rosa" });
    await rosa.answerSurvey(survey, survey.rounds[0], { person: "Rosa" });
    expect(surveyed.at(-1)).toMatchObject({ user: rosa.connection.server.user, body: { survey: id, round: start, answers: [{ id: "q1", value: 8 }] } });
    expect((await rosa.inbox()).surveys[0].rounds[0].answeredAt).toBeGreaterThan(0);
    expect(await refusal(rosa.call("POST", `/connection/surveys/${id}/done`, { round: start, answers: [8] }))).toBe("400 invalid");
    expect(await refusal(rosa.call("POST", `/connection/surveys/${id}/done`, { round: "2020-01-01" }))).toBe("400 invalid");
    expect(await refusal(stranger.call("POST", `/connection/surveys/${id}/done`, { round: start }))).toBe("404 no_survey");
    expect((await sql.query("SELECT count(*)::int AS n FROM business.events WHERE type = 'member.survey_answered' AND org_id = $1", [b.org.id])).rows[0].n).toBe(1);

    const [row] = await db.inOrg(b.org.id, (q) => inbox.listSurveys(q));
    expect(row).toMatchObject({ asked: 2, answered: 1, round: { round: start } });
    expect((await db.inOrg(b.org.id, (q) => inbox.askedPeople(q, row, row.round))).map((p) => [p.label, p.answeredAt !== null])).toEqual([["Theo", false], ["Rosa", true]]);
    await db.inOrg(b.org.id, (q) => inbox.remindSurvey(q, id));
    await expect(db.inOrg(b.org.id, (q) => inbox.remindSurvey(q, id))).rejects.toThrow("tomorrow");
    expect((await theo.inbox()).surveys[0].remindedAt).toBeGreaterThan(0);
    // Another business cannot see or stop it.
    await db.inOrg(other.org.id, (q) => inbox.stopSurvey(q, id));
    expect(await db.inOrg(other.org.id, (q) => inbox.listSurveys(q))).toEqual([]);
    await theo.change("pause");
    expect((await theo.inbox()).surveys).toEqual([]);
    await db.inOrg(b.org.id, (q) => inbox.stopSurvey(q, id));
    expect((await rosa.inbox()).surveys).toEqual([]);
  });

  it("lets the phone ask after a workout, and never hears that it did", async () => {
    const inbox = await import("./business/inbox");
    const b = await business("Events", "team");
    const rosa = phone((await invite(b, "Rosa")).url);
    await rosa.join({ name: "Rosa" });
    const one = { id: "q1", kind: "yesno", text: "Did it go well?", required: true };
    const start = (title: string, when: object, questions: object[] = [one]) => db.inOrg(b.org.id, (q) => inbox.startSurvey(q, b.org, b.c, { title, questions, schedule: { repeat: "event", when, lockScreen: true }, people: null }));
    const id = await start("Felt", { kind: "workout" });
    await start("Two taps", { kind: "noWorkout", days: 5 }, [one, { ...one, id: "q2" }]);
    await start("Log", { kind: "anytime" });
    // Nobody here shares sleep, and steps go as a total a day.
    for (const when of [{ kind: "shortSleep", hours: 6 }, { kind: "reading", type: STEPS }]) await expect(start("No", when)).rejects.toThrow("do not share");

    const { surveys } = await rosa.inbox();
    expect(surveys.map((s: Record<string, unknown>) => [s.title, s.when, s.lockScreen, s.rounds])).toEqual([["Felt", { kind: "workout" }, true, []], ["Two taps", { kind: "noWorkout", days: 5 }, false, []], ["Log", { kind: "anytime" }, false, []]]);
    await rosa.answerSurvey(surveys[0]);
    const { body } = surveyed.at(-1)! as unknown as { body: { survey: string; round: string; about: object } };
    expect(body).toMatchObject({ survey: id, about: { kind: "workout", name: "running" } });
    expect(body.round).toMatch(/^event-/);

    expect(await refusal(rosa.call("POST", `/connection/surveys/${id}/done`, { round: body.round }))).toBe("400 invalid");
    expect((await sql.query("SELECT count(*)::int AS n FROM business.survey_done WHERE survey_id = $1", [id])).rows[0].n).toBe(0);
    await expect(db.inOrg(b.org.id, (q) => inbox.remindSurvey(q, id))).rejects.toThrow("Nobody here knows");
  });

  it("asks people who joined for more, and only those who say yes share it", async () => {
    const inbox = await import("./business/inbox");
    const b = await business("More", "team");
    const HEART = "HKQuantityTypeIdentifierRestingHeartRate";
    const SLEEP = "HKCategoryTypeIdentifierSleepAnalysis";
    const [rosa, theo, late] = [phone((await invite(b, "Rosa")).url), phone((await invite(b, "Theo")).url), phone((await invite(b, "Late")).url)];
    await rosa.join({ name: "Rosa" });
    await theo.join({ name: "Theo" });
    const c = async () => (await db.inOrg(b.org.id, (q) => collections.collectionById(q, b.c.id)))!;
    const ask = async (types: string[]) => db.inOrg(b.org.id, async (q) => inbox.askForMore(q, b.org, await c(), { types, daily: [], workouts: [], routes: "off" }, "For your rest days."));
    await ask([HEART, SLEEP]);
    await expect(ask([SLEEP])).rejects.toThrow("already");

    const { request } = await rosa.inbox();
    expect(request).toMatchObject({ note: "For your rest days.", types: [HEART, SLEEP], daily: [], items: [{ key: HEART, optional: true }, { key: SLEEP, optional: true }] });
    expect(await refusal(rosa.call("POST", "/connection/request", { id: request.id, accept: true, selection: [WEIGHT] }))).toBe("400 invalid");
    const grown = await rosa.call("POST", "/connection/request", { id: request.id, accept: true, selection: [SLEEP] });
    expect(grown.selection).toContain(SLEEP);
    expect(grown.agreed).not.toContain(HEART);
    expect((await rosa.inbox()).request).toBeNull();
    // It can be turned off again, and what they never agreed to cannot be turned on.
    await rosa.select(grown.selection.filter((k: string) => k !== SLEEP));
    expect(await refusal(rosa.select([...grown.selection, HEART]))).toBe("409 not_agreed");
    await rosa.select(grown.selection);

    const before = theo.connection.selection;
    expect((await theo.answerRequest(request, false)).selection).toEqual(before);
    // Someone new is asked when they join, and may leave it out.
    const invitation = await late.invitation();
    expect(invitation.collection.items.filter((i: { optional: boolean }) => i.optional).map((i: { key: string }) => i.key)).toEqual(["routes", HEART, SLEEP]);
    await late.join({ name: "Late", unavailable: [] });
    expect((await late.inbox()).request).toBeNull();
    await late.change("leave");
    await sql.query("DELETE FROM business.members WHERE install_id = $1", [late.installId]);

    const [r] = await db.inOrg(b.org.id, (q) => inbox.listRequests(q, b.c.id));
    expect(r).toMatchObject({ yes: 1, no: 1, waiting: 0 });
    await db.inOrg(b.org.id, (q) => inbox.withdrawRequest(q, r.id));
    // What nobody shares leaves the collection; what Rosa shares stays.
    expect((await c()).definition).toMatchObject({ types: expect.arrayContaining([SLEEP]), optional: [SLEEP] });
    expect((await c()).definition.types).not.toContain(HEART);
    expect((await rosa.call("GET", "/connection")).selection).toContain(SLEEP);
    expect(await refusal(theo.call("POST", "/connection/request", { id: randomUUID(), accept: false }))).toBe("410 closed");

    // Another value than one a day is an item of its own, reported under its own key.
    const weekly = `${HEART}:min:week`;
    const key = `aggregate:${weekly}`;
    await db.inOrg(b.org.id, async (q) => inbox.askForMore(q, b.org, await c(), { types: [], daily: [], aggregates: [weekly], workouts: [], routes: "off" }, ""));
    const second = (await rosa.inbox()).request;
    expect(second).toMatchObject({ types: [], daily: [], aggregates: [weekly], items: [{ key, detail: "The lowest of each week", optional: true }] });
    expect((await rosa.call("POST", "/connection/request", { id: second.id, accept: true, selection: [key] })).agreed).toContain(key);
    const report = { id: randomUUID(), types: [{ type: key, records: 3, bytes: 90, lastSent: Date.now() }] };
    expect((await rosa.call("POST", "/connection", report)).selection).toContain(key);
    expect(await refusal(theo.call("POST", "/connection", { ...report, id: randomUUID() }))).toBe("400 invalid");
  });

  it("shows a privacy notice given as text, and asks people to read a changed one", async () => {
    const b = await business("Textual", "team");
    const before = collections.consentVersion(b.org, b.c);
    await db.inOrg(b.org.id, (q) => q("UPDATE organizations SET privacy_url = NULL, privacy_text = 'We keep it a year.'"));
    const org = (await db.inOrg(b.org.id, collections.readOrg))!;
    expect(collections.isReady(org)).toBe(true);
    expect(collections.consentVersion(org, b.c)).not.toBe(before);
    expect(await db.lookup("SELECT * FROM find_notice($1)", [org.id])).toEqual([{ name: "Textual", privacy_text: "We keep it a year." }]);
    const invitation = await phone(await groupLink(b)).invitation();
    expect(invitation.business.privacyUrl).toMatch(new RegExp(`/business/notice/${org.id}$`));
    await db.inOrg(org.id, (q) => q("UPDATE organizations SET privacy_text = NULL"));
    expect(await db.lookup("SELECT * FROM find_notice($1)", [org.id])).toEqual([]);
  });

  const groupLink = ({ org, c }: { org: Org; c: Collection }) =>
    db.inOrg(org.id, async (q) => {
      await collections.createGroupLink(q, org, c);
      return (await collections.listInvites(q, c.id, "group", 1)).invites[0].url;
    });
  const invite = ({ org, c }: { org: Org; c: Collection }, label: string, ref: string | null = null) =>
    db.inOrg(org.id, async (q) => (await collections.createInvites(q, org, c, [{ label, ref }]))[0]);
  const api = async (key: string, path: string, method = "GET") => {
    const r = await net(`${BASE}/v1${path}`, { method, headers: { Authorization: `Bearer ${key}` } });
    return { status: r.status, body: await r.json() };
  };

  it("creates nothing for a business until an administrator approves", async () => {
    const email = `early-${tag}@example.com`;
    await admin.joinWaitlist({ email, name: "Early", people: "more", note: "" });
    expect((await sql.query("SELECT 1 FROM business.organizations WHERE contact_email = $1", [email])).rowCount).toBe(0);
    expect((await sql.query("SELECT 1 FROM auth.invites WHERE email = $1", [email])).rowCount).toBe(0);
    const { id } = (await admin.waitlist(adminSession)).find((w) => w.email === email)!;
    await expect(admin.approve(Buffer.alloc(32), adminAccount, id, "Early", "team")).rejects.toMatchObject({ code: "42501" });
    await admin.decline(adminSession, id);
    expect((await admin.waitlist(adminSession)).some((w) => w.email === email)).toBe(false);
  });

  it("follows one person from invitation to leaving", async () => {
    const b = await business("Northside", "team");
    const link = await invite(b, "Marco Vidal", "c-1042");
    const marco = phone(link.url);
    const joined = await marco.join({ name: "Marco Vidal", routes: false });
    expect(joined).toMatchObject({ status: "waiting", covered: true, sending: true, server: { url: receiverUrl, user: link.personId } });
    expect(joined.selection).not.toContain("routes");
    expect(joined.server.token).toBe(tokens.personToken(collections.serverKey({ secret: process.env.WEB_BUSINESS_SECRET! } as never, b.c), link.personId!));
    expect(await refusal(phone(link.url).join({ name: "Someone else" }))).toBe("410 used");
    // The same phone asking again gets the same answer, not a refusal.
    expect((await marco.join({ name: "Marco Vidal" })).memberToken).toBe(joined.memberToken);

    await marco.sync({ days: 3 });
    const path = `/collections/${b.c.publicId}/members/c-1042`;
    expect((await api(b.key, path)).body).toMatchObject({ status: "active", name: "Marco Vidal", userId: link.personId });
    await marco.sync({ silent: [WEIGHT] });
    const silent = (await api(b.key, path)).body;
    expect(silent.status).toBe("check_access");
    expect(silent.types.find((t: { type: string }) => t.type === WEIGHT).access).toBe("probably_off");
    const { readFix } = await import("./business/phone");
    expect(await readFix(silent.fixUrl.split("/").pop())).toEqual({ business: "Northside", types: [WEIGHT], status: "check_access" });
    await marco.sync();
    expect((await api(b.key, path)).body.status).toBe("active");

    // Whoever paused resumes.
    await marco.change("pause");
    expect((await api(b.key, `${path}/resume`, "POST")).body.status).toBe("paused");
    await marco.change("resume");
    await api(b.key, `${path}/pause`, "POST");
    expect((await marco.sync()).connection).toMatchObject({ sending: false, pausedBy: "business" });
    expect((await marco.change("resume")).status).toBe("paused");
    await api(b.key, `${path}/resume`, "POST");

    // Three days without a word.
    await sql.query("UPDATE business.members SET last_checkin_at = now() - interval '73 hours' WHERE org_id = $1", [b.org.id]);
    await worker.runOnce();
    expect((await api(b.key, path)).body.status).toBe("quiet");

    await marco.change("leave").catch(() => {});
    expect(await refusal(marco.sync())).toBe("410 closed");
    expect((await api(b.key, path)).body.status).toBe("left");
    const events = (await sql.query("SELECT type FROM business.events WHERE org_id = $1 ORDER BY created_at, id", [b.org.id])).rows.map((r) => r.type);
    for (const e of ["member.joined", "member.first_data", "member.check_access", "member.recovered", "member.paused", "member.resumed", "member.quiet", "member.left"]) expect(events).toContain(e);
  }, 30_000);

  it("lets a person turn optional items off and on, and join without what their iPhone lacks", async () => {
    const b = await business("Choices", "team");
    const link = await groupLink(b);
    const rosa = phone(link);
    const joined = await rosa.join({ name: "Rosa" });
    const all: string[] = joined.selection;
    const without = all.filter((k) => k !== "routes");
    const person = async (name: string) => (await api(b.key, `/collections/${b.c.publicId}/members?limit=10`)).body.members.find((m: { name: string }) => m.name === name);
    // Said outright: the pretend phone's made-up days may hold no run, so no route.
    await rosa.call("POST", "/connection", { id: randomUUID(), types: [{ type: "routes", records: 1, bytes: 10 }] });
    await rosa.call("POST", "/connection", { id: randomUUID(), types: [{ type: "routes", empty: true }] });
    expect((await person("Rosa")).status).toBe("check_access");
    // Turned off is not missing, even if the phone still calls it empty.
    expect((await rosa.select(without)).selection).toEqual(without);
    expect(await person("Rosa")).toMatchObject({ status: "active", turnedOff: ["routes"], unavailable: [] });
    await rosa.call("POST", "/connection", { id: randomUUID(), types: [{ type: "routes", empty: true }] });
    expect((await person("Rosa")).status).toBe("active");
    // What left just before the switch still counts.
    await rosa.call("POST", "/connection", { id: randomUUID(), types: [{ type: "routes", records: 1, bytes: 10 }] });
    expect(await refusal(rosa.select(without.filter((k) => k !== WEIGHT)))).toBe("400 invalid");
    expect((await rosa.select(all)).selection).toEqual(all);
    await rosa.select(all);
    const events = (await sql.query("SELECT type FROM business.events WHERE org_id = $1 AND type LIKE 'member.item%' ORDER BY created_at, id", [b.org.id])).rows.map((r) => r.type);
    expect(events).toEqual(["member.item_off", "member.item_on"]);

    const old = phone(link);
    const ida = await old.join({ name: "Ida", routes: false, unavailable: [WEIGHT] });
    expect(ida.selection).not.toContain(WEIGHT);
    await old.sync();
    expect(await person("Ida")).toMatchObject({ status: "active", unavailable: [WEIGHT], turnedOff: [] });
    // Never agreed to, so not theirs to turn on without a new invitation.
    expect(await refusal(old.select([...ida.selection, "routes"]))).toBe("409 not_agreed");
    expect(await refusal(phone(link).call("POST", `/join/${old.code}`, { installId: randomUUID(), consentVersion: (await old.invitation()).consentVersion, adult: true, name: "X", selection: all, unavailable: ["HKQuantityTypeIdentifierHeartRate"] }))).toBe("400 invalid");
  }, 30_000);

  it("refuses a reading, a wrong type, a minor and a stale consent", async () => {
    const b = await business("Strict", "team");
    const p = phone(await groupLink(b));
    const read = await p.invitation();
    const body = { installId: randomUUID(), consentVersion: read.consentVersion, adult: true, name: "Ida", selection: read.collection.items.map((i: { key: string }) => i.key) };
    const join = (part: object) => refusal(p.call("POST", `/join/${p.code}`, { ...body, ...part }));
    expect(await join({ adult: false })).toBe("403 adults_only");
    expect(await join({ consentVersion: "old" })).toBe("409 changed");
    expect(await join({ name: " " })).toBe("400 invalid");
    expect(await join({ selection: [] })).toBe("400 invalid");
    await p.join({ name: "Ida" });
    const check = (part: object) => refusal(p.call("POST", "/connection", { id: randomUUID(), types: [], ...part }));
    expect(await check({ samples: [{ value: 78 }] })).toBe("400 invalid");
    expect(await check({ types: [{ type: WEIGHT, records: 1, value: 78 }] })).toBe("400 invalid");
    expect(await check({ types: [{ type: "HKQuantityTypeIdentifierHeartRate", records: 1 }] })).toBe("400 invalid");
    // A check-in whose answer was lost counts once.
    const same = { id: randomUUID(), types: [{ type: WEIGHT, records: 5, bytes: 10 }] };
    await p.call("POST", "/connection", same);
    await p.call("POST", "/connection", same);
    expect((await sql.query("SELECT sum(records)::int AS n FROM business.member_days WHERE org_id = $1", [b.org.id])).rows[0].n).toBe(5);
  });

  it("covers 50 on Team, and gives a free place to the next person", async () => {
    const b = await business("Fifty", "team");
    const link = await groupLink(b);
    const people: InstanceType<typeof PretendIphone>[] = [];
    // Several at once: the last places must not be given twice.
    for (let i = 0; i < 52; i += 13) await Promise.all(Array.from({ length: 13 }, async (_, j) => { const p = phone(link); await p.join({ name: `Person ${i + j}` }); people.push(p); }));
    const covered = async () => (await sql.query("SELECT count(*) FILTER (WHERE covered)::int AS n FROM business.members WHERE org_id = $1 AND state = 'joined'", [b.org.id])).rows[0].n;
    expect(await covered()).toBe(50);
    expect((await people[0].invitation()).covered).toBe(false);
    await people.find((p) => p.connection.covered)!.change("leave").catch(() => {});
    expect(await covered()).toBe(50);
    await admin.updateOrganization(adminSession, b.org.id, "Fifty", "organization", null);
    expect(await covered()).toBe(51);
  }, 60_000);

  it("covers 15 on Solo, and the next ones once the plan grows", async () => {
    const b = await business("Fifteen", "solo");
    const link = await groupLink(b);
    await Promise.all(Array.from({ length: 17 }, (_, i) => phone(link).join({ name: `Client ${i}` })));
    const covered = () => db.inOrg(b.org.id, async (q) => collections.coverage(q, (await collections.readOrg(q))!.plan));
    expect(await covered()).toEqual({ people: 17, covered: 15, limit: 15 });
    await expect(db.inOrg(b.org.id, (q) => collections.createCollection(q, b.org, { title: "Study", serverUrl: receiverUrl, definition: { ...definition, known: "code" }, ethicsRef: "", endsAt: null } as never))).rejects.toThrow("part of Organization");
    await admin.updateOrganization(adminSession, b.org.id, "Fifteen", "team", null);
    expect(await covered()).toEqual({ people: 17, covered: 17, limit: 50 });
    await admin.updateOrganization(adminSession, b.org.id, "Fifteen", "solo", null);
    expect(await covered()).toEqual({ people: 17, covered: 15, limit: 15 });
  }, 60_000);

  it("knows people in a study by code only", async () => {
    const b = await business("Study", "organization", { known: "code", cadence: "once" });
    await invite(b, "", "HS-4471");
    const link = await groupLink(b);
    expect(await refusal(phone(link).join({ code: "HS-9999" }))).toBe("404 unknown_code");
    const p = phone(link);
    await p.join({ code: "hs-4471", name: "Never kept" });
    expect(await refusal(phone(link).join({ code: "HS-4471" }))).toBe("410 used");
    expect((await sql.query("SELECT name FROM business.members WHERE org_id = $1", [b.org.id])).rows).toEqual([{ name: "" }]);
    // One copy is done only once the business's server has it.
    expect((await p.call("POST", "/connection", { id: randomUUID(), types: [], finished: true, serverError: "unauthorized" })).status).toBe("server_refused");
    expect((await p.sync({ finished: true })).connection.status).toBe("done");
  });

  it("shows one business nothing of another's", async () => {
    const [a, b] = [await business("Alpha", "team"), await business("Beta", "team")];
    const p = phone((await invite(a, "Rosa", "r-1")).url);
    await p.join({ name: "Rosa" });
    expect((await api(b.key, `/collections/${a.c.publicId}/members`)).status).toBe(404);
    expect((await api(b.key, "/collections")).body.collections).toHaveLength(1);
    expect((await api("puls_live_wrong", "/collections")).status).toBe(401);
    const tables = (await sql.query("SELECT table_name FROM information_schema.columns WHERE table_schema = 'business' AND column_name = 'org_id' AND table_name IN (SELECT tablename FROM pg_tables WHERE schemaname = 'business')")).rows.map((r) => r.table_name as string);
    expect(tables.length).toBeGreaterThan(8);
    for (const t of tables) {
      // No WHERE anywhere: the database alone decides (tables it may not read at all are fine too).
      const rows = await db.inOrg(b.org.id, (q) => q<{ org_id: string }>(`SELECT DISTINCT org_id::text FROM ${t}`)).catch((e: { code?: string }) => { expect(e.code, t).toBe("42501"); return []; });
      expect(rows.every((r) => r.org_id === b.org.id), t).toBe(true);
      expect(await db.lookup(`SELECT 1 FROM ${t}`).catch(() => []), `${t} with no business set`).toEqual([]);
    }
    await expect(db.inOrg(b.org.id, (q) => q("UPDATE members SET name = 'x' WHERE org_id = $1 RETURNING id", [a.org.id]))).resolves.toEqual([]);
    for (const t of ["public.quantity_samples", "public.users", "auth.accounts", "auth.sessions"]) await expect(db.lookup(`SELECT 1 FROM ${t}`), t).rejects.toMatchObject({ code: "42501" });
  });

  it("signs a webhook and sends it again until it is taken", async () => {
    const b = await business("Hooked", "team");
    const id = await db.inOrg(b.org.id, async (q) => (await q<{ id: string }>("INSERT INTO webhooks (org_id, url) VALUES ($1, $2) RETURNING id", [b.org.id, `${receiverUrl}/hook`]))[0].id);
    hookStatus = 500;
    await phone(await groupLink(b)).join({ name: "Theo" });
    await worker.runOnce();
    await worker.runOnce();
    expect(hooks).toHaveLength(1);
    hookStatus = 200;
    await sql.query("UPDATE business.deliveries SET next_at = now() WHERE org_id = $1", [b.org.id]);
    await worker.runOnce();
    expect(hooks).toHaveLength(2);
    expect(hooks[1].body).toBe(hooks[0].body);
    const [, t] = /^t=(\d+),v1=/.exec(hooks[1].signature)!;
    expect(hooks[1].signature).toBe(tokens.signWebhook(tokens.webhookSecret(process.env.WEB_BUSINESS_SECRET!, id), hooks[1].body, Number(t)));
    expect(JSON.parse(hooks[1].body)).toMatchObject({ type: "member.joined", collection: b.c.publicId, member: { name: "Theo", status: "waiting" } });
    expect((await sql.query("SELECT attempts, last_result, next_at FROM business.deliveries WHERE org_id = $1", [b.org.id])).rows).toEqual([{ attempts: 2, last_result: "Delivered", next_at: null }]);
  });

  it("ends a plan, and restores it", async () => {
    const b = await business("Ending", "team");
    const link = await groupLink(b);
    const p = phone(link);
    await p.join({ name: "Elena" });
    await admin.updateOrganization(adminSession, b.org.id, "Ending", "team", Date.now() + 1000);
    await sql.query("UPDATE business.organizations SET ends_at = now() - interval '1 second' WHERE id = $1", [b.org.id]);
    expect(await refusal(p.sync())).toBe("410 ended");
    // The key was replaced while this phone was away: it still gets its token.
    await sql.query("UPDATE business.collections SET key_version = key_version + 1 WHERE org_id = $1", [b.org.id]);
    const before = p.connection.server.token;
    const ended = await p.call("GET", "/connection").catch((e: { answer: unknown }) => e.answer);
    expect(ended).toMatchObject({ error: "ended", connection: { covered: false, sending: true, server: { url: receiverUrl } } });
    expect(ended.connection.server.token).not.toBe(before);
    expect((await api(b.key, "/collections")).body.error).toBe("ended");
    expect(await refusal(phone(link).join({ name: "Late" }))).toBe("410 closed");
    // Leaving still works, and stays true when the plan comes back.
    const gone = phone(link);
    await sql.query("UPDATE business.organizations SET ends_at = NULL WHERE id = $1", [b.org.id]);
    await gone.join({ name: "Theo" });
    await sql.query("UPDATE business.organizations SET ends_at = now() - interval '1 second' WHERE id = $1", [b.org.id]);
    expect(await refusal(gone.change("pause"))).toBe("410 ended");
    expect((await gone.change("leave")).status).toBe("left");
    await admin.updateOrganization(adminSession, b.org.id, "Ending", "team", null);
    expect((await sql.query("SELECT status FROM business.members WHERE org_id = $1 AND name = 'Theo'", [b.org.id])).rows).toEqual([{ status: "left" }]);
    expect(await refusal(p.sync())).toBe("none");
    // Closing the collection stops every phone.
    await db.inOrg(b.org.id, (q) => collections.closeCollection(q, b.c.publicId));
    expect(await refusal(p.sync())).toBe("410 closed");
  });

  it("forgets everyone a while after the end", async () => {
    const b = await business("Gone", "team");
    const p = phone(await groupLink(b));
    await p.join({ name: "Ana" });
    await sql.query("UPDATE business.organizations SET ends_at = now() - interval '31 days' WHERE id = $1", [b.org.id]);
    await sql.query("CALL business.prune(0, '{}')");
    expect((await sql.query("SELECT 1 FROM business.members WHERE org_id = $1", [b.org.id])).rowCount).toBe(0);
    // Its phone still learns why, rather than being told its token is wrong.
    expect(await refusal(p.sync())).toBe("410 ended");
  });

  /** Someone signed in to `userId`'s account, as the session the database sees. */
  async function signIn(userId: string, email: string): Promise<Buffer> {
    const { createSession, tokenHash } = await import("./accounts/session");
    const account = (await sql.query("INSERT INTO auth.accounts (user_id, email, password_hash) VALUES ($1, $2, 'unused') RETURNING id::text", [userId, email])).rows[0].id;
    return tokenHash(await createSession(account, { ip: null, userAgent: null } as never))!;
  }

  it("lets the owner, and only the owner, change the team", async () => {
    const team = await import("./business/team");
    const { acceptInvite, findInvite } = await import("./accounts/store");
    const { orgForSession } = await import("./business/staff");
    const { tokenHash } = await import("./accounts/session");
    const b = await business("Crew", "team");
    const other = await business("Rival", "team");
    const owner = await signIn(b.userId, `crew-${tag}@example.com`);
    const rival = await signIn(other.userId, `rival-${tag}@example.com`);
    const email = `mate-${tag}@example.com`;

    const first = await team.inviteTeammate(owner, email);
    const token = await team.inviteTeammate(owner, email);
    expect(await findInvite(first)).toBeNull();
    expect(await team.listTeam(owner)).toMatchObject([{ owner: true, you: true, joined: true }, { email, owner: false, joined: false }]);
    const accepted = await acceptInvite(token, "unused", { ip: null, userAgent: null } as never, null);
    if (!accepted.ok) throw new Error(accepted.reason);
    const mate = tokenHash(accepted.sessionToken)!;
    expect(await orgForSession({ id: mate, demo: false })).toEqual({ orgId: b.org.id, businessOnly: true });
    // One line for each business in the administrator's list, whoever is on it.
    expect((await admin.organizations(adminSession)).filter((o) => o.id === b.org.id)).toHaveLength(1);

    const [, them] = await team.listTeam(owner);
    await expect(team.inviteTeammate(mate, `more-${tag}@example.com`)).rejects.toThrow("Only the owner");
    await expect(team.removeTeammate(mate, b.userId)).rejects.toThrow("Only the owner");
    await expect(team.inviteTeammate(rival, email)).rejects.toThrow("cannot be added");
    await expect(team.removeTeammate(rival, them.userId)).rejects.toThrow("no longer on your team");
    await expect(team.removeTeammate(owner, b.userId)).rejects.toThrow("no longer on your team");
    const { query } = await import("./db");
    for (const call of ["business.drop_teammate($1::uuid)", "business.require_owner(decode(replace($1, '-', ''), 'hex'))"]) {
      await expect(query(`SELECT ${call}`, [them.userId])).rejects.toMatchObject({ code: "42501" });
    }

    await team.removeTeammate(owner, them.userId);
    expect(await orgForSession({ id: mate, demo: false })).toBeNull();
    expect((await sql.query("SELECT 1 FROM users WHERE id = $1", [them.userId])).rowCount).toBe(0);
    // The owner's account going takes the business and its teammates with it.
    await team.inviteTeammate(owner, email);
    const again = (await team.listTeam(owner))[1].userId;
    await sql.query("DELETE FROM business.staff WHERE user_id = $1", [b.userId]);
    await sql.query("CALL business.prune(0, '{}')");
    expect((await sql.query("SELECT 1 FROM business.organizations WHERE id = $1", [b.org.id])).rowCount).toBe(0);
    expect((await sql.query("SELECT 1 FROM users WHERE id = $1", [again])).rowCount).toBe(0);
  });

  it("emails a business once a day at most, and only when somebody newly needs help", async () => {
    const b = await business("Alarm", "team");
    const p = phone(await groupLink(b));
    await p.join({ name: "Ana" });
    const mailed = async () => (await sql.query("SELECT alerted_at > now() - interval '1 minute' AS now FROM business.organizations WHERE id = $1", [b.org.id])).rows[0].now;
    const needsHelp = (ago: string) => sql.query("UPDATE business.members SET status = 'check_access', status_since = now() - $2::interval WHERE org_id = $1", [b.org.id, ago]);
    const last = (ago: string) => sql.query("UPDATE business.organizations SET alerted_at = now() - $2::interval WHERE id = $1", [b.org.id, ago]);
    await needsHelp("1 hour");
    await last("23 hours");
    await worker.runOnce();
    expect(await mailed()).toBe(false);
    await last("25 hours");
    await sql.query("UPDATE business.organizations SET alerts = false WHERE id = $1", [b.org.id]);
    await worker.runOnce();
    expect(await mailed()).toBe(false);
    await sql.query("UPDATE business.organizations SET alerts = true WHERE id = $1", [b.org.id]);
    await worker.runOnce();
    expect(await mailed()).toBe(true);
    // Still in need two days on, and already said.
    await needsHelp("49 hours");
    await last("48 hours");
    await worker.runOnce();
    expect(await mailed()).toBe(false);
  });

  it("counts everyone across the collections still open", async () => {
    const b = await business("Whole", "team");
    const second = await db.inOrg(b.org.id, (q) => collections.createCollection(q, b.org, { title: "Second", serverUrl: receiverUrl, definition, ethicsRef: "", endsAt: null } as never));
    await phone(await groupLink(b)).join({ name: "Ana" });
    await phone(await groupLink({ org: b.org, c: second })).join({ name: "Theo" });
    const everyone = () => db.inOrg(b.org.id, async (q) => [(await members.overview(q, null)).counts.all, (await members.listMembers(q, null, { limit: 10, offset: 0 })).total, (await members.overview(q, second.id)).counts.all]);
    expect(await everyone()).toEqual([2, 2, 1]);
    expect(await db.inOrg(b.org.id, (q) => members.recentActivity(q, 5))).toMatchObject([{ member: "Theo", type: "member.joined" }, { member: "Ana" }]);
    await db.inOrg(b.org.id, (q) => collections.closeCollection(q, second.publicId));
    expect(await everyone()).toEqual([1, 1, 1]);
  });

  it("tells phones when to remind their person, and follows a change", async () => {
    const b = await business("Nudge", "team");
    const link = await groupLink(b);
    const p = phone(link);
    const read = await p.invitation();
    expect(read.collection.reminders).toEqual({ afterDays: 7, repeatDays: null });
    await p.join({ name: "Ana" });
    const set = (r: { afterDays: number; repeatDays: number | null } | null) => db.inOrg(b.org.id, async (q) => collections.setReminders(q, (await collections.findCollection(q, b.c.publicId))!, r));
    await set({ afterDays: 3, repeatDays: 7 });
    expect((await p.sync()).connection.reminders).toEqual({ afterDays: 3, repeatDays: 7 });
    await set(null);
    expect((await p.sync()).connection.reminders).toBeNull();
    // Nobody agreed to it, so changing it asks nobody again.
    expect((await phone(link).invitation()).consentVersion).toBe(read.consentVersion);
    const once = await db.inOrg(b.org.id, (q) => collections.createCollection(q, b.org, { title: "Once", serverUrl: receiverUrl, definition: { ...definition, cadence: "once" }, ethicsRef: "", endsAt: null } as never));
    expect((await phone(await groupLink({ org: b.org, c: once })).invitation()).collection.reminders).toBeNull();
  });

  it("never pairs an iPhone to an account made for a business", async () => {
    const b = await business("Office", "team");
    expect(members.FILTERS).toContain("help");
    const hash = await signIn(b.userId, `office-${tag}@example.com`);
    const { orgForSession } = await import("./business/staff");
    expect(await orgForSession({ id: hash, demo: false })).toEqual({ orgId: b.org.id, businessOnly: true });
    expect(await orgForSession({ id: hash, demo: true })).toBeNull();
    const { query } = await import("./db");
    await expect(query("SELECT * FROM auth.issue_device_token($1, $2, $3, $4)", [hash, Buffer.alloc(32, 1), "abcdefgh", "iPhone"])).rejects.toMatchObject({ code: "42501" });
  });
});
