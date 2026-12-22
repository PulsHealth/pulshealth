import type { Metadata } from "next";
import Link from "next/link";

import { PublicFrame } from "@/components/business/Frame";
import { currentStaff } from "@/lib/business/staff";

// The offer. Nothing is sold yet: both plans lead to the waitlist, and an
// administrator approves businesses by hand on /admin/businesses.
export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "PulsHealth for businesses" };

const PLANS = [
  { name: "Free links", badge: null, for: "Send people to your own server.", price: "Free", href: "/business/link", action: "Build a link", points: ["Any number of people", "You choose the data types", "Each person’s own plan sets the limits", "Use your own server"] },
  { name: "Team", badge: "Opens in 2027", for: "For coaches and gyms.", price: "$49", href: "/business/waitlist?people=up_to_50", action: "Join the waitlist", points: ["See who joined and who needs help", "Your name and logo on invitations", "Status API and webhooks", "Up to 50 people", "No limit on data types or history"] },
  { name: "Organization", badge: "Opens in 2027", for: "For studies and large programs.", price: "$199", href: "/business/waitlist?people=51_to_1000", action: "Join the waitlist", points: ["Everything in Team", "Any number of people", "Consent form", "Participant codes", "An end date"] },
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
          <h1>Flat prices. No fee per person.</h1>
          <p>Get Apple Health data on your own server. See who is connected and who needs help.</p>
        </div>
        <div className="biz-plans" id="plans">
          {PLANS.map((p, i) => (
            <section key={p.name} className={`biz-panel biz-plan ${i === 1 ? "lead" : ""}`}>
              <div>
                <h2 className="name">{p.name}{p.badge && <span className="biz-badge">{p.badge}</span>}</h2>
                <p className="biz-soft">{p.for}</p>
              </div>
              <div className="price">{p.price}{i > 0 && <span>a month</span>}</div>
              <Link className={`biz-btn block ${i === 0 ? "primary" : ""}`} href={p.href}>{p.action}</Link>
              <ul>{p.points.map((x) => <li key={x}>{x}</li>)}</ul>
            </section>
          ))}
        </div>
        <details>
          <summary className="biz-link" style={{ cursor: "pointer", textAlign: "center" }}>Compare plans</summary>
          <div className="biz-panel flush biz-scroll" style={{ marginTop: 16 }}><table className="biz-table" style={{ minWidth: 720 }}>
            <thead><tr>{["Compare", "Free links", "Team", "Organization"].map((h) => <th key={h} scope="col">{h}</th>)}</tr></thead>
            <tbody>{COMPARE.map(([head, ...cells]) => <tr key={head}><th scope="row">{head}</th>{cells.map((c, i) => <td key={i}>{c}</td>)}</tr>)}</tbody>
          </table></div>
        </details>
      </div>
    </PublicFrame>
  );
}
