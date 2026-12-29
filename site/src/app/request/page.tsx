import type { Metadata } from "next";

import { RequestPage } from "@/components/request-page";

/**
 * Where a request for a file leads: `/request/#data=…` (`docs/requests.md`).
 * Like `/setup/` it is for one reader, so it is left out of search and the
 * sitemap, and it is not measured (`isUnmeasuredPage`).
 */
export const metadata: Metadata = {
  title: "Open a Health Data Request in PulsHealth",
  description: "Opens a link that asks PulsHealth on your iPhone to make a file of some Health data, for you to send.",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
  alternates: { canonical: "/request/" },
  // What Messages shows. The same for every link: what follows the # is not sent.
  openGraph: { siteName: "PulsHealth", title: "Health data request", description: "Open in PulsHealth", images: [{ url: "/og-health-data-request.png", width: 1200, height: 630, alt: "PulsHealth. Health data request" }] },
  twitter: { card: "summary_large_image", title: "Health data request", images: ["/og-health-data-request.png"] },
};

export default function Page() {
  return <RequestPage />;
}
