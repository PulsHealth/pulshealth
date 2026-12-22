import type { Metadata } from "next";
import { redirect } from "next/navigation";

import { CollectionForm } from "@/components/business/CollectionForm";
import { Console } from "@/components/business/Frame";
import { OrgTile } from "@/components/business/OrgTile";
import { isReady, listCollections } from "@/lib/business/collections";
import { read, requireStaff } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "New collection — PulsHealth" };

export default async function NewCollectionPage() {
  const staff = await requireStaff();
  if (!isReady(staff.org)) redirect("/business/agreement");
  const collections = await read(staff, listCollections);
  return (
    <Console org={staff.org} collections={collections} tab="collections">
      <div>
        <h1>New collection</h1>
        <p className="biz-lead">The preview shows what people will see.</p>
      </div>
      <CollectionForm publicId={null} business={staff.org.name} tile={<OrgTile org={staff.org} size={56} />} organization={staff.org.plan === "organization"} />
    </Console>
  );
}
