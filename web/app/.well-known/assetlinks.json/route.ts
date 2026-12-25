import { NextResponse } from "next/server";

import { assetLinks } from "@/lib/business/config";

// Tells Android that PulsHealth may open this address's links.
export const dynamic = "force-dynamic";

export function GET() {
  const links = assetLinks();
  return links ? NextResponse.json(links) : NextResponse.json({ error: "not_found" }, { status: 404 });
}
