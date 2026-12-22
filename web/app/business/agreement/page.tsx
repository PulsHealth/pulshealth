import type { Metadata } from "next";
import Link from "next/link";

import { startSigning } from "@/app/business/actions";
import { ActionForm } from "@/components/business/client";
import { SetupFrame } from "@/components/business/Frame";
import { requireStaff } from "@/lib/business/staff";
import { BOXES } from "@/lib/business/terms";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Before you invite anyone — PulsHealth" };

const HOLDS: [string, string, string][] = [
  ["Health readings", "Yes", "Never"],
  ["Workout routes", "Yes", "Never"],
  ["Names or emails, and your IDs", "Yes", "Yes"],
  ["When a phone last sent, and how much", "Yes", "Yes"],
  ["Which data types arrive", "Yes", "Yes"],
];

export default async function AgreementPage() {
  const { org } = await requireStaff();
  return (
    <SetupFrame org={org}>
      <div className="biz-page" style={{ paddingTop: 48 }}>
        <div>
          <h1>Before you invite anyone</h1>
          <p className="biz-lead">Health data goes from people’s iPhones straight to your server. You decide what to collect and why, so you are the one responsible for it.</p>
        </div>
        <div className="biz-cols" style={{ alignItems: "flex-start" }}>
          <div className="biz-panel" style={{ flex: "3 1 480px" }}>
            <ActionForm action={startSigning} submit="Continue">
              <div>
                {BOXES.map((b) => (
                  <label className="biz-check" key={b.name}>
                    <input type="checkbox" name={b.name} value="yes" required />
                    <span>
                      <span style={{ fontWeight: 500 }}>{b.label}</span>
                      <br />
                      <span className="biz-small biz-muted">{b.detail} {b.link && <Link className="biz-link" href={b.link[1]} target="_blank">{b.link[0]}</Link>}</span>
                    </span>
                  </label>
                ))}
              </div>
              <label className="biz-field"><span>Your privacy notice, shown on every invitation</span><input className="biz-input" name="privacy" type="url" required maxLength={500} defaultValue={org.privacyUrl ?? ""} placeholder="https://example.com/privacy" /></label>
              <label className="biz-field"><span>Your own consent text, optional</span><textarea className="biz-input" name="consent" rows={4} maxLength={5000} defaultValue={org.consentText} placeholder="What you use the data for, how long you keep it, and what happens when someone leaves" /></label>
            </ActionForm>
          </div>
          <div className="biz-panel flush" style={{ flex: "2 1 340px" }}>
            <h2 style={{ padding: "16px 14px 4px" }}>Who holds what</h2>
            <table className="biz-table">
              <thead><tr><th scope="col">Data</th><th scope="col">You</th><th scope="col">PulsHealth</th></tr></thead>
              <tbody>{HOLDS.map(([a, b, c]) => <tr key={a}><td>{a}</td><td>{b}</td><td>{c}</td></tr>)}</tbody>
            </table>
          </div>
        </div>
      </div>
    </SetupFrame>
  );
}
