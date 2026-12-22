import type { NextRequest } from "next/server";

import { answer, bearer, json, readJson } from "@/lib/business/http";
import { changeOwn, changeSelection, Refusal } from "@/lib/business/phone";

// What the person does in the app: pause, resume, leave, or turn an optional item off or on.
export const dynamic = "force-dynamic";

export const POST = (request: NextRequest, { params }: { params: Promise<{ action: string }> }) =>
  answer(request, async () => {
    const { action } = await params;
    if (action === "selection") return json(await changeSelection(bearer(request), await readJson(request)));
    if (action !== "pause" && action !== "resume" && action !== "leave") throw new Refusal(404, "no_action", "Use pause, resume, leave or selection.");
    return json(await changeOwn(bearer(request), action));
  });
