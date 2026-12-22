import type { NextRequest } from "next/server";

import { answer, bearer, json, readJson } from "@/lib/business/http";
import { checkIn, readConnection } from "@/lib/business/phone";

// A joined iPhone: GET its connection, POST a check-in.
export const dynamic = "force-dynamic";

export const GET = (request: NextRequest) => answer(request, async () => json(await readConnection(bearer(request))));
export const POST = (request: NextRequest) => answer(request, async () => json(await checkIn(bearer(request), await readJson(request))));
