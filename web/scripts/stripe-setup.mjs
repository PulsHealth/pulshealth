// Puts the business plans into a Stripe account (docs/business.md, "Payments"):
// a product for each plan with its monthly and yearly price from
// lib/business/plans.ts, the settings of the customer portal, and, with an
// address, the webhook. Run it again after changing a price: it adds the new
// price and moves the plan to it, and whoever already pays keeps the old one.
//
//   WEB_STRIPE_KEY=sk_test_… node scripts/stripe-setup.mjs https://<viewer>
//
// Prints the webhook's secret once, when it makes the webhook.

import { fileURLToPath } from "node:url";

import { lookupKey, PLANS, yearly } from "../lib/business/plans.ts";
import { LIVE_PAYMENTS, stripe, StripeError } from "../lib/business/stripe.ts";

const MARK = "business"; // PORTAL_MARK in lib/business/billing.ts
const TAX_CODE = "txcd_10103001"; // software as a service, for businesses
const EVENTS = ["checkout.session.completed", "checkout.session.async_payment_succeeded", "customer.subscription.created", "customer.subscription.updated", "customer.subscription.deleted", "customer.subscription.paused", "customer.subscription.resumed", "invoice.paid", "invoice.payment_failed"];

export async function setUp({ key, api = "https://api.stripe.com", viewer, log = console.log }) {
  if (!/^(sk|rk)_(test|live)_/.test(key ?? "")) throw new Error("Set WEB_STRIPE_KEY to a Stripe secret key (sk_test_…).");
  if (/_live_/.test(key) && !LIVE_PAYMENTS) throw new Error("That is a live key, and this version takes no real payments (LIVE_PAYMENTS in lib/business/stripe.ts).");
  const call = (method, path, params, id) => stripe({ key, api }, method, path, params, id);

  const products = [];
  for (const [plan, { name, people }] of Object.entries(PLANS)) {
    const product = `puls_${plan}`;
    const about = { name: `PulsHealth ${name}`, description: people === null ? "Any number of people" : `Up to ${people} people`, tax_code: TAX_CODE, metadata: { puls_plan: plan } };
    const there = await call("GET", `/v1/products/${product}`).catch((e) => {
      if (e instanceof StripeError && e.status === 404) return null;
      throw e;
    });
    await (there ? call("POST", `/v1/products/${product}`, about) : call("POST", "/v1/products", { id: product, ...about }));
    const prices = [];
    for (const perYear of [false, true]) {
      const lookup = lookupKey(plan, perYear);
      const cents = (perYear ? yearly(plan) : PLANS[plan].monthly) * 100;
      let [price] = (await call("GET", "/v1/prices", { lookup_keys: [lookup], active: true })).data;
      if (price?.unit_amount !== cents) {
        price = await call("POST", "/v1/prices", {
          product, unit_amount: cents, currency: "usd", recurring: { interval: perYear ? "year" : "month" },
          lookup_key: lookup, transfer_lookup_key: true, metadata: { puls_plan: plan },
        });
        log(`${name}: $${cents / 100} a ${perYear ? "year" : "month"}, new`);
      } else log(`${name}: $${cents / 100} a ${perYear ? "year" : "month"}, already there`);
      prices.push(price.id);
    }
    products.push({ product, prices });
  }

  const settings = {
    metadata: { puls: MARK },
    features: {
      customer_update: { enabled: true, allowed_updates: ["name", "email", "address", "tax_id"] },
      invoice_history: { enabled: true },
      payment_method_update: { enabled: true },
      // The time that was paid for stays theirs.
      subscription_cancel: { enabled: true, mode: "at_period_end" },
      // A bigger plan starts now, for the difference; a smaller or shorter one at the next renewal.
      subscription_update: {
        enabled: true, default_allowed_updates: ["price"], products, proration_behavior: "always_invoice",
        schedule_at_period_end: { conditions: [{ type: "decreasing_item_amount" }, { type: "shortening_interval" }] },
      },
    },
  };
  const portal = (await call("GET", "/v1/billing_portal/configurations", { active: true, limit: 100 })).data.find((c) => c.metadata?.puls === MARK);
  await call("POST", `/v1/billing_portal/configurations${portal ? `/${portal.id}` : ""}`, settings);
  log(`Customer portal: ${portal ? "updated" : "new"}`);

  if (!viewer) return null;
  const url = new URL("/api/business/stripe", viewer).href;
  const hook = (await call("GET", "/v1/webhook_endpoints", { limit: 100 })).data.find((w) => w.url === url);
  if (hook) {
    await call("POST", `/v1/webhook_endpoints/${hook.id}`, { enabled_events: EVENTS });
    log("Webhook: already there. Its secret is in Stripe, under Developers, Webhooks.");
    return null;
  }
  const { secret } = await call("POST", "/v1/webhook_endpoints", { url, enabled_events: EVENTS });
  log("Webhook: new. Put this in the viewer's .env:");
  log(`WEB_STRIPE_WEBHOOK_SECRET=${secret}`);
  return secret;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  await setUp({ key: process.env.WEB_STRIPE_KEY, viewer: process.argv[2] }).catch((e) => {
    console.error(e.message);
    process.exit(1);
  });
}
