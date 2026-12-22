import type { NextRequest } from "next/server";

import { answer, json } from "@/lib/business/http";
import { markOpened } from "@/lib/business/phone";

// The invitation's page or the app reports that a person opened the link. A
// message app fetching a preview runs no script, so it does not count.
export const dynamic = "force-dynamic";

export const POST = (request: NextRequest, { params }: { params: Promise<{ code: string }> }) =>
  answer(request, async () => {
    await markOpened((await params).code);
    return json({ ok: true });
  });
