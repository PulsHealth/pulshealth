import { NextResponse, type NextRequest } from "next/server";

import { lookup } from "@/lib/business/db";
import { answer } from "@/lib/business/http";
import { Refusal } from "@/lib/business/phone";
import { isUuid } from "@/lib/uuid";

// A business's logo, as every invitation shows it.
export const dynamic = "force-dynamic";

export const GET = (request: NextRequest, { params }: { params: Promise<{ org: string }> }) =>
  answer(request, async () => {
    const { org } = await params;
    const [row] = isUuid(org) ? await lookup<{ logo: Buffer; logo_type: string }>("SELECT * FROM find_logo($1)", [org]) : [];
    if (!row) throw new Refusal(404, "no_logo", "No logo.");
    return new NextResponse(new Uint8Array(row.logo), {
      headers: { "Content-Type": row.logo_type, "Cache-Control": "public, max-age=300", "Content-Security-Policy": "default-src 'none'" },
    });
  });
