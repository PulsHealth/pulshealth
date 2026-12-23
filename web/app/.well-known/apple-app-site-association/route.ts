import { NextResponse } from "next/server";

import { appLinks } from "@/lib/business/config";

// Tells iOS which links open in an app that is installed.
export const dynamic = "force-dynamic";

export function GET() {
  const details = appLinks();
  if (!details.length) return NextResponse.json({ error: "not_found" }, { status: 404 });
  return NextResponse.json({ applinks: { details } });
}
