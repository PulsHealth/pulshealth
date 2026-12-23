// Stripe's API over HTTPS, with no library: the viewer makes a handful of calls
// (billing.ts, scripts/stripe-setup.mjs). Card details never reach this server:
// people type them on Stripe's own pages. Server-only.
//
//   WEB_STRIPE_KEY             a secret or restricted key; sk_test_… is test mode
//   WEB_STRIPE_WEBHOOK_SECRET  whsec_…, which signs the events Stripe sends
//
// Imports only types, so that scripts can load this file as it is.

import { createHmac, timingSafeEqual } from "node:crypto";

import type { Env } from "../mode";

/**
 * Real payments. Off in code on purpose, so that a live key alone cannot charge
 * anyone: turn it on together with new terms (terms.ts says there is nothing to
 * pay, and who the seller is). docs/business.md, "Payments", lists the steps.
 */
export const LIVE_PAYMENTS: boolean = false;

/** Every answer has this version's shape, whatever the account's own default is. */
export const STRIPE_VERSION = "2026-09-30.endive";

export interface StripeConfig {
  key: string;
  webhookSecret: string;
  live: boolean;
  /** Development only: a stand-in for Stripe. */
  api: string;
}

const isLiveKey = (key: string): boolean => /^(sk|rk)_live_/.test(key);

/** Why payments are off although a key is set, or null. */
export function stripeProblem(env: Env = process.env, livePayments = LIVE_PAYMENTS): string | null {
  const key = env.WEB_STRIPE_KEY ?? "";
  if (!key) return null;
  if (!/^(sk|rk)_(test|live)_/.test(key)) return "WEB_STRIPE_KEY is not a Stripe secret key (sk_test_…)";
  if (isLiveKey(key) && !livePayments) return "WEB_STRIPE_KEY is a live key, and this version takes no real payments";
  if (!(env.WEB_STRIPE_WEBHOOK_SECRET ?? "").startsWith("whsec_")) return "WEB_STRIPE_WEBHOOK_SECRET is not set (whsec_…)";
  return null;
}
export function stripeConfig(env: Env = process.env, livePayments = LIVE_PAYMENTS): StripeConfig | null {
  if (!env.WEB_STRIPE_KEY || stripeProblem(env, livePayments)) return null;
  const stand = env.NODE_ENV !== "production" ? env.WEB_STRIPE_API : undefined;
  return { key: env.WEB_STRIPE_KEY, webhookSecret: env.WEB_STRIPE_WEBHOOK_SECRET!, live: isLiveKey(env.WEB_STRIPE_KEY), api: stand || "https://api.stripe.com" };
}

export type Param = string | number | boolean | null | undefined | Param[] | { [key: string]: Param };
/** Stripe's form encoding: `a[b][0][c]=…`. */
export function encodeForm(params: { [key: string]: Param }): string {
  const out: string[] = [];
  const add = (name: string, value: Param): void => {
    if (value === null || value === undefined) return;
    if (Array.isArray(value)) value.forEach((v, i) => add(`${name}[${i}]`, v));
    else if (typeof value === "object") for (const [k, v] of Object.entries(value)) add(name ? `${name}[${k}]` : k, v);
    else out.push(`${encodeURIComponent(name)}=${encodeURIComponent(String(value))}`);
  };
  add("", params);
  return out.join("&");
}

export class StripeError extends Error {
  readonly status: number;
  readonly code: string;
  constructor(status: number, code: string, requestId: string) {
    // Stripe's own message can quote what was sent, such as an email address.
    super(`Stripe answered ${status} ${code}${requestId && ` (${requestId})`}`);
    this.status = status;
    this.code = code;
  }
}

export async function stripe<T>(config: Pick<StripeConfig, "key" | "api">, method: "GET" | "POST" | "DELETE", path: string, params: { [key: string]: Param } = {}, idempotencyKey?: string): Promise<T> {
  const form = encodeForm(params);
  const response = await fetch(`${config.api}${path}${method !== "POST" && form ? `?${form}` : ""}`, {
    method,
    headers: {
      Authorization: `Bearer ${config.key}`,
      "Stripe-Version": STRIPE_VERSION,
      ...(method === "POST" && { "Content-Type": "application/x-www-form-urlencoded" }),
      ...(idempotencyKey && { "Idempotency-Key": idempotencyKey }),
    },
    body: method === "POST" ? form : undefined,
    redirect: "error",
    signal: AbortSignal.timeout(15_000),
  });
  const body = (await response.json().catch(() => null)) as (T & { error?: { code?: string; type?: string } }) | null;
  if (!response.ok || !body) throw new StripeError(response.status, body?.error?.code ?? body?.error?.type ?? "no_answer", response.headers.get("request-id") ?? "");
  return body;
}

const TOLERANCE_SECONDS = 300;
/** Whether Stripe sent exactly this body within the last five minutes (docs.stripe.com/webhooks, "Verify manually"). */
export function isSignedByStripe(secret: string, body: string, header: string | null, now = Date.now()): boolean {
  const entries = (header ?? "").split(",").map((part) => part.trim().split("=", 2));
  const time = entries.find(([k]) => k === "t")?.[1] ?? "";
  if (!/^\d{1,12}$/.test(time) || Math.abs(now / 1000 - Number(time)) > TOLERANCE_SECONDS) return false;
  const expected = createHmac("sha256", secret).update(`${time}.${body}`, "utf8").digest();
  // More than one while a secret is being replaced.
  return entries.some(([k, v]) => {
    const given = k === "v1" && /^[0-9a-f]{64}$/.test(v ?? "") ? Buffer.from(v, "hex") : null;
    return given !== null && timingSafeEqual(given, expected);
  });
}
