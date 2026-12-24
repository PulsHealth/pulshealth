import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";

import { managePayment } from "@/app/business/actions";
import { ActionButton, Refresh, When } from "@/components/business/client";
import { CoverPerson } from "@/components/business/CoverPerson";
import { Settings } from "@/components/business/Frame";
import { PlanChooser } from "@/components/business/PlanChooser";
import { param } from "@/lib/accounts/messages";
import { billingState, refreshBilling } from "@/lib/business/billing";
import { coverage, hasEnded, isReady } from "@/lib/business/collections";
import { type Plan, PLANS, toolsOf } from "@/lib/business/plans";
import { read, requireSettings } from "@/lib/business/staff";
import { stripeConfig } from "@/lib/business/stripe";
import { listTeam } from "@/lib/business/team";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Plan — PulsHealth" };

type Person = { id: string; label: string; ref: string | null; joined_at: Date; covered: boolean };
const n = (v: number) => v.toLocaleString("en-US");

const dollars = (cents: number) => `$${(cents / 100).toLocaleString("en-US", { minimumFractionDigits: cents % 100 ? 2 : 0 })}`;

export default async function PlanPage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const staff = await requireSettings();
  const { org } = staff;
  const search = await searchParams;
  const from = param(search.from);
  if (from) {
    // Back from Stripe: its event may not have arrived yet, so ask.
    const known = await refreshBilling(staff).catch((e: unknown) => {
      console.error("[puls-web] asking Stripe about a business failed:", e instanceof Error ? e.message : e);
      return false;
    });
    redirect(`/business/settings/plan${from === "checkout" && !known ? "?confirming=1" : ""}`);
  }
  const ended = hasEnded(org);
  const state = billingState(org);
  const payments = org.billing === "paid" ? stripeConfig() : null;
  const owner = payments !== null && (await listTeam(staff.session.id)).some((t) => t.you && t.owner);
  const choosing = org.billing === "paid" && (state === "choose" || state === "ended");
  const confirming = choosing && search.confirming !== undefined;
  const data = await read(staff, async (q) => {
    const cover = await coverage(q, org.plan);
    const person = "SELECT id, coalesce(nullif(name, ''), nullif(email, ''), ref, public_id) AS label, ref, joined_at, covered FROM members WHERE state IN ('joined', 'paused', 'done')";
    const waiting = cover.people > cover.covered ? await q<Person>(`${person} AND NOT covered ORDER BY joined_at LIMIT 100`) : [];
    const covered = waiting.length > 0 ? await q<Person>(`${person} AND covered ORDER BY label`) : [];
    return { cover, waiting, covered };
  });
  const { cover } = data;
  const plan = PLANS[org.plan];
  const sub = org.subscription;
  const bigger = (Object.keys(PLANS) as Plan[]).slice(Object.keys(PLANS).indexOf(org.plan) + 1);
  const uncovered = cover.people - cover.covered;
  return (
    <Settings org={org} collections={staff.collections} page="plan">
      {payments && !payments.live && <p className="biz-msg">Test mode: nothing is charged. Pay with card 4242 4242 4242 4242, any future date and any code.</p>}
      {confirming && <p className="biz-msg good" role="status">Thank you. Your plan starts as soon as Stripe confirms the payment.<Refresh seconds={5} /></p>}
      {state === "failed" && (
        <p className="biz-msg error" role="status">Your last payment did not go through. {ended || org.endsAt === null ? "Update your card to get your plan back." : <>Update your card by <When at={org.endsAt} day /> to keep your plan.</>}</p>
      )}
      {org.endsAt !== null && state !== "failed" && !confirming && (
        <p className="biz-msg error" role="status">
          {ended ? "Your plan ended " : "Your plan ends "}<When at={org.endsAt} day />. {ended ? "The status pages and the API are closed. People keep sending what their own plan allows." : choosing ? "Choose a plan to keep it." : "Nothing changes until then."}
        </p>
      )}
      {choosing ? (
        <section className="biz-stack">
          {!payments ? <p className="biz-msg">Payments are not open yet. We will email you when they are.</p>
            : !owner ? <p className="biz-msg">The owner of your business chooses and pays for the plan.</p>
            : !ended && !isReady(org) ? <p className="biz-msg">Sign the agreement before you choose. <Link className="biz-link" href="/business/agreement">Sign</Link></p>
            : null}
          {!confirming && <PlanChooser suggested={org.plan} disabled={!owner || (!ended && !isReady(org))} />}
        </section>
      ) : (
      <div className="biz-cols">
        <section className="biz-panel biz-stack" style={{ flex: "1 1 340px" }}>
          <div className="biz-row" style={{ justifyContent: "space-between" }}><h2>{plan.name}</h2>{org.billing === "free" ? <span className="biz-badge good">Free</span> : sub?.amount != null && <span className="biz-soft">{dollars(sub.amount)} a {sub.yearly ? "year" : "month"}</span>}</div>
          <div><strong style={{ fontSize: 32, lineHeight: "40px" }}>{n(cover.covered)}</strong> <span className="biz-muted">{cover.limit === null ? (cover.covered === 1 ? "person" : "people") : `of ${cover.limit} people`}</span></div>
          {cover.limit !== null && <div className="biz-meter"><i style={{ width: `${(cover.covered / cover.limit) * 100}%` }} /></div>}
          {state === "running" && sub?.periodEnd && <p className="biz-muted">Renews <When at={sub.periodEnd} day /></p>}
          {org.billing === "paid" && owner && (
            <div className="biz-row">
              {state === "running" && <ActionButton action={managePayment} hidden={{ change: "plan" }} label="Change plan" className="biz-btn primary" />}
              <ActionButton action={managePayment} label={state === "failed" ? "Update card" : state === "ending" ? "Keep my plan" : "Card, invoices or cancel"} className={`biz-btn ${state === "running" ? "" : "primary"}`} />
            </div>
          )}
          <ul className="biz-ticks">{toolsOf(org.plan).map((x) => <li key={x}>{x}</li>)}</ul>
        </section>
        {org.billing === "free" && bigger.map((key) => (
          <section className="biz-panel biz-stack" style={{ flex: "1 1 260px" }} key={key}>
            <h2>{PLANS[key].name}</h2>
            <ul className="biz-ticks">{PLANS[key].points.map((x) => <li key={x}>{x}</li>)}</ul>
            <div><Link className="biz-btn" href={`/business/contact?about=${key}`}>Ask for {PLANS[key].name}</Link></div>
          </section>
        ))}
      </div>
      )}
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
