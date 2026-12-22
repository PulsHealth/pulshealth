import type { NextRequest } from "next/server";

import { InvalidInput } from "@/lib/business/definition";
import { answer, json, requireCollection, withKey } from "@/lib/business/http";
import { listMembers, memberJson } from "@/lib/business/members";
import { STATUSES, type Status } from "@/lib/business/status";

// Everyone in a collection, and how their connection is doing.
export const dynamic = "force-dynamic";

const whole = (value: string | null, fallback: number, max: number, name: string): number => {
  if (value === null) return fallback;
  if (!/^\d{1,9}$/.test(value) || Number(value) > max) throw new InvalidInput(`${name} must be a whole number up to ${max}.`);
  return Number(value);
};

export const GET = (request: NextRequest, { params }: { params: Promise<{ id: string }> }) =>
  answer(request, () =>
    withKey(request, async (q) => {
      const c = await requireCollection(q, (await params).id);
      const search = request.nextUrl.searchParams;
      const status = search.get("status");
      if (status !== null && !(STATUSES as readonly string[]).includes(status)) throw new InvalidInput(`status must be one of ${STATUSES.join(", ")}.`);
      const limit = Math.max(1, whole(search.get("limit"), 100, 500, "limit"));
      const offset = whole(search.get("offset"), 0, 1_000_000, "offset");
      const page = await listMembers(q, c.id, { status: (status as Status | null) ?? undefined, limit, offset });
      return json({ total: page.total, members: page.members.map(memberJson), next: offset + limit < page.total ? offset + limit : null });
    }),
  );
