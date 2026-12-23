import type { Metadata } from "next";
import Link from "next/link";

import { When } from "@/components/business/client";
import { CoverPerson } from "@/components/business/CoverPerson";
import { Settings } from "@/components/business/Frame";
import { coverage, hasEnded } from "@/lib/business/collections";
import { type Plan, PLANS, toolsOf } from "@/lib/business/plans";
import { read, requireSettings } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Plan — PulsHealth" };

type Person = { id: string; label: string; ref: string | null; joined_at: Date; covered: boolean };
const n = (v: number) => v.toLocaleString("en-US");

export default async function PlanPage() {
  const staff = await requireSettings();
  const { org } = staff;
  const ended = hasEnded(org);
  const data = await read(staff, async (q) => {
    const cover = await coverage(q, org.plan);
    const person = "SELECT id, coalesce(nullif(name, ''), nullif(email, ''), ref, public_id) AS label, ref, joined_at, covered FROM members WHERE state IN ('joined', 'paused', 'done')";
    const waiting = cover.people > cover.covered ? await q<Person>(`${person} AND NOT covered ORDER BY joined_at LIMIT 100`) : [];
    const covered = waiting.length > 0 ? await q<Person>(`${person} AND covered ORDER BY label`) : [];
    return { cover, waiting, covered };
  });
  const { cover } = data;
  const plan = PLANS[org.plan];
  const bigger = (Object.keys(PLANS) as Plan[]).slice(Object.keys(PLANS).indexOf(org.plan) + 1);
  const uncovered = cover.people - cover.covered;
  return (
    <Settings org={org} collections={staff.collections} page="plan">
      {org.endsAt !== null && (
        <p className="biz-msg error" role="status">
          {ended ? "Your plan ended " : "Your plan ends "}<When at={org.endsAt} day />. {ended ? "The status pages and the API are closed. People keep sending what their own plan allows." : "Nothing changes until then."}
        </p>
      )}
      <div className="biz-cols">
        <section className="biz-panel biz-stack" style={{ flex: "1 1 340px" }}>
          <div className="biz-row" style={{ justifyContent: "space-between" }}><h2>{plan.name}</h2><span className="biz-badge good">Free</span></div>
          <div><strong style={{ fontSize: 32, lineHeight: "40px" }}>{n(cover.covered)}</strong> <span className="biz-muted">{cover.limit === null ? (cover.covered === 1 ? "person" : "people") : `of ${cover.limit} people`}</span></div>
          {cover.limit !== null && <div className="biz-meter"><i style={{ width: `${(cover.covered / cover.limit) * 100}%` }} /></div>}
          <ul className="biz-ticks">{toolsOf(org.plan).map((x) => <li key={x}>{x}</li>)}</ul>
        </section>
        {bigger.map((key) => (
          <section className="biz-panel biz-stack" style={{ flex: "1 1 260px" }} key={key}>
            <h2>{PLANS[key].name}</h2>
            <ul className="biz-ticks">{PLANS[key].points.map((x) => <li key={x}>{x}</li>)}</ul>
            <div><Link className="biz-btn" href={`/business/contact?about=${key}`}>Ask for {PLANS[key].name}</Link></div>
          </section>
        ))}
      </div>
      {!ended && uncovered > 0 && (
        <section className="biz-panel flush">
          <div style={{ padding: "18px 20px 6px" }}><h2>Not covered yet</h2><p className="biz-muted">{uncovered === 1 ? "1 person" : `${uncovered} people`}. They share what their own plan allows. When someone leaves, the next person here takes their place.</p></div>
          <div className="biz-scroll"><table className="biz-table" style={{ minWidth: 620 }}>
            <thead><tr><th scope="col">Person</th><th scope="col">Your ID</th><th scope="col">Joined</th><th scope="col">Cover this person</th></tr></thead>
            <tbody>{data.waiting.map((p) => <tr key={p.id}><th scope="row">{p.label}</th><td className="biz-mono">{p.ref}</td><td><When at={p.joined_at.getTime()} day /></td><td><CoverPerson member={p.id} label={p.label} covered={data.covered.map((x) => ({ id: x.id, label: x.label }))} /></td></tr>)}</tbody>
          </table></div>
        </section>
      )}
    </Settings>
  );
}
