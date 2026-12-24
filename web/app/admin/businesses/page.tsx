import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";

import "@/components/business/business.css";
import { ActionButton, ActionForm, KeepOutcome, When } from "@/components/business/client";
import { PageHeader } from "@/components/PageHeader";
import { currentAdmin } from "@/lib/accounts/admin";
import { type AdminOrg, organizations, PEOPLE_LABELS, waitlist } from "@/lib/business/admin";
import { businessConfig } from "@/lib/business/config";
import { PLANS } from "@/lib/business/plans";
import { stripeConfig } from "@/lib/business/stripe";
import { mailConfig } from "@/lib/email";

import { approveBusiness, changeBusiness, declineBusiness, reinviteBusiness } from "./actions";

// The operator's page for businesses (administrators only, else a 404): the
// waitlist to approve or decline, and the businesses approved so far.
export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Businesses — Admin — PulsHealth" };

const Plan = ({ plan }: { plan: string }) => (
  <label className="biz-field" style={{ flex: "0 1 220px" }}>
    <span>Plan</span>
    <select className="biz-input" name="plan" defaultValue={plan}>{Object.entries(PLANS).map(([key, p]) => <option key={key} value={key}>{p.name}, {p.people === null ? "any number" : `up to ${p.people} people`}</option>)}</select>
  </label>
);
const Pays = ({ billing }: { billing: "free" | "paid" }) => (
  <label className="biz-field" style={{ flex: "0 1 200px" }}>
    <span>Payment</span>
    <select className="biz-input" name="billing" defaultValue={billing}><option value="free">Free</option><option value="paid">Pays for its plan</option></select>
  </label>
);
/** What a paying business's line says about it. */
function paying({ billing, customer }: AdminOrg): string {
  if (billing === "free") return "Free";
  if (!customer?.status) return "Has not paid yet";
  return customer.status === "canceled" ? "Stopped paying" : customer.failed ? "Payment failed" : customer.live ? "Pays" : "Pays (test mode)";
}
const Name = ({ name }: { name: string }) => <label className="biz-field"><span>Name people see as verified</span><input className="biz-input" name="name" required maxLength={80} defaultValue={name} /></label>;

export default async function BusinessesPage() {
  const admin = await currentAdmin();
  if (!admin || !businessConfig()) notFound();
  const payments = stripeConfig();
  const [waiting, businesses] = await Promise.all([waitlist(admin.id), organizations(admin.id)]);
  return (
    <>
      <PageHeader title="Businesses" subtitle={`Businesses join the waitlist at /business. Nothing exists for them until you approve${payments ? "." : ", and they pay nothing."}`} />
      <div className="biz" style={{ minHeight: 0, gap: 28, maxWidth: 820 }}>
        <p><Link className="biz-link" href="/admin">People and accounts</Link></p>
        {!mailConfig() && <p className="biz-msg">Email is not set up, so you will be shown each invite link to send yourself.</p>}
        <KeepOutcome copyValue="Copy link">
        <section className="biz-stack">
          <h2>Waitlist · {waiting.length}</h2>
          {waiting.length === 0 && <p className="biz-muted">No one is waiting.</p>}
          {waiting.map((w) => (
            <div className="biz-panel biz-stack" key={w.id}>
              <div>
                <h3>{w.name}</h3>
                <p className="biz-soft">{w.email} · {PEOPLE_LABELS[w.people]} people · <When at={w.createdAt} /></p>
                {w.note && <p style={{ marginTop: 8, whiteSpace: "pre-wrap", overflowWrap: "anywhere" }}>{w.note}</p>}
              </div>
              <ActionForm action={approveBusiness} hidden={{ id: w.id }} submit="Approve" copyValue="Copy link">
                <div className="biz-row"><Name name={w.name} /><Plan plan={w.people === "up_to_10" ? "solo" : w.people === "up_to_50" ? "team" : "organization"} />{payments && <Pays billing={payments.live ? "paid" : "free"} />}</div>
              </ActionForm>
              <ActionButton action={declineBusiness} hidden={{ id: w.id }} label="Decline" confirm="They are removed from the list and told nothing. Decline?" className="biz-btn small quiet" />
            </div>
          ))}
        </section>
        <section className="biz-stack">
          <h2>Businesses · {businesses.length}</h2>
          {businesses.map((b) => {
            // Its plan and its end are then Stripe's to say (049_business_billing.sql).
            const subscribed = b.customer?.status != null && b.customer.status !== "canceled";
            return (
            <div className="biz-panel biz-stack" key={b.id}>
              <div className="biz-between">
                <div>
                  <h3>{b.name}</h3>
                  <p className="biz-soft">{b.email} · {PLANS[b.plan].name} · {b.people.toLocaleString("en-US")} {b.people === 1 ? "person" : "people"}{(payments || b.billing === "paid") && ` · ${paying(b)}`}</p>
                  <p className="biz-small biz-muted">
                    {b.waitingUser ? "Has not used the invite yet" : b.signed ? <>Signed. Last data <When at={b.lastSentAt} none="not yet" /></> : "Has not signed the agreement yet"}
                    {b.endsAt !== null && <> · access ends <When at={b.endsAt} day /></>}
                  </p>
                </div>
                {b.waitingUser && <ActionButton action={reinviteBusiness} hidden={{ id: b.waitingUser, name: b.name, billing: b.billing }} label="New invite" />}
              </div>
              <details>
                <summary className="biz-link" style={{ cursor: "pointer" }}>Change</summary>
                <div className="biz-stack" style={{ paddingTop: 12 }}>
                  <ActionForm key={`${b.name}:${b.plan}:${b.endsAt}:${b.billing}`} action={changeBusiness} hidden={{ id: b.id }} submit="Save" tone="">
                    <div className="biz-row">
                      <Name name={b.name} />
                      {!subscribed && <Plan plan={b.plan} />}
                      {!subscribed && payments && <Pays billing={b.billing} />}
                      {!subscribed && <label className="biz-field" style={{ flex: "0 1 200px" }}><span>Access</span>
                        <select className="biz-input" name="ends" defaultValue={b.endsAt === null ? "never" : String(b.endsAt)}>
                          <option value="never">No end date</option>
                          {b.endsAt !== null && <option value={b.endsAt}>As it is now</option>}
                          <option value="in30">Ends in 30 days</option>
                        </select>
                      </label>}
                    </div>
                  </ActionForm>
                  {b.customer && <p><a className="biz-link" href={`https://dashboard.stripe.com/${b.customer.live ? "" : "test/"}customers/${b.customer.id}`} target="_blank" rel="noreferrer">Its payments in Stripe</a></p>}
                </div>
              </details>
            </div>
            );
          })}
        </section>
        </KeepOutcome>
      </div>
    </>
  );
}
