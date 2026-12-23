import type { NextRequest } from "next/server";

import { answer, json } from "@/lib/business/http";
import { openPlaces } from "@/lib/business/open";

// Who anyone can join, for PulsHealth Share's first screen. No token, and nothing about who asks.
export const dynamic = "force-dynamic";

export const GET = (request: NextRequest) => answer(request, async () => json({ open: await openPlaces() }, 200, { "Cache-Control": "public, max-age=60" }));
