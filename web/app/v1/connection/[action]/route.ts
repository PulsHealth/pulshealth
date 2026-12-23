import type { NextRequest } from "next/server";

import { answer, bearer, json, readJson } from "@/lib/business/http";
import { answerRequest, changeOwn, changeSelection, readInbox, Refusal } from "@/lib/business/phone";

// What the person does in the app: pause, resume, leave, turn an optional item
// off or on, or answer a request for more. And, read, what the business sent.
export const dynamic = "force-dynamic";

export const GET = (request: NextRequest, { params }: { params: Promise<{ action: string }> }) =>
  answer(request, async () => {
    if ((await params).action !== "inbox") throw new Refusal(404, "no_action", "Only the inbox can be read.");
    return json(await readInbox(bearer(request)));
  });

export const POST = (request: NextRequest, { params }: { params: Promise<{ action: string }> }) =>
  answer(request, async () => {
    const { action } = await params;
    if (action === "selection") return json(await changeSelection(bearer(request), await readJson(request)));
    if (action === "request") return json(await answerRequest(bearer(request), await readJson(request)));
    if (action !== "pause" && action !== "resume" && action !== "leave") throw new Refusal(404, "no_action", "Use pause, resume, leave, selection or request.");
    return json(await changeOwn(bearer(request), action));
  });
