import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";

import { CollectionsTable } from "@/components/business/CollectionsTable";
import { Console } from "@/components/business/Frame";
import { isReady, listCollections } from "@/lib/business/collections";
import { countByCollection } from "@/lib/business/members";
import { read, requireStaff } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Collections — PulsHealth" };

export default async function CollectionsPage() {
  const staff = await requireStaff();
  if (!isReady(staff.org)) redirect("/business/agreement");
  const [collections, counts] = await read(staff, async (q) => [await listCollections(q), await countByCollection(q)] as const);
  return (
    <Console org={staff.org} collections={collections} tab="collections">
      <div className="biz-between">
        <div>
          <h1>Collections</h1>
          <p className="biz-lead">Each one asks a group of people for the data you choose.</p>
        </div>
        <Link className="biz-btn primary" href="/business/new">New collection</Link>
      </div>
      <section className="biz-panel flush">
        {collections.length > 0 ? <CollectionsTable collections={collections} counts={counts} /> : <p className="biz-muted" style={{ padding: 28, textAlign: "center" }}>You have none yet. <Link className="biz-link" href="/business/new">Create the first one</Link></p>}
      </section>
    </Console>
  );
}
