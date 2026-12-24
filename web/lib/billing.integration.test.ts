// Paying for a business plan against a real, migrated database
// (049_business_billing.sql) and a stand-in for Stripe
// (scripts/pretend-stripe.mjs), through the viewer's own webhook: nobody joins
// before a plan is paid for, the plan follows Stripe, a failed payment leaves
// 30 days, a cancelled plan what was paid for, a business approved for free is
// never touched, and nobody pays for a business that was deleted. Skipped
// without the connection strings.

import { randomUUID } from "node:crypto";
import type { AddressInfo } from "node:net";
import { Client } from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";

import type { PretendStripe } from "../scripts/pretend-stripe.mjs";
import { requireIntegrationDatabases } from "./integrationEnv";

const { webUrl: WEB_URL, adminUrl: ADMIN_URL } = requireIntegrationDatabases();
const BUSINESS_URL = process.env.BUSINESS_APP_DATABASE_URL;
const BASE = "https://enterprise.example";
const SECRET = "whsec_pretend";
const DAY = 86_400_000;
const tag = randomUUID().slice(0, 8);

describe.skipIf(!WEB_URL || !ADMIN_URL || !BUSINESS_URL)("paying for a plan (integration)", () => {
  let sql: Client;
  let stripe: PretendStripe;
  let adminSession: Buffer;
  let adminAccount: string;
  let admin: typeof import("./business/admin");
  let billing: typeof import("./business/billing");
  let collections: typeof import("./business/collections");
  let db: typeof import("./business/db");
  let query: typeof import("./db").query;
  const statuses: number[] = [];
  type Staff = import("./business/staff").Staff;

  async function signIn(account: string): Promise<Buffer> {
    const { createSession, tokenHash } = await import("./accounts/session");
    return tokenHash(await createSession(account, { ip: null, userAgent: null } as never))!;
  }
  const accountFor = async (user: string, email: string, isAdmin = false): Promise<string> =>
    (await sql.query("INSERT INTO auth.accounts (user_id, email, password_hash, is_admin) VALUES ($1, $2, 'unused', $3) RETURNING id::text", [user, email, isAdmin])).rows[0].id;

  beforeAll(async () => {
    Object.assign(process.env, {
      WEB_ACCOUNTS: "true", TRUST_PROXY_HEADERS: "true", DATABASE_URL: WEB_URL, WEB_PUBLIC_URL: BASE,
      WEB_BUSINESS: "true", WEB_BUSINESS_DATABASE_URL: BUSINESS_URL, WEB_BUSINESS_SECRET: "integration-secret-integration-secret",
      WEB_STRIPE_KEY: "sk_test_pretend", WEB_STRIPE_WEBHOOK_SECRET: SECRET,
    });
    const [{ PretendStripe: Stand }, { setUp }, { POST }] = await Promise.all([import("../scripts/pretend-stripe.mjs"), import("../scripts/stripe-setup.mjs"), import("@/app/api/business/stripe/route")]);
    const webhook = async (body: string, signature: string) => void statuses.push((await POST(new Request(`${BASE}/api/business/stripe`, { method: "POST", body, headers: { "Stripe-Signature": signature } }))).status);
    stripe = await new Stand({ webhook, secret: SECRET }).listen(0);
    const api = `http://127.0.0.1:${(stripe.server.address() as AddressInfo).port}`;
    stripe.url = api;
    process.env.WEB_STRIPE_API = api;
    for (let i = 0; i < 2; i += 1) await setUp({ key: "sk_test_pretend", api, viewer: BASE, log: () => {} });

    sql = new Client({ connectionString: ADMIN_URL });
    await sql.connect();
    [admin, billing, collections, db, { query }] = await Promise.all([import("./business/admin"), import("./business/billing"), import("./business/collections"), import("./business/db"), import("./db")]);
    const user = randomUUID();
    await sql.query("INSERT INTO users (id) VALUES ($1)", [user]);
    adminAccount = await accountFor(user, `pay-admin-${tag}@example.com`, true);
    adminSession = await signIn(adminAccount);
  }, 60_000);

  afterAll(async () => {
    stripe?.server.close();
    await (await import("./db")).getPool()?.end();
    await sql?.query("DELETE FROM business.organizations WHERE contact_email LIKE $1", [`%-${tag}@example.com`]);
    await sql?.query("DELETE FROM business.billing WHERE org_id IS NULL");
    await sql?.end();
  });

  /** An approved business that signed the agreement; `now` reads it again. */
  async function business(name: string, pays: "free" | "paid", plan = "team") {
    const email = `${name.toLowerCase()}-${tag}@example.com`;
    await admin.joinWaitlist({ email, name, people: "up_to_50", note: "" });
    const entry = (await admin.waitlist(adminSession)).find((w) => w.email === email)!;
    await admin.approve(adminSession, adminAccount, entry.id, name, plan, pays);
    const { id, user_id: user } = (await sql.query("SELECT o.id::text, s.user_id::text FROM business.organizations o JOIN business.staff s ON s.org_id = o.id WHERE o.contact_email = $1", [email])).rows[0];
    const session = await signIn(await accountFor(user, email));
    const { TERMS_VERSION } = await import("./business/terms");
    await db.inOrg(id, async (q) => {
      await q("UPDATE organizations SET privacy_url = 'https://example.com/privacy'");
      await q("INSERT INTO agreements (org_id, name, email, version) VALUES ($1, 'Jonas Weber', $2, $3)", [id, email, TERMS_VERSION]);
    });
    const org = async () => (await db.inOrg(id, collections.readOrg))!;
    const staff = async () => ({ session: { id: session }, org: await org(), businessOnly: true }) as unknown as Staff;
    return { id, user, session, org, staff };
  }
  type Business = Awaited<ReturnType<typeof business>>;
  const idOf = (url: string) => url.split("/").pop()!;
  const customer = async (b: Business) => (await sql.query("SELECT customer_id FROM business.billing WHERE org_id = $1", [b.id])).rows[0]?.customer_id as string;
  async function subscribe(b: Business, plan: "solo" | "team" | "organization" = "team", yearly = false) {
    await stripe.pay(idOf(await billing.startCheckout(await b.staff(), plan, yearly)));
    return stripe.running(await customer(b))!;
  }
  const days = (at: number | null) => (at === null ? null : Math.round((at - Date.now()) / DAY));

  it("sets a Stripe account up once, however often it runs", () => {
    expect((stripe.prices as { lookup_key: string; unit_amount: number }[]).map((p) => [p.lookup_key, p.unit_amount])).toEqual([
      ["puls_solo_month", 2000], ["puls_solo_year", 20000], ["puls_team_month", 4900], ["puls_team_year", 49000], ["puls_organization_month", 19900], ["puls_organization_year", 199000],
    ]);
    expect([stripe.configurations, stripe.hooks].map((x) => (x as unknown[]).length)).toEqual([1, 1]);
  });

  it("lets nobody join until a plan is paid for, and then whom it covers", async () => {
    const b = await business("Pays", "paid", "solo");
    expect(collections.needsPlan(await b.org())).toBe(true);
    const { takesPeople } = await import("./business/phone");
    const definition = { types: ["HKWorkoutTypeIdentifier"], daily: [], workouts: [], routes: "off", cadence: "ongoing", history: "30d", known: "name" };
    // Everything can be prepared before.
    const c = await db.inOrg(b.id, async (q) => collections.createCollection(q, await b.org(), { title: "Training", serverUrl: "https://sync.example.com", definition, ethicsRef: "", endsAt: null } as never));
    expect(takesPeople(await b.org(), c)).toBe(false);
    await expect(db.inOrg(b.id, async (q) => collections.createGroupLink(q, await b.org(), c))).rejects.toThrow("Choose a plan first");
    await expect(db.inOrg(b.id, async (q) => collections.createInvites(q, await b.org(), c, [{ label: "Ana", ref: null }]))).rejects.toThrow("Choose a plan first");

    await subscribe(b, "team", true);
    expect(await b.org()).toMatchObject({ plan: "team", endsAt: null, subscription: { status: "active", yearly: true, amount: 49000, failed: false } });
    expect(takesPeople(await b.org(), c)).toBe(true);
    await db.inOrg(b.id, async (q) => collections.createGroupLink(q, await b.org(), c));
    expect(statuses.every((s) => s === 200)).toBe(true);
    expect((await admin.organizations(adminSession)).find((o) => o.id === b.id)).toMatchObject({ billing: "paid", customer: { live: false, status: "active", failed: false } });
  });

  it("never sells a second plan beside the first", async () => {
    const b = await business("Twice", "paid");
    const first = idOf(await billing.startCheckout(await b.staff(), "solo", false));
    const second = idOf(await billing.startCheckout(await b.staff(), "team", false));
    // The page left open in the other tab no longer takes money.
    await expect(stripe.pay(first)).rejects.toThrow("checkout_not_open");
    await stripe.pay(second);
    await expect(billing.startCheckout(await b.staff(), "team", false)).rejects.toThrow("already have a plan");
    const mine = await customer(b);
    expect((stripe.subscriptions as { customer: string }[]).filter((s) => s.customer === mine)).toHaveLength(1);
  });

  it("asks no other price than the page shows", async () => {
    const b = await business("Price", "paid");
    const price = (stripe.prices as { lookup_key: string; unit_amount: number }[]).find((p) => p.lookup_key === "puls_team_month")!;
    price.unit_amount = 5000;
    await expect(billing.startCheckout(await b.staff(), "team", false)).rejects.toThrow("differs from plans.ts");
    price.unit_amount = 4900;
  });

  it("follows a changed plan, and a cancelled one to the end of what was paid for", async () => {
    const b = await business("Moves", "paid");
    const s = await subscribe(b);
    const solo = (stripe.prices as { lookup_key: string }[]).find((p) => p.lookup_key === "puls_solo_month");
    await stripe.change(s, { items: { data: [{ ...s.items.data[0], price: solo }] } });
    expect(await b.org()).toMatchObject({ plan: "solo", endsAt: null });
    await stripe.change(s, { cancel_at: s.items.data[0].current_period_end });
    expect(days((await b.org()).endsAt)).toBe(30);
    expect(billing.billingState(await b.org())).toBe("ending");
    await stripe.change(s, { cancel_at: null });
    expect((await b.org()).endsAt).toBeNull();

    stripe.end(s, "cancellation_requested");
    await stripe.event("customer.subscription.deleted", s);
    expect(collections.hasEnded(await b.org())).toBe(true);
    // Paying again opens everything again.
    await subscribe(b);
    expect(await b.org()).toMatchObject({ plan: "team", endsAt: null });
  });

  it("leaves 30 days after a failed payment, also when Stripe gives up sooner", async () => {
    const b = await business("Fails", "paid");
    const s = await subscribe(b);
    await stripe.change(s, { status: "past_due" });
    const ends = (await b.org()).endsAt;
    expect(days(ends)).toBe(30);
    // From the first failure, not the latest.
    await sql.query("UPDATE business.billing SET failed_at = failed_at - interval '12 days' WHERE org_id = $1", [b.id]);
    await stripe.change(s, { status: "past_due" }, "invoice.payment_failed");
    expect(days((await b.org()).endsAt)).toBe(18);
    stripe.end(s, "payment_failed");
    await stripe.event("customer.subscription.deleted", s);
    expect(days((await b.org()).endsAt)).toBe(18);
    expect(billing.billingState(await b.org())).toBe("choose");
    await subscribe(b);
    expect(await b.org()).toMatchObject({ endsAt: null, subscription: { failed: false } });
  });

  it("keeps the newest answer, and finds out by itself when an event is lost", async () => {
    const b = await business("Late", "paid");
    const s = await subscribe(b);
    const older = await query<{ ok: boolean }>("SELECT business.apply_subscription($1, now() - interval '1 hour', 'sub_x', 'canceled', 'solo', false, 1, NULL, NULL, now(), false) AS ok", [await customer(b)]);
    expect(older[0].ok).toBe(false);
    expect((await b.org()).plan).toBe("team");
    stripe.end(s, "cancellation_requested");
    await billing.checkBilling();
    expect(collections.hasEnded(await b.org())).toBe(false);
    await sql.query("UPDATE business.billing SET checked_at = now() - interval '25 hours' WHERE org_id = $1", [b.id]);
    await billing.checkBilling();
    expect(collections.hasEnded(await b.org())).toBe(true);
  });

  it("refuses an event Stripe did not sign, and leaves other customers alone", async () => {
    const { POST } = await import("@/app/api/business/stripe/route");
    const send = async (headers: Record<string, string>) => (await POST(new Request(`${BASE}/api/business/stripe`, { method: "POST", body: "{}", headers }))).status;
    expect(await send({})).toBe(400);
    expect(await send({ "Stripe-Signature": `t=${Math.floor(Date.now() / 1000)},v1=${"a".repeat(64)}` })).toBe(400);
    statuses.length = 0;
    await stripe.event("invoice.paid", { customer: "cus_someoneelse" });
    expect(statuses).toEqual([200]);
  });

  it("never charges or ends a business approved for free", async () => {
    const b = await business("Friend", "free");
    await expect(billing.startCheckout(await b.staff(), "team", false)).rejects.toThrow("Only the owner");
    // Even with a customer of its own somehow.
    await sql.query("INSERT INTO business.billing (customer_id, org_id, live) VALUES ($1, $2, false)", [`cus_free${tag}`, b.id]);
    await query("SELECT business.apply_subscription($1, now(), 'sub_x', 'canceled', 'solo', false, 1, NULL, NULL, now(), false)", [`cus_free${tag}`]);
    expect(await b.org()).toMatchObject({ plan: "team", endsAt: null, billing: "free" });
    await sql.query("DELETE FROM business.billing WHERE org_id = $1", [b.id]);

    // Asked to pay from now on: 30 days as before, and paying keeps it.
    await admin.setBilling(adminSession, b.id, "paid");
    expect(days((await b.org()).endsAt)).toBe(30);
    expect(collections.needsPlan(await b.org())).toBe(false);
    await subscribe(b, "solo");
    expect(await b.org()).toMatchObject({ plan: "solo", endsAt: null });
    // Stripe's to say now, not the form's.
    await expect(admin.setBilling(adminSession, b.id, "free")).rejects.toMatchObject({ code: "55000" });
    await admin.updateOrganization(adminSession, b.id, "Friend and Co", "organization", Date.now());
    expect(await b.org()).toMatchObject({ name: "Friend and Co", plan: "solo", endsAt: null });
  });

  it("lets only the owner pay, and only the viewer's own functions write", async () => {
    const [a, b] = [await business("One", "paid"), await business("Two", "paid")];
    const team = await import("./business/team");
    const mail = `mate-pay-${tag}@example.com`;
    await team.inviteTeammate(a.session, mail);
    const mate = (await team.listTeam(a.session)).find((t) => t.email === mail)!;
    const mateSession = await signIn(await accountFor(mate.userId, mail));
    await expect(billing.startCheckout({ ...(await a.staff()), session: { id: mateSession } } as never, "team", false)).rejects.toThrow("Only the owner");
    await subscribe(a);
    // One business sees nothing of another's, and the pages' role changes nothing.
    expect(await db.inOrg(b.id, (q) => q("SELECT * FROM billing"))).toEqual([]);
    for (const statement of ["UPDATE billing SET status = 'active'", "INSERT INTO billing (customer_id, live) VALUES ('cus_x', false)", "UPDATE organizations SET billing = 'free'", "SELECT apply_subscription('cus_x', now(), 's', 'active', 'solo', false, 1, NULL, NULL, NULL, false)"]) {
      await expect(db.inOrg(b.id, (q) => q(statement))).rejects.toMatchObject({ code: "42501" });
    }
    await expect(query("SELECT * FROM business.billing")).rejects.toMatchObject({ code: "42501" });
  });

  it("opens Stripe's own pages for the rest", async () => {
    const b = await business("Portal", "paid");
    await expect(billing.openPortal(await b.staff(), false)).rejects.toThrow("no payment to manage");
    const s = await subscribe(b);
    await billing.openPortal(await b.staff(), true);
    const last = (stripe.calls as { path: string; params: Record<string, unknown> }[]).at(-1)!;
    expect(last).toMatchObject({ path: "/v1/billing_portal/sessions", params: { return_url: `${BASE}/business/settings/plan?from=stripe`, flow_data: { type: "subscription_update", subscription_update: { subscription: s.id } } } });
  });

  it("stops charging for a business that was deleted", async () => {
    const b = await business("Gone", "paid");
    const s = await subscribe(b);
    const paying = await customer(b);
    await sql.query("DELETE FROM business.staff WHERE org_id = $1", [b.id]);
    await sql.query("CALL business.prune(0, '{}')");
    await sql.query("UPDATE business.billing SET checked_at = now() - interval '2 hours' WHERE customer_id = $1", [paying]);
    await billing.checkBilling();
    expect(s.status).toBe("canceled");
    expect((await sql.query("SELECT 1 FROM business.billing WHERE customer_id = $1", [paying])).rowCount).toBe(0);
  });
});
