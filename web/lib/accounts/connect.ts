import type { NextRequest } from "next/server";

import { accountsOnly, field, readForm, requestSession, seeOther } from "./http";
import { PHONES, type Phone } from "./phones";
import type { Session } from "./session";
import { issueDeviceToken, pairingLink } from "./signups";
import { errorMessage } from "./messages";

export type ConnectionResult = { ok: true; link: string } | { ok: false; code: string; error: string };

/** Both the account page and the app handoff use the same pairing rules. */
export async function connectPhone(account: Session | null, name: string): Promise<ConnectionResult> {
  if (!account) return { ok: false, code: "session", error: "Sign in again, then try once more." };
  if (account.demo) return { ok: false, code: "demo", error: errorMessage("demo")! };
  let url: string;
  try {
    const parsed = new URL(process.env.WEB_INGEST_URL?.trim() ?? "");
    if (parsed.protocol !== "https:" || parsed.username || parsed.password || parsed.search || parsed.hash) throw new Error("invalid");
    url = parsed.toString().replace(/\/+$/, "");
  } catch {
    return { ok: false, code: "sync_address", error: "The operator has not set this viewer's sync address (WEB_INGEST_URL), so there is nothing to connect to yet." };
  }
  try {
    const { token } = await issueDeviceToken(account.id, name.trim().slice(0, 100) || "iPhone");
    return { ok: true, link: pairingLink(url, token, account.userId) };
  } catch (e) {
    const code = (e as { code?: string }).code;
    if (code === "54000") return { ok: false, code: "devices", error: errorMessage("devices")! };
    // Never log a database error's message: it may include credential fields.
    console.error("[puls-web] connect failed", { code: code ?? "unknown" });
    return { ok: false, code: "failed", error: "That did not work. Try again in a moment." };
  }
}

/**
 * The connect page's form POST, never a GET: mint exactly for the live session's
 * own user, then hand the ordinary pairing link to the app that opened the page.
 */
export async function connectFromForm(request: NextRequest, phone: Phone): Promise<Response> {
  const off = accountsOnly();
  if (off) return off;
  const { page } = PHONES[phone];
  const session = await requestSession(request);
  if (!session) return seeOther(`/login?next=${encodeURIComponent(page)}`);
  if (session.demo) return seeOther(`${page}?error=demo`);
  const state = await connectPhone(session, field(await readForm(request), "name") || PHONES[phone].name);
  if (!state.ok) return seeOther(`${page}?error=${state.code}`);
  return seeOther(state.link);
}
