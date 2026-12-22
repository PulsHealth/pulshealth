import type { Metadata } from "next";
import Link from "next/link";

import { saveAlerts } from "@/app/business/actions";
import { ActionForm } from "@/components/business/client";
import { Settings } from "@/components/business/Frame";
import { LogoForm } from "@/components/business/LogoForm";
import { USUAL } from "@/lib/business/choose";
import { isOver, listCollections } from "@/lib/business/collections";
import { read, requireStaff } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Settings — PulsHealth" };

export default async function SettingsPage() {
  const staff = await requireStaff();
  const { org } = staff;
  const collections = await read(staff, listCollections);
  const shown = collections.find((c) => !isOver(c)) ?? collections[0];
  return (
    <Settings org={org} collections={collections} page="">
      <LogoForm
        business={{ id: org.id, name: org.name, hasLogo: org.hasLogo }}
        example={shown
          ? { title: shown.title, serverUrl: shown.serverUrl, definition: shown.definition, ethicsRef: shown.ethicsRef, endsAt: shown.endsAt }
          : { title: "Share your training with your coach", serverUrl: "", definition: { ...USUAL, cadence: "ongoing", history: "12m", known: "name" }, ethicsRef: "", endsAt: null }}
      >
        <section className="biz-panel biz-stack">
          <h2>Name and email</h2>
          <dl className="biz-dl">
            <dt>Verified name</dt><dd>{org.name}</dd>
            <dt>Email</dt><dd>{org.contactEmail}</dd>
          </dl>
          <p className="biz-muted">People see the name as verified, so we change it for you. <Link className="biz-link" href="/business/contact?about=details">Ask for a change</Link></p>
        </section>
        <section className="biz-panel biz-stack">
          <h2>Email alerts</h2>
          <ActionForm action={saveAlerts} submit="Save" tone="">
            <label className="biz-check" style={{ padding: 0 }}><input type="checkbox" name="alerts" value="on" defaultChecked={org.alerts} /><span>Email {org.contactEmail} when someone needs help<br /><span className="biz-small biz-muted">At most one email a day.</span></span></label>
          </ActionForm>
        </section>
      </LogoForm>
    </Settings>
  );
}
