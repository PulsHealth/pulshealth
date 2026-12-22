import type { NextRequest } from "next/server";

import { answer, bearer, json } from "@/lib/business/http";
import { changeOwn, Refusal } from "@/lib/business/phone";

// What the person does in the app: pause, resume or leave.
export const dynamic = "force-dynamic";

export const POST = (request: NextRequest, { params }: { params: Promise<{ action: string }> }) =>
  answer(request, async () => {
    const { action } = await params;
    if (action !== "pause" && action !== "resume" && action !== "leave") throw new Refusal(404, "no_action", "Use pause, resume or leave.");
    return json(await changeOwn(bearer(request), action));
  });
