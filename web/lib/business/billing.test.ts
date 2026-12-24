import { createHmac } from "node:crypto";
import { describe as group, expect, it } from "vitest";

import { classifyPath } from "../accounts/policy";
import { billingState, currentSubscription, customerOf, describe, type Subscription } from "./billing";
import { lookupKey, PLANS, yearly } from "./plans";
import { encodeForm, isSignedByStripe, stripeConfig, stripeProblem } from "./stripe";

const DAY = 86_400;
const sub = (part: Partial<Subscription> = {}, price: Record<string, unknown> = {}): Subscription => ({
  id: "sub_1", status: "active", created: 1000, cancel_at: null, cancel_at_period_end: false, canceled_at: null, ended_at: null, cancellation_details: null,
  items: { data: [{ current_period_end: 30 * DAY, price: { id: "price_1", unit_amount: 4900, currency: "usd", metadata: { puls_plan: "team" }, recurring: { interval: "month", interval_count: 1 }, ...price } }] }, ...part,
});

group("Stripe settings", () => {
  const env = { WEB_STRIPE_KEY: "sk_test_x", WEB_STRIPE_WEBHOOK_SECRET: "whsec_x" };
  it("are off without a key, and off with a live one until the code says so", () => {
    expect(stripeConfig({})).toBeNull();
    expect(stripeProblem({})).toBeNull();
    expect(stripeConfig(env)).toMatchObject({ live: false, api: "https://api.stripe.com" });
    for (const key of ["sk_live_x", "rk_live_x"]) {
      expect(stripeConfig({ ...env, WEB_STRIPE_KEY: key }, false)).toBeNull();
      expect(stripeProblem({ ...env, WEB_STRIPE_KEY: key }, false)).toContain("live key");
      expect(stripeConfig({ ...env, WEB_STRIPE_KEY: key }, true)?.live).toBe(true);
    }
    expect(stripeProblem({ ...env, WEB_STRIPE_KEY: "pk_test_x" })).toContain("not a Stripe secret key");
    expect(stripeProblem({ WEB_STRIPE_KEY: "sk_test_x" })).toContain("WEBHOOK_SECRET");
  });
  it("send nothing to a stand-in in production", () => {
    expect(stripeConfig({ ...env, WEB_STRIPE_API: "http://localhost:1", NODE_ENV: "production" })?.api).toBe("https://api.stripe.com");
    expect(stripeConfig({ ...env, WEB_STRIPE_API: "http://localhost:1", NODE_ENV: "test" })?.api).toBe("http://localhost:1");
  });
});

group("Stripe's events", () => {
  const body = '{"type":"invoice.paid"}';
  const now = 1_798_000_000_000;
  const sign = (secret: string, t = now / 1000) => createHmac("sha256", secret).update(`${t}.${body}`).digest("hex");
  it("are taken only when signed, recently, over exactly this body", () => {
    const t = now / 1000;
    expect(isSignedByStripe("whsec_a", body, `t=${t},v1=${sign("whsec_a")}`, now)).toBe(true);
    // While a secret is replaced there is one signature for each, and other entries are ignored.
    expect(isSignedByStripe("whsec_a", body, `t=${t},v1=${sign("whsec_b")},v1=${sign("whsec_a")},v0=x,secret=whsec_*`, now)).toBe(true);
    expect(isSignedByStripe("whsec_a", `${body} `, `t=${t},v1=${sign("whsec_a")}`, now)).toBe(false);
    expect(isSignedByStripe("whsec_a", body, `t=${t},v0=${sign("whsec_a")}`, now)).toBe(false);
    expect(isSignedByStripe("whsec_a", body, `t=${t - 301},v1=${sign("whsec_a", t - 301)}`, now)).toBe(false);
    for (const header of [null, "", "t=,v1=", `v1=${sign("whsec_a")}`, `t=${t},v1=zz`]) expect(isSignedByStripe("whsec_a", body, header, now)).toBe(false);
  });
  it("name a customer only when they are about a plan", () => {
    const event = (type: string, customer: unknown = "cus_1") => ({ type, data: { object: { customer } } });
    expect(customerOf(event("customer.subscription.updated"))).toBe("cus_1");
    expect(customerOf(event("invoice.payment_failed"))).toBe("cus_1");
    expect(customerOf(event("charge.refunded"))).toBeNull();
    expect(customerOf(event("invoice.paid", null))).toBeNull();
    expect(customerOf(null)).toBeNull();
  });
  it("reach the viewer without a session, at that address only", () => {
    expect(classifyPath("/api/business/stripe")).toBe("oauth");
    expect(classifyPath("/api/business/stripe/more")).toBe("protected");
  });
});

group("a subscription", () => {
  it("that runs counts before one that ended, whichever is newer", () => {
    const over = sub({ id: "sub_old", status: "canceled", created: 3000 });
    expect(currentSubscription([over, sub()])?.id).toBe("sub_1");
    expect(currentSubscription([over, sub({ status: "canceled" })])?.id).toBe("sub_old");
    // A first payment that did not go through is no plan.
    expect(currentSubscription([sub({ status: "incomplete" }), sub({ status: "incomplete_expired" })])).toBeNull();
  });
  it("is read from its price, which keeps its plan after the price changed", () => {
    expect(describe(sub())).toMatchObject({ plan: "team", yearly: false, amount: 4900, cancelAt: null, failed: false, periodEnd: new Date(30 * DAY * 1000) });
    expect(describe(sub({}, { recurring: { interval: "year", interval_count: 1 } })).yearly).toBe(true);
    expect(() => describe(sub({}, { metadata: {} }))).toThrow("no plan of ours");
  });
  it("says when it was cancelled in either of Stripe's two ways, and what failed", () => {
    expect(describe(sub({ cancel_at: 5 * DAY })).cancelAt).toEqual(new Date(5 * DAY * 1000));
    expect(describe(sub({ cancel_at_period_end: true })).cancelAt).toEqual(new Date(30 * DAY * 1000));
    for (const status of ["past_due", "unpaid"]) expect(describe(sub({ status })).failed).toBe(true);
    const ended = (reason: string) => describe(sub({ status: "canceled", ended_at: DAY, cancellation_details: { reason } })).failed;
    expect([ended("payment_failed"), ended("payment_disputed"), ended("cancellation_requested")]).toEqual([true, true, false]);
  });
});

group("the plan page", () => {
  const paid = (part: object | null, endsAt: number | null = null) => billingState({ billing: "paid", endsAt, subscription: part && ({ id: "sub_1", status: "active", yearly: false, amount: 4900, periodEnd: 1, failed: false, ...part }) });
  const later = Date.now() + 1e9;
  it("knows where a business stands", () => {
    expect(billingState({ billing: "free", subscription: null, endsAt: null })).toBe("free");
    expect(paid(null)).toBe("choose");
    expect(paid(null, later)).toBe("choose");
    expect(paid({})).toBe("running");
    expect(paid({}, later)).toBe("ending");
    expect(paid({ status: "past_due", failed: true }, later)).toBe("failed");
    expect(paid({ status: "past_due", failed: true }, 1)).toBe("failed");
    expect(paid({ status: "canceled" }, 1)).toBe("ended");
  });
  it("sells a year for ten months", () => {
    expect((["solo", "team", "organization"] as const).map((p) => [PLANS[p].monthly, yearly(p), lookupKey(p, true)])).toEqual([[20, 200, "puls_solo_year"], [49, 490, "puls_team_year"], [199, 1990, "puls_organization_year"]]);
  });
});

it("encodes nested values as Stripe reads them", () => {
  expect(decodeURIComponent(encodeForm({ mode: "a b", items: [{ price: "p", n: 1 }], tax: { enabled: true }, none: undefined }))).toBe("mode=a b&items[0][price]=p&items[0][n]=1&tax[enabled]=true");
});
