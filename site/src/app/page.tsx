import type { Metadata } from "next";
import { AppStoreBadge } from "@/components/app-store-badge";
import { HomePage } from "@/components/home-page";
import { en } from "@/lib/locales/en";
import { LANGUAGE_ALTERNATES } from "@/lib/locales/list";
import { appJsonLd } from "@/lib/product-schema";

export const metadata: Metadata = {
  alternates: {
    canonical: "/",
    languages: LANGUAGE_ALTERNATES,
    types: { "application/rss+xml": [{ url: "/feed.xml", title: "PulsHealth blog" }] },
  },
  openGraph: {
    title: "Export and sync your health data",
    description: "Sync, export, and control your Apple Health data with PulsHealth.",
    images: [{ url: "/og-pulshealth-navy.png", width: 1200, height: 630, alt: "PulsHealth logo. Export and sync your health data" }],
  },
  twitter: {
    card: "summary_large_image",
    title: "Export and sync your health data",
    description: "Sync, export, and control your Apple Health data with PulsHealth.",
    images: ["/og-pulshealth-navy.png"],
  },
};

// The words are in src/lib/locales/en.ts, the sections in src/components/home-page.tsx.
export default function Page() {
  return (
    <>
      <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: JSON.stringify(appJsonLd) }} />
      <HomePage text={en} language="en" appStore={(placement) => <AppStoreBadge placement={placement} className="[&_img]:h-12" />} />
    </>
  );
}
