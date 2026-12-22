import type { NextRequest } from "next/server";

import { collectionJson, listCollections } from "@/lib/business/collections";
import { answer, json, withKey } from "@/lib/business/http";

export const dynamic = "force-dynamic";

export const GET = (request: NextRequest) =>
  answer(request, () => withKey(request, async (q) => json({ collections: (await listCollections(q)).map(collectionJson) })));
