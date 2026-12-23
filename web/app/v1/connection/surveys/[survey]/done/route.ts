import type { NextRequest } from "next/server";

import { answer, bearer, json, readJson } from "@/lib/business/http";
import { surveyDone } from "@/lib/business/phone";

// This person answered. What they answered went to the business's own server.
export const dynamic = "force-dynamic";

export const POST = (request: NextRequest, { params }: { params: Promise<{ survey: string }> }) =>
  answer(request, async () => json(await surveyDone(bearer(request), (await params).survey, await readJson(request))));
