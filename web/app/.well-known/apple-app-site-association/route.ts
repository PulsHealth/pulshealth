import { NextResponse } from "next/server";

import { businessConfig, shareAppId } from "@/lib/business/config";

// Tells iOS that invitation and help links open in PulsHealth Share.
export const dynamic = "force-dynamic";

export function GET() {
  const id = businessConfig() && shareAppId();
  if (!id) return NextResponse.json({ error: "not_found" }, { status: 404 });
  return NextResponse.json({ applinks: { details: [{ appIDs: [id], components: [{ "/": "/join/*" }, { "/": "/fix/*" }] }] } });
}
