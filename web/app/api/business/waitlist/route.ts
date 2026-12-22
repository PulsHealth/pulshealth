import { NextResponse, type NextRequest } from "next/server";

import { field, readForm, requestIp, seeOther } from "@/lib/accounts/http";
import { signupRequests, takeAll } from "@/lib/accounts/ratelimit";
import { normalizeEmail } from "@/lib/accounts/store";
import { joinWaitlist, PEOPLE_LABELS, type People } from "@/lib/business/admin";
import { businessConfig } from "@/lib/business/config";
import { notifyWaitlist } from "@/lib/business/mail";

// The business waitlist form. It stores a request and tells the operator;
// nothing exists for the business until an administrator approves it, and the
// answer is the same whether or not the address is already on the list.
export const dynamic = "force-dynamic";

export async function POST(request: NextRequest) {
  if (!businessConfig()) return new NextResponse("Not found\n", { status: 404 });
  const form = await readForm(request);
  const done = seeOther("/business/waitlist?joined=1");
  if (field(form, "website")) return done;
  const email = normalizeEmail(field(form, "email"));
  const name = field(form, "name").replace(/[\u0000-\u001f\u007f]+/g, " ").trim().slice(0, 80);
  const people = field(form, "people");
  const note = field(form, "note").trim().slice(0, 2000);
  if (!email) return seeOther("/business/waitlist?error=email");
  if (!name || !Object.hasOwn(PEOPLE_LABELS, people)) return seeOther("/business/waitlist?error=missing");
  if (!takeAll(signupRequests, [`business:${requestIp(request)}`]).allowed) return seeOther("/business/waitlist?error=throttled");
  try {
    const entry = { email, name, people: people as People, note };
    if ((await joinWaitlist(entry)) === "created") void notifyWaitlist(entry).catch(() => {});
    return done;
  } catch (e) {
    console.error("[puls-web] business waitlist failed:", e instanceof Error ? e.message : e);
    return seeOther("/business/waitlist?error=unavailable");
  }
}
