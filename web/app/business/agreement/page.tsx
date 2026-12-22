import type { Metadata } from "next";
import Link from "next/link";

import { startSigning } from "@/app/business/actions";
import { ActionForm } from "@/components/business/client";
import { SetupFrame } from "@/components/business/Frame";
import { NoticeField } from "@/components/business/NoticeField";
import { readNotice } from "@/lib/business/collections";
import { read, requireStaff } from "@/lib/business/staff";
import { BOXES } from "@/lib/business/terms";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Before you invite anyone — PulsHealth" };

const HOLDS: [string, string, string][] = [
  ["Health readings", "Yes", "Never"],
  ["Workout routes", "Yes", "Never"],
  ["Names, emails and your IDs", "Yes", "Yes"],
  ["Time and size of the last delivery", "Yes", "Yes"],
  ["Which data types arrive", "Yes", "Yes"],
];

export default async function AgreementPage() {
  const staff = await requireStaff();
  const { org } = staff;
  const notice = await read(staff, readNotice);
  return (
    <SetupFrame org={org}>
      <div className="biz-page" style={{ paddingTop: 48 }}>
        <div>
          <h1>Before you invite anyone</h1>
          <p className="biz-lead">Health data goes straight from each iPhone to your server. You are responsible for it.</p>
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
                      {b.links.length > 0 && <><br /><span className="biz-row biz-small" style={{ gap: 16 }}>{b.links.map(([label, href]) => <Link key={href} className="biz-link" href={href} target="_blank">{label}</Link>)}</span></>}
                    </span>
                  </label>
                ))}
              </div>
              <NoticeField url={org.privacyUrl} text={notice} />
              <label className="biz-field"><span>Consent text (optional)</span><textarea className="biz-input" name="consent" rows={3} maxLength={5000} defaultValue={org.consentText} placeholder="How you use the data and how long you keep it" /></label>
              <label className="biz-field"><span>Your name</span><input className="biz-input" name="name" required maxLength={120} autoComplete="name" /></label>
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
