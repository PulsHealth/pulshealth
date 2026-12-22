import type { NextRequest } from "next/server";

import { answer, json, requireCollection, withKey } from "@/lib/business/http";
import { memberByRef, memberJson } from "@/lib/business/members";
import { Refusal } from "@/lib/business/phone";

// One person, by your ID for them or ours.
export const dynamic = "force-dynamic";

export const GET = (request: NextRequest, { params }: { params: Promise<{ id: string; ref: string }> }) =>
  answer(request, () =>
    withKey(request, async (q) => {
      const { id, ref } = await params;
      const m = await memberByRef(q, (await requireCollection(q, id)).id, ref);
      if (!m) throw new Refusal(404, "no_member", "Nobody with that ID has joined.");
      return json(memberJson(m));
    }),
  );
