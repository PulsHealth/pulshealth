import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";

import { saveSettings } from "@/app/business/actions";
import { ActionForm, When } from "@/components/business/client";
import { CoverPerson } from "@/components/business/CoverPerson";
import { Console } from "@/components/business/Frame";
import { coverage, hasEnded, listCollections } from "@/lib/business/collections";
import { currentStaff, read } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Plan and settings — PulsHealth" };

type Person = { id: string; label: string; ref: string | null; joined_at: Date; covered: boolean };

export default async function PlanPage() {
  const staff = await currentStaff();
  if (!staff) redirect("/business");
  const { org } = staff;
  const ended = hasEnded(org);
  const data = await read(staff, async (q) => {
    const cover = await coverage(q, org.plan);
    const person = "SELECT id, coalesce(nullif(name, ''), ref, public_id) AS label, ref, joined_at, covered FROM members WHERE state IN ('joined', 'paused', 'done')";
    const waiting = cover.people > cover.covered ? await q<Person>(`${person} AND NOT covered ORDER BY joined_at LIMIT 100`) : [];
    const covered = waiting.length > 0 ? await q<Person>(`${person} AND covered ORDER BY label`) : [];
    return { cover, waiting, covered, collections: await listCollections(q) };
  });
  const { cover } = data;
  const uncovered = cover.people - cover.covered;
  return (
    <Console org={org} collections={ended ? [] : data.collections} tab="plan">
      <h1>Plan and settings</h1>
      {org.endsAt !== null && (
        <p className="biz-msg error" role="status">
          {ended ? "Your plan ended " : "Your plan ends "}<When at={org.endsAt} day />. {ended ? "The status pages and the API are closed. Each person’s own limits apply again, and whatever fits them keeps going to your server." : "Nothing changes until then."}
        </p>
      )}
      <div className="biz-cols">
        <section className="biz-panel biz-stack" style={{ flex: "1 1 340px" }}>
          <div className="biz-row" style={{ justifyContent: "space-between" }}><h2>{org.plan === "team" ? "Team" : "Organization"}</h2><span className="biz-badge good">Nothing to pay</span></div>
          <div><strong style={{ fontSize: 32, lineHeight: "40px" }}>{cover.covered.toLocaleString("en-US")}</strong> <span className="biz-muted">{cover.limit === null ? (cover.covered === 1 ? "person, all covered" : "people, all covered") : `of ${cover.limit} people covered`}</span></div>
          {cover.limit !== null && <div className="biz-meter"><i style={{ width: `${(cover.covered / cover.limit) * 100}%` }} /></div>}
          {cover.limit !== null && <p className="biz-muted">Covered people can share everything you ask for. After that people can still join, within their own plan’s limits.</p>}
        </section>
        {cover.limit !== null && (
          <section className="biz-panel biz-stack" style={{ flex: "1 1 340px" }}>
            <h2>More than {cover.limit} people, or running a study?</h2>
            <p className="biz-muted">Organization covers any number of people, with participant codes and an end date.</p>
            <div><a className="biz-btn" href="mailto:support@pulshealth.com?subject=Organization%20plan">Ask for Organization</a></div>
          </section>
        )}
      </div>
      {!ended && uncovered > 0 && (
        <section className="biz-panel flush">
          <div style={{ padding: "18px 20px 6px" }}><h2>Not covered yet</h2><p className="biz-muted">{uncovered === 1 ? "1 person" : `${uncovered} people`}. When someone leaves, their place goes to the next one here.</p></div>
          <div className="biz-scroll"><table className="biz-table" style={{ minWidth: 620 }}>
            <thead><tr><th scope="col">Person</th><th scope="col">Your ID</th><th scope="col">Joined</th><th scope="col">Cover this person</th></tr></thead>
            <tbody>{data.waiting.map((p) => <tr key={p.id}><th scope="row">{p.label}</th><td className="biz-mono">{p.ref}</td><td><When at={p.joined_at.getTime()} day /></td><td><CoverPerson member={p.id} label={p.label} covered={data.covered.map((x) => ({ id: x.id, label: x.label }))} /></td></tr>)}</tbody>
          </table></div>
        </section>
      )}
      {!ended && (
        <section className="biz-panel biz-stack">
          <h2>What people see about you</h2>
          <ActionForm action={saveSettings} submit="Save">
            <p className="biz-muted">Your verified name is {org.name}. Write to support@pulshealth.com to change it.</p>
            <label className="biz-field"><span>Logo, PNG or JPEG</span><input className="biz-input" type="file" name="logo" accept="image/png,image/jpeg" /></label>
            <label className="biz-field"><span>Your privacy notice</span><input className="biz-input" type="url" name="privacy" required maxLength={500} defaultValue={org.privacyUrl ?? ""} /></label>
            <label className="biz-field"><span>Your own consent text, optional</span><textarea className="biz-input" name="consent" rows={4} maxLength={5000} defaultValue={org.consentText} /></label>
          </ActionForm>
        </section>
      )}
      <p className="biz-small biz-muted">Signed in as {staff.session.email}. <Link className="biz-link" href="/account">Password and sign-ins</Link></p>
      {org.signed && <p className="biz-small biz-muted">{org.signed.name} signed the <Link className="biz-link" href="/business/terms">terms</Link>, version {org.signed.version}, <When at={org.signed.at} day />.</p>}
    </Console>
  );
}
