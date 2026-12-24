import type { Metadata } from "next";

import card from "@/assets/health-data-request.png";
import { publicBase } from "@/lib/accounts/mail";

/**
 * How a request's link looks in Messages. Previews are seen by whoever glances
 * at the phone, so they never name a person or a type of data.
 */
export function requestPreview(title: string): Metadata {
  const base = publicBase();
  // A preview needs the image's whole address. Without WEB_PUBLIC_URL there is none.
  const images = base ? [{ url: card.src, width: card.width, height: card.height, alt: "PulsHealth. Health data request" }] : undefined;
  return {
    ...(base && { metadataBase: new URL(base) }),
    title,
    description: "Open in PulsHealth",
    openGraph: { siteName: "PulsHealth", title, description: "Open in PulsHealth", images },
    twitter: { card: "summary_large_image", title, images },
  };
}
