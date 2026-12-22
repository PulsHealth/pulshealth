import type { NextRequest } from "next/server";

import { revokeInvite } from "@/lib/business/collections";
import { answer, json, requireCollection, withKey } from "@/lib/business/http";
import { Refusal } from "@/lib/business/phone";
import { isUuid } from "@/lib/uuid";

// Turns one link off. Somebody who already joined with it stays.
export const dynamic = "force-dynamic";

export const DELETE = (request: NextRequest, { params }: { params: Promise<{ id: string; invite: string }> }) =>
  answer(request, () =>
    withKey(request, async (q) => {
      const { id, invite } = await params;
      const c = await requireCollection(q, id);
      if (!isUuid(invite)) throw new Refusal(404, "no_invite", "No link with that id.");
      await revokeInvite(q, c.id, invite);
      return json({ ok: true });
    }),
  );
