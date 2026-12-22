import type { NextRequest } from "next/server";

import { lookup } from "@/lib/business/db";
import { answer, json, readJson } from "@/lib/business/http";
import { join, readInvitation } from "@/lib/business/phone";
import { sha256 } from "@/lib/business/tokens";
import { noticePeople } from "@/lib/business/worker";

// An invitation, for the iPhone app: read it, then join it.
export const dynamic = "force-dynamic";
type Context = { params: Promise<{ code: string }> };

export const GET = (request: NextRequest, { params }: Context) => answer(request, async () => json(await readInvitation((await params).code)));

export const POST = (request: NextRequest, { params }: Context) =>
  answer(request, async () => {
    const joined = await join((await params).code, await readJson(request));
    // Not awaited: an email to the business must not hold up the phone.
    void lookup<{ org_id: string }>("SELECT org_id FROM find_member($1)", [sha256(joined.memberToken)])
      .then(([m]) => noticePeople(m.org_id))
      .catch(() => {});
    return json(joined, 201);
  });
