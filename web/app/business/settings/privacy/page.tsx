import type { Metadata } from "next";

import { savePrivacy } from "@/app/business/actions";
import { ActionForm } from "@/components/business/client";
import { Settings } from "@/components/business/Frame";
import { NoticeField } from "@/components/business/NoticeField";
import { listCollections, readNotice } from "@/lib/business/collections";
import { read, requireStaff } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Privacy and consent — PulsHealth" };

export default async function PrivacyPage() {
  const staff = await requireStaff();
  const { org } = staff;
  const [collections, notice] = await read(staff, async (q) => [await listCollections(q), await readNotice(q)] as const);
  return (
    <Settings org={org} collections={collections} page="privacy">
      <section className="biz-panel biz-stack" style={{ maxWidth: 720 }}>
        <p className="biz-soft">People read these before they join. A change applies to new people.</p>
        <ActionForm action={savePrivacy} submit="Save">
          <NoticeField url={org.privacyUrl} text={notice} />
          <label className="biz-field"><span>Consent text (optional)</span><textarea className="biz-input" name="consent" rows={6} maxLength={5000} defaultValue={org.consentText} placeholder="How you use the data and how long you keep it" /></label>
        </ActionForm>
      </section>
    </Settings>
  );
}
