// The machine API under /v1/: a business's own systems, with an API key, and
// iPhones, with a member token. JSON in and out, never a cookie. Server-only.

import { NextResponse, type NextRequest } from "next/server";

import { requestIp } from "../accounts/http";
import { checkAll, failAll, FailureLimiter } from "../accounts/ratelimit";
import type { QueryFn } from "../db";
import { type Collection, findCollection, hasEnded, type Org, readOrg } from "./collections";
import { businessConfig } from "./config";
import { inOrg, lookup } from "./db";
import { InvalidInput } from "./definition";
import { Refusal } from "./phone";
import { sha256 } from "./tokens";

const MAX_BODY = 512 * 1024;
const shared = globalThis as typeof globalThis & { __pulsBusinessFailures?: FailureLimiter; __pulsBusinessCalls?: FailureLimiter };
/** Wrong keys, tokens and link codes, per address: this is what makes a short group code safe to print. */
const failures = (shared.__pulsBusinessFailures ??= new FailureLimiter(20, 10));
/** Every call, per key or phone: 20 a second for a while, 10 a second for good. */
const calls = (shared.__pulsBusinessCalls ??= new FailureLimiter(1200, 600));

export const json = (body: unknown, status = 200, headers: Record<string, string> = {}): NextResponse =>
  NextResponse.json(body, { status, headers: { "Cache-Control": "no-store", ...headers } });
const problem = (status: number, code: string, message: string, headers?: Record<string, string>) => json({ error: code, message }, status, headers);

export async function readJson(request: NextRequest): Promise<unknown> {
  const text = await request.text();
  if (text.length > MAX_BODY) throw new Refusal(413, "too_large", "That request is too large.");
  try {
    return JSON.parse(text || "{}");
  } catch {
    throw new InvalidInput("Send a JSON object.");
  }
}

/** Runs one call: 404 while the feature is off, throttled, and every refusal as `{error, message}`. */
export async function answer(request: NextRequest, handler: () => Promise<NextResponse>): Promise<NextResponse> {
  if (!businessConfig()) return problem(404, "not_found", "Not found.");
  const ipKeys = [`ip:${requestIp(request)}`];
  const credential = request.headers.get("authorization");
  // Looked up before anything is compared, so a client out of tries learns nothing.
  const gate = checkAll(failures, ipKeys);
  const budget = credential ? checkAll(calls, [`c:${sha256(credential).toString("base64url")}`]) : gate;
  const wait = Math.max(gate.allowed ? 0 : gate.retryAfterSeconds, budget.allowed ? 0 : budget.retryAfterSeconds);
  if (wait > 0) return problem(429, "too_many_requests", "Too many requests. Wait, then try again.", { "Retry-After": String(wait) });
  if (credential) failAll(calls, [`c:${sha256(credential).toString("base64url")}`]);
  try {
    return await handler();
  } catch (e) {
    if (e instanceof InvalidInput) return problem(400, "invalid", e.message);
    if (e instanceof Refusal) {
      if (e.status === 401 || e.code === "not_found" || e.code === "unknown_code") failAll(failures, ipKeys);
      return json({ error: e.code, message: e.message, ...e.extra }, e.status);
    }
    if ((e as { code?: string }).code === "23505") return problem(409, "conflict", "That was just done by another request. Try again.");
    console.error("[puls-web] business API call failed:", e instanceof Error ? e.message : e);
    return problem(503, "unavailable", "Something went wrong here. Try again in a moment.", { "Retry-After": "30" });
  }
}

export const bearer = (request: NextRequest): string => request.headers.get("authorization")?.match(/^Bearer (\S+)$/)?.[1] ?? "";

/** The business an API key belongs to; `fn` sees only its rows. */
export async function withKey<T>(request: NextRequest, fn: (q: QueryFn, org: Org) => Promise<T>): Promise<T> {
  const key = bearer(request);
  const hash = sha256(key);
  const [row] = key.startsWith("puls_live_") ? await lookup<{ org_id: string | null }>("SELECT find_key($1) AS org_id", [hash]) : [];
  if (!row?.org_id) throw new Refusal(401, "unauthorized", "Send a valid API key as Authorization: Bearer puls_live_….");
  return inOrg(row.org_id, async (q) => {
    const org = await readOrg(q);
    if (!org || hasEnded(org)) throw new Refusal(403, "ended", "This plan has ended.");
    await q("UPDATE api_keys SET last_used_at = now() WHERE key_hash = $1 AND (last_used_at IS NULL OR last_used_at < now() - interval '1 minute')", [hash]);
    return fn(q, org);
  });
}

export async function requireCollection(q: QueryFn, publicId: string): Promise<Collection> {
  const c = await findCollection(q, publicId);
  // Not `not_found`, which counts as a wrong guess: this caller has a key.
  if (!c) throw new Refusal(404, "no_collection", "You have no collection with that id.");
  return c;
}
