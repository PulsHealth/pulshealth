import { NextResponse, type NextRequest } from "next/server";

import { requestSession, refuseDemo, seeOther } from "@/lib/accounts/http";
import { findCollection, hasEnded, readOrg } from "@/lib/business/collections";
import { businessConfig } from "@/lib/business/config";
import { inOrg } from "@/lib/business/db";
import { FILTERS, listMembers, type Member } from "@/lib/business/members";
import { orgForSession } from "@/lib/business/staff";
import { STATUS_LABELS } from "@/lib/business/status";

// "Export list": the people in one collection as CSV.
export const dynamic = "force-dynamic";

// A name is typed by whoever joined. A cell that starts like a formula gets a
// quote in front, or a spreadsheet would run it.
const cell = (value: string | number | null): string => {
  const text = value === null ? "" : String(value);
  return `"${(/^[=+\-@\t\r]/.test(text) ? `'${text}` : text).replace(/"/g, '""')}"`;
};
const time = (t: number | null) => (t === null ? "" : new Date(t).toISOString());
const line = (m: Member) =>
  [m.name, m.email, m.ref, STATUS_LABELS[m.status], time(m.joinedAt), time(m.lastCheckInAt), time(m.lastSentAt), `${m.types.filter((t) => t.access === "ok").length} of ${m.types.length}`, m.weekRecords, m.covered ? "yes" : "no", m.personId]
    .map(cell).join(",");

export async function GET(request: NextRequest) {
  const missing = new NextResponse("Not found\n", { status: 404 });
  if (!businessConfig()) return missing;
  const session = await requestSession(request);
  if (!session) return seeOther("/login?next=%2Fbusiness");
  const demo = refuseDemo(session);
  if (demo) return demo;
  const staff = await orgForSession(session);
  if (!staff) return missing;
  const rows = await inOrg(staff.orgId, async (q) => {
    const org = await readOrg(q);
    const c = await findCollection(q, request.nextUrl.searchParams.get("c") ?? "");
    if (!org || hasEnded(org) || !c) return null;
    const lines: string[] = [];
    for (const filter of [FILTERS[0], "asked", "gone"] as const) {
      for (let offset = 0; ; offset += 1000) {
        const page = await listMembers(q, c.id, { filter, limit: 1000, offset });
        lines.push(...page.members.map(line));
        if (offset + 1000 >= page.total) break;
      }
    }
    return lines;
  });
  if (!rows) return missing;
  const head = ["Name", "Email", "Your ID", "Status", "Joined", "Last check-in", "Last sent", "Data types arriving", "Records this week", "Covered", "X-User-ID"].map(cell).join(",");
  return new NextResponse(`\uFEFF${[head, ...rows].join("\r\n")}\r\n`, {
    headers: { "Content-Type": "text/csv; charset=utf-8", "Content-Disposition": 'attachment; filename="people.csv"', "Cache-Control": "no-store" },
  });
}
