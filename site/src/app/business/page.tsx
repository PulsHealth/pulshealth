import type { Metadata } from "next";
import Image from "next/image";
import Link from "next/link";
import { Check } from "lucide-react";

import { PageHero } from "@/components/page-hero";
import { Button } from "@/components/ui/button";

/** The offer in brief. The full page, the waitlist and the dashboard are the viewer's (`web/app/business/`). */
const APP = "https://app.pulshealth.com/business";

export const metadata: Metadata = {
  title: "PulsHealth for Businesses",
  description: "Collect Apple Health data from the people you work with, on your own server. Flat monthly prices for coaches, gyms and research teams.",
  alternates: { canonical: "/business/" },
};

const steps = [
  ["Choose the data", "Pick the data types, how far back to go and where to send them."],
  ["Send a link", "People open it on their iPhone and agree. They need no account."],
  ["See it arrive", "Readings go straight to your server. The dashboard shows who is connected and who needs help."],
];

const plans = [
  {
    name: "Solo", people: "Up to 10 people", price: "$20", query: "up_to_10",
    points: ["See who joined and who needs help", "Automatic reminders when someone's data stops", "Your verified name and logo", "Teammates and email alerts", "API and webhooks"],
  },
  { name: "Team", people: "Up to 50 people", price: "$49", query: "up_to_50", points: ["Everything in Solo"] },
  {
    name: "Organization", people: "Any number of people", price: "$199", query: "51_to_1000",
    points: ["Everything in Team", "Consent form", "Participant codes", "An end date"],
  },
];

export default function BusinessPage() {
  return (
    <main className="flex-1">
      <PageHero title="Apple Health data from your people, on your server." lede="For coaches, gyms and research teams.">
        <Button asChild size="lg"><a href={`${APP}/waitlist`}>Join the waitlist</a></Button>
        <Button asChild size="lg" variant="outline"><a href={APP}>See how it works</a></Button>
      </PageHero>

      <section className="container mx-auto max-w-5xl px-5 py-14 md:py-20">
        <figure>
          <Image
            src="/business-home.webp" width={1920} height={1122} priority className="h-auto w-full rounded-2xl border"
            alt="The dashboard of a gym: 9 of 13 people active, 3 who need help, and a chart of data received each day"
          />
          <figcaption className="mt-3 text-center text-sm text-muted-foreground">The dashboard, with made-up people.</figcaption>
        </figure>
        <ol className="mt-14 grid gap-x-10 gap-y-8 md:grid-cols-3">
          {steps.map(([title, words]) => (
            <li key={title}>
              <h2 className="text-lg font-semibold">{title}</h2>
              <p className="mt-2 text-muted-foreground text-pretty">{words}</p>
            </li>
          ))}
        </ol>
        <p className="mt-14 border-t pt-8 text-lg text-pretty">
          PulsHealth never receives the readings. It holds only the connection: who joined, which data arrives, and when.
        </p>
      </section>

      <section aria-labelledby="prices" className="container mx-auto max-w-5xl px-5 pb-20">
        <h2 id="prices" className="text-3xl font-semibold tracking-tight">Flat prices</h2>
        <p className="mt-2 text-muted-foreground">No fee per person. Pay yearly and get two months free. Opens in 2027.</p>
        <div className="mt-8 grid gap-6 md:grid-cols-3">
          {plans.map((plan) => (
            <section key={plan.name} className="flex flex-col rounded-2xl border bg-card p-6">
              <h3 className="text-xl font-semibold">{plan.name}</h3>
              <p className="mt-1 text-muted-foreground">{plan.people}</p>
              <p className="mt-5"><span className="text-4xl font-semibold tracking-tight">{plan.price}</span> <span className="text-muted-foreground">a month</span></p>
              <ul className="mb-6 mt-5 space-y-2">
                {plan.points.map((point) => <li key={point} className="flex gap-2"><Check className="mt-1 size-4 shrink-0 text-brand" aria-hidden />{point}</li>)}
              </ul>
              <Button asChild className="mt-auto w-full"><a href={`${APP}/waitlist?people=${plan.query}`}>Join the waitlist</a></Button>
            </section>
          ))}
        </div>
        <section className="mt-6 flex flex-wrap items-center gap-x-8 gap-y-5 rounded-2xl border bg-card p-6">
          <div className="min-w-64 flex-1">
            <h3 className="text-xl font-semibold">Custom</h3>
            <p className="mt-1 text-muted-foreground">Planned. Talk to us if you need:</p>
            <ul className="mt-2 list-disc space-y-1 pl-5">
              <li>Your own brand in place of ours</li>
              <li>Servers and data managed for you</li>
            </ul>
          </div>
          <p><span className="text-muted-foreground">From</span> <span className="text-3xl font-semibold tracking-tight">$500</span> <span className="text-muted-foreground">a month</span></p>
          <Button asChild variant="outline"><a href={`${APP}/contact?about=custom`}>Contact us</a></Button>
        </section>
        <p className="mt-8 text-muted-foreground">
          Sharing with your own server without a dashboard? <Link href="/link-builder/" className="text-brand underline-offset-4 hover:underline">Build a link</Link> for free. Looking for the app? See <Link href="/pricing/" className="text-brand underline-offset-4 hover:underline">app pricing</Link>.
        </p>
      </section>
    </main>
  );
}
