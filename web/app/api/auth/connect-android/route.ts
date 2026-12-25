import type { NextRequest } from "next/server";

import { connectFromForm } from "@/lib/accounts/connect";

export const dynamic = "force-dynamic";

export function POST(request: NextRequest) {
  return connectFromForm(request, "android");
}
