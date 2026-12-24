// Stripe's events about paid plans (docs/business.md, "Payments"). An event is
// only a reason to ask Stripe how things stand (lib/business/billing.ts), so
// one that is repeated, late or out of order does no harm. Anything but a 200
// makes Stripe send it again, for up to three days.

import { customerOf, syncCustomer } from "@/lib/business/billing";
import { businessConfig } from "@/lib/business/config";
import { isSignedByStripe, stripeConfig } from "@/lib/business/stripe";

export const runtime = "nodejs";
const MAX_BODY = 512 * 1024;
const answer = (status: number) => new Response(null, { status, headers: { "Cache-Control": "no-store" } });

export async function POST(request: Request): Promise<Response> {
  const config = businessConfig() && stripeConfig();
  if (!config) return answer(404);
  // Nothing is read for a caller that does not even claim to be Stripe.
  const signature = request.headers.get("stripe-signature");
  if (!signature || !request.body) return answer(400);
  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let size = 0;
  for (let part = await reader.read(); !part.done; part = await reader.read()) {
    size += part.value.length;
    if (size > MAX_BODY) {
      await reader.cancel();
      return answer(413);
    }
    chunks.push(part.value);
  }
  const body = Buffer.concat(chunks).toString("utf8");
  if (!isSignedByStripe(config.webhookSecret, body, signature)) return answer(400);
  try {
    const event: unknown = JSON.parse(body);
    const customer = (event as { livemode?: unknown }).livemode === config.live ? customerOf(event) : null;
    if (customer) await syncCustomer(customer, config);
    return answer(200);
  } catch (e) {
    console.error("[puls-web] a Stripe event was not handled:", e instanceof Error ? e.message : e);
    return answer(500);
  }
}
