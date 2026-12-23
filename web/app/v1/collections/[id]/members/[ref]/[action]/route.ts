import type { NextRequest } from "next/server";

import { answer, json, requireCollection, withKey } from "@/lib/business/http";
import { changeMember, memberByRef, memberJson } from "@/lib/business/members";
import { Refusal } from "@/lib/business/phone";

// Approve, pause, resume or remove one person.
export const dynamic = "force-dynamic";

export const POST = (request: NextRequest, { params }: { params: Promise<{ id: string; ref: string; action: string }> }) =>
  answer(request, () =>
    withKey(request, async (q, org) => {
      const { id, ref, action } = await params;
      if (action !== "approve" && action !== "pause" && action !== "resume" && action !== "remove") throw new Refusal(404, "no_action", "Use approve, pause, resume or remove.");
      const c = await requireCollection(q, id);
      const m = await memberByRef(q, c.id, ref);
      if (!m) throw new Refusal(404, "no_member", "Nobody with that ID has joined.");
      await changeMember(q, org.id, m.id, action, "business");
      return json(memberJson((await memberByRef(q, c.id, m.publicId))!));
    }),
  );
