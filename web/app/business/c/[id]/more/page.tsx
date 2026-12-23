import type { Metadata } from "next";
import Link from "next/link";

import { withdrawMore } from "@/app/business/actions";
import { ActionButton, When } from "@/components/business/client";
import { Console } from "@/components/business/Frame";
import { MoreForm } from "@/components/business/MoreForm";
import { isOver } from "@/lib/business/collections";
import { itemName, parseDefinition } from "@/lib/business/definition";
import { listRequests, peopleOf } from "@/lib/business/inbox";
import { read, requireCollectionPage } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Ask for more data — PulsHealth" };

export default async function MorePage({ params }: { params: Promise<{ id: string }> }) {
  const page = await requireCollectionPage((await params).id);
  const { org, collection: c, collections } = page;
  const [requests, people] = await read(page, async (q) => [await listRequests(q, c.id), await peopleOf(q, c.id, 100_000)] as const);
  const d = parseDefinition(c.definition);
  const setup = `/business/c/${c.publicId}/collected`;
  return (
    <Console org={org} collections={collections} current={c} tab="collected">
      <div className="biz-column">
        <div><p className="biz-small"><Link className="biz-link" href={setup}>Setup</Link></p><h2 style={{ fontSize: 24, lineHeight: "32px" }}>Ask for more data</h2></div>
        {requests.length > 0 && (
          <section className="biz-panel">
            <h2>Asked so far</h2>
            {requests.map((r) => (
              <div className="biz-item" key={r.id}>
                <div className="grow">
                  <h3>{r.keys.map(itemName).join(", ")}</h3>
                  <p className="biz-small biz-muted">{r.yes} said yes, {r.no} said no{r.withdrawnAt === null ? `, ${r.waiting} not yet` : ""} · <When at={r.createdAt} day /></p>
                </div>
                {r.withdrawnAt === null ? <ActionButton action={withdrawMore} hidden={{ request: r.id }} label="Stop asking" confirm="Those who said yes keep sharing. Stop asking the others?" className="biz-btn small quiet" /> : <span className="biz-small biz-muted">Stopped</span>}
              </div>
            ))}
          </section>
        )}
        {isOver(c) || d.cadence !== "ongoing" || people.length === 0 ? (
          <p className="biz-msg">{isOver(c) ? "This collection is closed." : people.length === 0 ? "Nobody is connected yet, so there is nobody to ask." : "People sent this collection one copy. Create a new collection to ask for more."}</p>
        ) : (
          <MoreForm collection={c.publicId} shared={[...d.types, ...d.daily]} people={people.length} />
        )}
      </div>
    </Console>
  );
}
