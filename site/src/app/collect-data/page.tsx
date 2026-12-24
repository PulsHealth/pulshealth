import type { Metadata } from "next";
import Image from "next/image";

import { PageHero } from "@/components/page-hero";
import { Button } from "@/components/ui/button";

/**
 * Where PulsHealth Share and its App Store description send a coach or a study
 * that wants to collect data. No price and nothing to buy may appear here: App
 * Review 3.1.1 bars links to other ways to pay outside the United States. The
 * page with the prices is `/business/`.
 */
export const metadata: Metadata = {
  title: "Collect Apple Health Data From Others | PulsHealth",
  description: "Ask your clients, team or study participants for Apple Health data. They join with a code, and it goes straight to your own server.",
  alternates: { canonical: "/collect-data/" },
  robots: { index: false, follow: true },
};

const steps = [
  ["Choose what you need", "Pick the data types and add your own questions."],
  ["Send a code", "People enter it in PulsHealth Share and see exactly what they share."],
  ["See it arrive", "Data goes straight to your server. You see who is connected and who needs help."],
];

export default function CollectDataPage() {
  return (
    <main className="flex-1">
      <PageHero title="Collect Apple Health data from others." lede="For coaches, teams, studies and businesses.">
        <Button asChild size="lg"><a href="https://app.pulshealth.com/business/waitlist">Join the waitlist</a></Button>
      </PageHero>

      <section className="container mx-auto max-w-5xl px-5 py-14 md:py-20">
        <ol className="grid gap-x-10 gap-y-8 md:grid-cols-3">
          {steps.map(([title, words]) => (
            <li key={title}>
              <h2 className="text-lg font-semibold">{title}</h2>
              <p className="mt-2 text-muted-foreground text-pretty">{words}</p>
            </li>
          ))}
        </ol>
        <figure className="mt-14">
          <Image
            src="/business-home.webp" width={1920} height={1122} className="h-auto w-full rounded-2xl border"
            alt="The dashboard of a gym: 9 of 13 people active, 3 who need help, and a chart of data received each day"
          />
          <figcaption className="mt-3 text-center text-sm text-muted-foreground">The dashboard, with made-up people.</figcaption>
        </figure>
      </section>
    </main>
  );
}
