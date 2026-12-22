import type { Metadata } from "next";
import Link from "next/link";

import { LinkBuilder } from "@/components/link-builder";
import { getCatalogByGroup } from "@/lib/catalog";
import { linkType } from "@/lib/link-builder";

/**
 * Makes setup links and one-time links (`docs/setup-links.md`). A token is
 * typed here, so the page works in the browser alone, is not measured
 * (`isUnmeasuredPage`) and stays out of search.
 */
export const metadata: Metadata = {
  title: "Build a Link",
  description: "Make a link that asks people to send Health data from their iPhone to your server, once or ongoing.",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
  alternates: { canonical: "/link-builder/" },
};

export default function LinkBuilderPage() {
  const groups = getCatalogByGroup().map(({ group, types }) => ({ label: group.label, types: types.map(linkType) }));
  return (
    <main className="container mx-auto max-w-2xl flex-1 px-5 py-10 md:py-16">
      <h1 className="text-3xl font-semibold tracking-tight text-balance md:text-4xl">Build a link</h1>
      <p className="mt-3 text-lg leading-relaxed text-muted-foreground text-pretty">
        Send someone a link that asks for the Health data you need. It goes from their iPhone straight to your server. The
        link is made in your browser: nothing you enter here is sent or saved.
      </p>
      <LinkBuilder groups={groups} />
      <p className="mt-10 border-t pt-6 text-sm text-muted-foreground">
        Your server needs to speak the PulsHealth sync protocol. See{" "}
        <Link href="/docs/setup-links/" className="text-brand underline-offset-4 hover:underline">
          how these links work
        </Link>{" "}
        for what it receives and what people see.
      </p>
    </main>
  );
}
