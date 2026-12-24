// Paying for a plan (docs/business.md, "Payments"). Stripe holds the
// subscription and is the only judge of it: every event, every return from
// one of its pages and a daily check asks Stripe for the customer's
// subscriptions and stores the answer (049_business_billing.sql), so events
// that arrive twice, late or out of order change nothing. Server-only.

import { query } from "../db";
import { hasEnded, isReady, type Org } from "./collections";
import { requireBusiness } from "./config";
import { InvalidInput } from "./definition";
import { isPlan, lookupKey, type Plan, PLANS, yearly as perYear } from "./plans";
import type { Staff } from "./staff";
import { type Param, stripe, type StripeConfig, stripeConfig } from "./stripe";

const PLAN_PAGE = "/business/settings/plan";
/** What scripts/stripe-setup.mjs marks the customer portal's settings with. */
export const PORTAL_MARK = "business";

interface List<T> {
  data: T[];
}
interface Price {
  id: string;
  unit_amount: number | null;
  currency: string;
  metadata: Record<string, string>;
  recurring: { interval: string; interval_count: number } | null;
}
export interface Subscription {
  id: string;
  status: string;
  created: number;
  cancel_at: number | null;
  cancel_at_period_end: boolean;
  canceled_at: number | null;
  ended_at: number | null;
  cancellation_details: { reason: string | null } | null;
  items: List<{ price: Price; quantity?: number; current_period_end: number }>;
}

function requireStripe(): StripeConfig {
  const config = stripeConfig();
  if (!config) throw new InvalidInput("Payments are not open yet.");
  return config;
}

// ── what Stripe says ───────────────────────────────────────────────────────

const OVER = ["canceled", "incomplete", "incomplete_expired"];
/** The one that counts: whichever is still running, else the last that ran. A first payment that never went through is none. */
export function currentSubscription(all: Subscription[]): Subscription | null {
  const rank = (s: Subscription) => (OVER.includes(s.status) ? 0 : 1);
  return all.filter((s) => !s.status.startsWith("incomplete")).sort((a, b) => rank(b) - rank(a) || b.created - a.created)[0] ?? null;
}

const at = (seconds: number | null | undefined): Date | null => (typeof seconds === "number" ? new Date(seconds * 1000) : null);
/** A subscription as business.apply_subscription takes it, from `status` on. */
export function describe(s: Subscription) {
  const item = s.items.data[0];
  const plan = item?.price.metadata.puls_plan;
  if (!item || !isPlan(plan)) throw new Error(`Stripe subscription ${s.id} has no plan of ours; its price needs puls_plan in its metadata`);
  const reason = s.cancellation_details?.reason;
  return {
    status: s.status,
    plan,
    yearly: item.price.recurring?.interval === "year",
    amount: item.price.unit_amount,
    periodEnd: at(item.current_period_end),
    cancelAt: at(s.cancel_at ?? (s.cancel_at_period_end ? item.current_period_end : null)),
    endedAt: at(s.ended_at ?? s.canceled_at),
    failed: s.status === "canceled" ? reason === "payment_failed" || reason === "payment_disputed" : !["active", "trialing"].includes(s.status),
  };
}

const subscriptionsOf = async (config: StripeConfig, customer: string) =>
  (await stripe<List<Subscription>>(config, "GET", "/v1/subscriptions", { customer, status: "all", limit: 100 })).data;

/** Asks Stripe about a customer and stores the answer. True when they have a subscription that is not over. */
export async function syncCustomer(customer: string, config: StripeConfig = requireStripe()): Promise<boolean> {
  const readAt = new Date();
  const all = await subscriptionsOf(config, customer);
  const running = all.filter((s) => !OVER.includes(s.status));
  if (running.length > 1) console.error(`[puls-web] ${customer} has ${running.length} running subscriptions in Stripe; cancel and refund all but one`);
  const s = currentSubscription(all);
  if (!s) return false;
  const d = describe(s);
  await query("SELECT business.apply_subscription($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)", [customer, readAt, s.id, d.status, d.plan, d.yearly, d.amount, d.periodEnd, d.cancelAt, d.endedAt, d.failed]);
  return running.length > 0;
}

/** The customer an event is about, or null for one that needs nothing. */
export function customerOf(event: unknown): string | null {
  const { type, data } = (event ?? {}) as { type?: unknown; data?: { object?: { customer?: unknown } } };
  const customer = data?.object?.customer;
  return typeof type === "string" && /^(customer\.subscription\.|invoice\.|checkout\.session\.)/.test(type) && typeof customer === "string" && /^cus_[A-Za-z0-9_]{1,80}$/.test(customer) ? customer : null;
}

/** The daily check, and the end of subscriptions whose business was deleted. */
export async function checkBilling(): Promise<void> {
  const config = stripeConfig();
  if (!config) return;
  for (const { customer_id: customer, gone } of await query<{ customer_id: string; gone: boolean }>("SELECT * FROM business.due_billing($1)", [config.live])) {
    try {
      if (!gone) {
        await syncCustomer(customer, config);
        continue;
      }
      for (const s of await subscriptionsOf(config, customer)) {
        if (!["canceled", "incomplete_expired"].includes(s.status)) await stripe(config, "DELETE", `/v1/subscriptions/${s.id}`);
      }
      await query("SELECT business.forget_customer($1)", [customer]);
    } catch (e) {
      console.error("[puls-web] checking a Stripe customer failed:", e instanceof Error ? e.message : e);
    }
  }
}

// ── the owner's side ───────────────────────────────────────────────────────

/** The business's Stripe customer; only its owner, and only of a business that pays. */
async function myCustomer(session: Buffer, live: boolean, create: string | null = null): Promise<string | null> {
  const [row] = await query<{ customer: string | null }>("SELECT business.my_customer($1, $2, $3) AS customer", [session, live, create]).catch((e: unknown) => {
    if ((e as { code?: string }).code === "42501") throw new InvalidInput("Only the owner of the business can do that.");
    throw e;
  });
  return row.customer;
}

/** Stores where things stand, after someone came back from Stripe's pages. True when a plan is running. */
export async function refreshBilling(staff: Staff): Promise<boolean> {
  const config = stripeConfig();
  const customer = config && (await myCustomer(staff.session.id, config.live));
  return config !== null && customer !== null && syncCustomer(customer, config);
}

/** Stripe's payment page for a plan. */
export async function startCheckout({ session, org }: Staff, plan: Plan, yearly: boolean): Promise<string> {
  const config = requireStripe();
  if (!isReady(org)) throw new InvalidInput("Finish the agreement first.");
  let customer = await myCustomer(session.id, config.live);
  if (!customer) {
    const made = await stripe<{ id: string }>(config, "POST", "/v1/customers", { name: org.name, email: org.contactEmail, metadata: { puls_org: org.id } });
    // The stored one, should two requests have made one each.
    customer = (await myCustomer(session.id, config.live, made.id))!;
  }
  // Never two subscriptions: not beside a running one, and not from a payment page left open elsewhere.
  if (await syncCustomer(customer, config)) throw new InvalidInput("You already have a plan. Reload the page to change it.");
  const open = await stripe<List<{ id: string }>>(config, "GET", "/v1/checkout/sessions", { customer, status: "open", limit: 100 });
  for (const { id } of open.data) await stripe(config, "POST", `/v1/checkout/sessions/${id}/expire`);

  const key = lookupKey(plan, yearly);
  const [price] = (await stripe<List<Price>>(config, "GET", "/v1/prices", { lookup_keys: [key], active: true })).data;
  // Nobody pays another price than the one on the page.
  if (price?.unit_amount !== (yearly ? perYear(plan) : PLANS[plan].monthly) * 100 || price.currency !== "usd") {
    throw new Error(`the Stripe price ${key} is missing or differs from plans.ts; run scripts/stripe-setup.mjs`);
  }
  const page = `${requireBusiness().base}${PLAN_PAGE}`;
  const checkout = await stripe<{ url: string }>(config, "POST", "/v1/checkout/sessions", {
    mode: "subscription",
    customer,
    line_items: [{ price: price.id, quantity: 1 }],
    client_reference_id: org.id,
    subscription_data: { metadata: { puls_org: org.id } },
    billing_address_collection: "required",
    tax_id_collection: { enabled: true },
    // An account can have this on for everything it sells; then Stripe is the seller, not us (docs/business.md, "Payments").
    managed_payments: { enabled: false },
    customer_update: { name: "auto", address: "auto" },
    success_url: `${page}?from=checkout`,
    cancel_url: page,
  });
  return checkout.url;
}

/** Stripe's pages for a running plan: a bigger or smaller one, or the card, invoices and cancelling. */
export async function openPortal({ session, org }: Staff, change: boolean): Promise<string> {
  const config = requireStripe();
  const customer = await myCustomer(session.id, config.live);
  if (!customer) throw new InvalidInput("There is no payment to manage yet.");
  const settings = (await stripe<List<{ id: string; metadata: Record<string, string> | null }>>(config, "GET", "/v1/billing_portal/configurations", { active: true, limit: 100 })).data.find((c) => c.metadata?.puls === PORTAL_MARK);
  if (!settings) throw new Error("Stripe has no customer portal settings of ours; run scripts/stripe-setup.mjs");
  const flow: { [key: string]: Param } | undefined = change && org.subscription ? { type: "subscription_update", subscription_update: { subscription: org.subscription.id } } : undefined;
  const portal = await stripe<{ url: string }>(config, "POST", "/v1/billing_portal/sessions", {
    customer, configuration: settings.id, return_url: `${requireBusiness().base}${PLAN_PAGE}?from=stripe`, flow_data: flow,
  });
  return portal.url;
}

/** What the plan page shows. */
export type BillingState = "free" | "choose" | "running" | "failed" | "ending" | "ended";
export function billingState(org: Pick<Org, "billing" | "subscription" | "endsAt">): BillingState {
  if (org.billing === "free") return hasEnded(org) ? "ended" : org.endsAt === null ? "free" : "ending";
  const s = org.subscription;
  // A failed payment can be put right as long as Stripe keeps the subscription, also after the plan ended here.
  if (s && s.status !== "canceled") return s.failed ? "failed" : org.endsAt === null ? "running" : "ending";
  return hasEnded(org) ? "ended" : "choose";
}
