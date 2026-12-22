import type { NextRequest } from "next/server";

import { cleanLabel, cleanRef, createInvites, inviteJson, listInvites } from "@/lib/business/collections";
import { InvalidInput } from "@/lib/business/definition";
import { answer, json, readJson, requireCollection, withKey } from "@/lib/business/http";

// Personal links: list them, or make one when somebody signs up in your app.
export const dynamic = "force-dynamic";
type Context = { params: Promise<{ id: string }> };

export const GET = (request: NextRequest, { params }: Context) =>
  answer(request, () =>
    withKey(request, async (q) => {
      const c = await requireCollection(q, (await params).id);
      const raw = request.nextUrl.searchParams.get("offset") ?? "0";
      if (!/^\d{1,7}$/.test(raw)) throw new InvalidInput("offset must be a whole number.");
      const offset = Number(raw);
      const { invites, total } = await listInvites(q, c.id, "personal", 100, offset);
      return json({ total, invites: invites.map(inviteJson), next: offset + 100 < total ? offset + 100 : null });
    }),
  );

export const POST = (request: NextRequest, { params }: Context) =>
  answer(request, () =>
    withKey(request, async (q, org) => {
      const c = await requireCollection(q, (await params).id);
      const body = (await readJson(request)) as Record<string, unknown> | null;
      if (!body || typeof body !== "object") throw new InvalidInput("Send a JSON object.");
      const { ref, label } = body;
      if ((ref != null && typeof ref !== "string") || (label != null && typeof label !== "string")) throw new InvalidInput("ref and label must be text.");
      const [invite] = await createInvites(q, org, c, [{ ref: cleanRef(ref as string | undefined), label: cleanLabel((label as string | undefined) ?? "") }]);
      return json(inviteJson(invite), 201);
    }),
  );
