import type { Metadata } from "next";
import { notFound } from "next/navigation";

import { RequestInvitation } from "@/components/RequestInvitation";
import { UUID } from "@/lib/collections/model";
import { viewerMode } from "@/lib/mode";
import { requestPreview } from "@/lib/requestPreview";

export const dynamic = "force-dynamic";

/** The same for every request: the code that opens one follows the `#`, which never reaches the server. */
export function generateMetadata(): Metadata {
  return requestPreview("Health data request");
}

export default async function InvitationPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  if (viewerMode() !== "accounts" || !UUID.test(id)) notFound();
  return <RequestInvitation id={id} />;
}
