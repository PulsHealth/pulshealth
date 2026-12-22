import { NextResponse, type NextRequest } from "next/server";

import { field, readForm, requestIp, seeOther } from "@/lib/accounts/http";
import { signupRequests, takeAll } from "@/lib/accounts/ratelimit";
import { normalizeEmail } from "@/lib/accounts/store";
import { businessConfig } from "@/lib/business/config";
import { sendContact } from "@/lib/business/mail";

// The contact form. The message goes to the operator by email and is stored
// nowhere here. It mails nobody else: the address typed is only the reply-to.
export const dynamic = "force-dynamic";

export async function POST(request: NextRequest) {
  if (!businessConfig()) return new NextResponse("Not found\n", { status: 404 });
  const form = await readForm(request);
  const done = seeOther("/business/contact?sent=1");
  if (field(form, "website")) return done;
  const email = normalizeEmail(field(form, "email"));
  const message = field(form, "message").trim().slice(0, 4000);
  if (!email) return seeOther("/business/contact?error=email");
  if (!message) return seeOther("/business/contact?error=missing");
  if (!takeAll(signupRequests, [`contact:${requestIp(request)}`]).allowed) return seeOther("/business/contact?error=throttled");
  return (await sendContact({ email, message })) ? done : seeOther("/business/contact?error=unavailable");
}
