import type { Metadata } from "next";
import Link from "next/link";

import { PublicFrame } from "@/components/business/Frame";
import { currentStaff } from "@/lib/business/staff";

// The offer. Nothing is sold yet: both plans lead to the waitlist, and an
// administrator approves businesses by hand on /admin/businesses.
export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "PulsHealth for businesses" };

const PLANS = [
  { name: "Free links", badge: "With the next app update", for: "Send people to your own server.", price: "Free", href: "/business/link", action: "Build a link", points: ["Any number of people", "You choose the data types and workout options", "Each person’s own plan sets the limits", "Works with any server that reads Puls Sync"] },
  { name: "Team", badge: "Opens in 2027", for: "For coaches, gyms and teams.", price: "$49", href: "/business/waitlist?people=up_to_50", action: "Join the waitlist", points: ["See who joined, who is sending and who needs help", "Your verified name and logo on every invitation", "Status API and webhooks", "Up to 50 people, who share everything you ask for", "No limit on data types or history"] },
  { name: "Organization", badge: "Opens in 2027", for: "For studies and large programs.", price: "$199", href: "/business/waitlist?people=51_to_1000", action: "Join the waitlist", points: ["Everything in Team", "Any number of people, 500 or 30,000", "Consent form, participant codes and an end date"] },
];
const COMPARE = [
  ["People", "Any number", "Up to 50 covered", "Any number"],
  ["What they can share", "What their own plan allows", "Everything you ask for", "Everything you ask for"],
  ["Who joined and who is connected", "Only what your server receives", "Yes", "Yes"],
  ["API and webhooks", "No", "Yes", "Yes"],
  ["People see", "Your server’s address", "Your verified name and logo", "Your verified name and logo"],
];

export default async function BusinessPage() {
  const staff = await currentStaff().catch(() => null);
  return (
    <PublicFrame signedIn={staff !== null}>
      <div className="biz-page">
        <div className="biz-hero">
          <h1>Flat prices, however many people join.</h1>
          <p>Receive Apple Health data from the people you work with, on your own server. See who has joined, who is connected and who needs a nudge.</p>
        </div>
        <div className="biz-plans" id="plans">
          {PLANS.map((p, i) => (
            <section key={p.name} className={`biz-panel biz-plan ${i === 1 ? "lead" : ""}`}>
              <div>
                <h2 className="name">{p.name}<span className={`biz-badge ${i === 0 ? "good" : ""}`}>{p.badge}</span></h2>
                <p className="biz-soft">{p.for}</p>
              </div>
              <div className="price">{p.price}{i > 0 && <span>a month</span>}</div>
              <Link className={`biz-btn block ${i === 0 ? "primary" : ""}`} href={p.href}>{p.action}</Link>
              <ul>{p.points.map((x) => <li key={x}>{x}</li>)}</ul>
            </section>
          ))}
        </div>
        <div className="biz-panel flush biz-scroll">
          <table className="biz-table" style={{ minWidth: 720 }}>
            <thead><tr>{["Compare", "Free links", "Team", "Organization"].map((h) => <th key={h} scope="col">{h}</th>)}</tr></thead>
            <tbody>{COMPARE.map(([head, ...cells]) => <tr key={head}><th scope="row">{head}</th>{cells.map((c, i) => <td key={i}>{c}</td>)}</tr>)}</tbody>
          </table>
        </div>
        <p className="biz-muted">You run the server, or your developer does. Hosting it for you is planned for later.</p>
      </div>
    </PublicFrame>
  );
}
