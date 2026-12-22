import type { Metadata } from "next";
import Link from "next/link";

import { When } from "@/components/business/client";
import { Settings } from "@/components/business/Frame";
import { isReady, listCollections } from "@/lib/business/collections";
import { read, requireStaff } from "@/lib/business/staff";
import { TERMS_VERSION } from "@/lib/business/terms";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Agreement — PulsHealth" };

export default async function SignedPage() {
  const staff = await requireStaff();
  const { org } = staff;
  const collections = await read(staff, listCollections);
  const { signed } = org;
  return (
    <Settings org={org} collections={collections} page="agreement">
      <section className="biz-panel biz-stack" style={{ maxWidth: 720 }}>
        <h2>{signed ? "Signed" : "Not signed yet"}</h2>
        {signed && (
          <dl className="biz-dl">
            <dt>Signed by</dt><dd>{signed.name}</dd>
            <dt>Date</dt><dd><When at={signed.at} day /></dd>
            <dt>Version</dt><dd>{signed.version}</dd>
          </dl>
        )}
        {signed && signed.version !== TERMS_VERSION && <p className="biz-msg">The terms have changed since. Sign the new version to invite more people.</p>}
        <div className="biz-row">
          {!isReady(org) && <Link className="biz-btn primary" href="/business/agreement">Sign</Link>}
          <Link className="biz-link" href="/business/terms">Terms for businesses</Link>
          <Link className="biz-link" href="/business/data-agreement">Data processing agreement</Link>
        </div>
      </section>
    </Settings>
  );
}
