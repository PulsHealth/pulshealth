import type { Metadata } from "next";

import { SetupLinkPanel } from "@/components/setup-link-panel";

/**
 * Where a setup link leads: `/setup/#url=…&token=…` (`src/lib/setup-link.ts`).
 * It is for one reader, the person who was sent the link, so it is left out of
 * search and the sitemap, and it is not measured (`isUnmeasuredPage`).
 */
export const metadata: Metadata = {
  title: "Open a Setup Link in PulsHealth",
  description: "Opens a link that connects PulsHealth on your iPhone to a server and lists the Health data it asks for.",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
  alternates: { canonical: "/setup/" },
};

export default function SetupPage() {
  return (
    <main className="container mx-auto flex max-w-xl flex-1 flex-col px-5 py-10 md:py-16">
      <SetupLinkPanel kind="setup" />
      <noscript>
        <p className="text-muted-foreground">
          This page reads the link in your browser and never sends it anywhere, so it needs JavaScript. Turn it on and
          reload the page.
        </p>
      </noscript>
    </main>
  );
}
