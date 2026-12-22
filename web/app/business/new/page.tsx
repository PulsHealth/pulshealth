import type { Metadata } from "next";
import { redirect } from "next/navigation";

import { CollectionForm } from "@/components/business/CollectionForm";
import { Console, OrgTile } from "@/components/business/Frame";
import { isReady, listCollections } from "@/lib/business/collections";
import { read, requireStaff } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "New collection — PulsHealth" };

export default async function NewCollectionPage() {
  const staff = await requireStaff();
  if (!isReady(staff.org)) redirect("/business/agreement");
  const collections = await read(staff, listCollections);
  return (
    <Console org={staff.org} collections={collections} tab="new">
      <div>
        <h1>New collection</h1>
        <p className="biz-lead">People see the invitation beside this. It changes as you choose.</p>
      </div>
      <CollectionForm publicId={null} business={staff.org.name} tile={<OrgTile org={staff.org} size={56} />} organization={staff.org.plan === "organization"} />
    </Console>
  );
}
