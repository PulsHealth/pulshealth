import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";

import { Preview } from "@/components/business/CollectionForm";
import { PublicFrame } from "@/components/business/Frame";
import { OrgTile } from "@/components/business/OrgTile";
import { Avatar, Spark, StatusMark } from "@/components/business/parts";
import { USUAL } from "@/lib/business/choose";
import { REQUESTABLE } from "@/lib/business/definition";
import { CUSTOM, HOLDS, type Plan, PLANS } from "@/lib/business/plans";
import { currentStaff } from "@/lib/business/staff";
import type { Status } from "@/lib/business/status";

// The offer, for someone who is not signed in to a business. Nothing is sold
// yet: every plan leads to the waitlist, and an administrator approves
// businesses by hand on /admin/businesses.
export const dynamic = "force-dynamic";
export const metadata: Metadata = {
  title: "PulsHealth Enterprise",
  description: "Collect Apple Health data from the people you work with, on your own server. See who is connected and who needs help.",
};

const PEOPLE_QUERY = { solo: "up_to_10", team: "up_to_50", organization: "51_to_1000" };
const COMPARE = [
  ["What people can share", "What their own plan allows", "Everything you ask for"],
  ["Who joined and who is connected", "Only what your server receives", "Yes"],
  ["API and webhooks", "No", "Yes"],
  ["People see", "Your server’s address", "Your verified name and logo"],
];
const STEPS: [string, string][] = [
  ["Choose the data", "Pick data types, how far back to go and where it is sent. The invitation shows people exactly that."],
  ["Send a link", "One for each person, or one for everyone. They open it on their iPhone and agree. They need no account."],
  ["See it arrive", "Readings go straight to your server. Your dashboard shows who is connected and who needs help."],
];
const FEATURES: [string, string][] = [
  ["Know who needs help", "See when a phone goes quiet or a data type stops, and copy a message that tells the person how to fix it."],
  ["Your name and logo", "People see who is asking, verified by us, and what you will do with their data."],
  ["API and webhooks", "Show each person’s connection in your own app, create links when someone signs up, and hear when anything changes."],
  ["Made for studies", "Use participant codes instead of names. Add your consent text, ethics approval and an end date."],
  ["Your server", "Run the free PulsHealth server or use your own. The format is open and documented."],
  ["People stay in control", "Anyone can pause or leave from their iPhone at any time."],
];
const QUESTIONS: [string, string][] = [
  ["What do people need?", "An iPhone with the free PulsHealth app. Data from Apple Watch, and from other apps and devices that write to Apple Health, comes with it."],
  ["Which data can I ask for?", `${REQUESTABLE.length} data types, including workouts, routes, heart rate, sleep and body measurements. What arrives depends on each person’s devices.`],
  ["Can PulsHealth see the readings?", "No. They go from the iPhone to your server. We hold who joined, which data types arrive, and when and how much was sent."],
  ["What does my server need?", "An https address and one key. The free PulsHealth server is ready to use, and the documentation shows how to add it to your own."],
  ["Does it work with Android?", "No. Apple Health is only on iPhone."],
  ["What happens when someone leaves?", "Their iPhone stops sending. What your server already has stays with you, and we delete our details about them after 30 days."],
];
// Made-up people, as the dashboard shows them.
const PEOPLE: [string, Status, string, number[]][] = [
  ["Rosa Klein", "active", "8:12 AM", [5, 7, 6, 8, 7, 9, 6, 7, 8, 6, 7, 9, 8, 7]],
  ["Theo Baptiste", "check_access", "Sunday", [6, 7, 8, 6, 7, 5, 6, 8, 7, 6, 3, 2, 0, 0]],
  ["Marco Vidal", "active", "7:45 AM", [3, 5, 4, 6, 5, 7, 4, 6, 5, 8, 6, 5, 7, 6]],
  ["Ines Duarte", "active", "7:30 AM", [8, 6, 7, 9, 8, 6, 7, 8, 9, 7, 8, 6, 9, 8]],
];

export default async function BusinessPage() {
  if (await currentStaff().catch(() => null)) redirect("/business/home");
  return (
    <PublicFrame>
      <div className="biz-page" style={{ gap: 88 }}>
        <section className="biz-hero">
          <div>
            <h1>Apple Health data from your people, on your server.</h1>
            <p>For coaches, gyms and research teams. Send a link, get the data, and see who needs help.</p>
            <div className="biz-row" style={{ marginTop: 28 }}><Link className="biz-btn primary" href="/business/waitlist">Join the waitlist</Link><Link className="biz-btn quiet" href="/business/docs">Read the documentation</Link></div>
          </div>
          <div className="biz-panel flush" role="img" aria-label="An example dashboard: four people, three active and one who needs help">
            <div className="biz-tablehead" aria-hidden="true"><h2 style={{ flex: 1 }}>Northside Strength</h2><span className="biz-small biz-muted">Example</span></div>
            <table className="biz-table" aria-hidden="true"><tbody>
              {PEOPLE.map(([name, status, at, days]) => <tr key={name}><td style={{ width: 52, paddingRight: 0 }}><Avatar label={name} /></td><td style={{ color: "var(--fg)" }}>{name}<div className="biz-small biz-muted">{at}</div></td><td><StatusMark status={status} /></td><td className="wide"><Spark values={days} label="" /></td></tr>)}
            </tbody></table>
          </div>
        </section>

        <section id="how" className="biz-how">
          <div className="biz-stack" style={{ gap: 28 }}>
            <h2 className="big">How it works</h2>
            <ol className="biz-steps">
              {STEPS.map(([title, words], i) => <li key={title} className="biz-item" style={{ alignItems: "flex-start", flexWrap: "nowrap", padding: "18px 0" }}><span className="mark" aria-hidden="true">{i + 1}</span><div className="grow"><h3 style={{ fontSize: 18 }}>{title}</h3><p className="biz-soft" style={{ marginTop: 4 }}>{words}</p></div></li>)}
            </ol>
          </div>
          <Preview business="Northside Strength" tile={<OrgTile org={{ id: "", name: "Northside Strength", hasLogo: false }} size={56} />} value={{ title: "Share your training with your coach", serverUrl: "https://sync.example.com", definition: { ...USUAL, cadence: "ongoing", history: "12m", known: "name_email" }, ethicsRef: "", endsAt: null }} />
        </section>

        <section className="biz-stack" style={{ gap: 24 }}>
          <h2 className="big">What you get</h2>
          <div className="biz-features">{FEATURES.map(([title, words]) => <div className="biz-panel" key={title}><h3>{title}</h3><p className="biz-soft" style={{ marginTop: 6 }}>{words}</p></div>)}</div>
        </section>

        <section className="biz-split">
          <div>
            <h2 className="big">We never get the readings</h2>
            <p className="biz-lead">They go straight from each iPhone to your server. We hold only what the dashboard needs.</p>
          </div>
          <div className="biz-panel flush"><table className="biz-table">
            <thead><tr><th scope="col">Data</th><th scope="col">You</th><th scope="col">PulsHealth</th></tr></thead>
            <tbody>{HOLDS.map(([a, b, c]) => <tr key={a}><td style={{ color: "var(--fg)" }}>{a}</td><td>{b}</td><td>{c}</td></tr>)}</tbody>
          </table></div>
        </section>

        <section id="plans" className="biz-stack" style={{ gap: 24 }}>
          <div><h2 className="big">Flat prices</h2><p className="biz-lead">No fee per person. Pay yearly and get two months free. Opens in 2027.</p></div>
          <div className="biz-plans">
            {(Object.keys(PLANS) as Plan[]).map((key) => {
              const p = PLANS[key];
              return (
                <section key={key} className={`biz-panel biz-plan ${key === "team" ? "lead" : ""}`}>
                  <div>
                    <h3 className="name">{p.name}</h3>
                    <p className="biz-soft">{p.for}</p>
                  </div>
                  <div className="price">${p.monthly}<span>a month</span></div>
                  <Link className={`biz-btn block ${key === "team" ? "primary" : ""}`} href={`/business/waitlist?people=${PEOPLE_QUERY[key]}`}>Join the waitlist</Link>
                  <ul className="biz-ticks">{p.points.map((x) => <li key={x}>{x}</li>)}</ul>
                </section>
              );
            })}
          </div>
          <section className="biz-panel biz-custom">
            <div>
              <h3 className="name">{CUSTOM.name}</h3>
              <p className="biz-soft">Planned. Talk to us if you need:</p>
              <ul>{CUSTOM.points.map((x) => <li key={x}>{x}</li>)}</ul>
            </div>
            <div className="price"><span>From</span> {CUSTOM.price} <span>a month</span></div>
            <Link className="biz-btn" href="/business/contact?about=custom">Contact us</Link>
          </section>
          <p className="biz-soft" style={{ textAlign: "center" }}>Need only the data, without a dashboard? <a className="biz-link" href="https://pulshealth.com/link-builder/">Free links</a> send it to your own server.</p>
          <details>
            <summary className="biz-link" style={{ cursor: "pointer", textAlign: "center" }}>Compare with free links</summary>
            <div className="biz-panel flush biz-scroll" style={{ marginTop: 16 }}><table className="biz-table" style={{ minWidth: 620 }}>
              <thead><tr>{["Compare", "Free links", "Every plan"].map((h) => <th key={h} scope="col">{h}</th>)}</tr></thead>
              <tbody>{COMPARE.map(([head, ...cells]) => <tr key={head}><th scope="row">{head}</th>{cells.map((c, i) => <td key={i}>{c}</td>)}</tr>)}</tbody>
            </table></div>
          </details>
        </section>

        <section className="biz-split">
          <h2 className="big">Questions</h2>
          <div>{QUESTIONS.map(([q, a]) => <details className="biz-question" key={q}><summary>{q}</summary><p className="biz-soft">{a}</p></details>)}<p style={{ paddingTop: 18 }}><Link className="biz-link" href="/business/contact">Ask something else</Link></p></div>
        </section>
      </div>
    </PublicFrame>
  );
}
