import type { Metadata } from "next";

import { endCollection, replaceServerKey, testConnection } from "@/app/business/actions";
import { ActionButton, ActionForm, CopyButton, When } from "@/components/business/client";
import { CollectionForm } from "@/components/business/CollectionForm";
import { Console } from "@/components/business/Frame";
import { OrgTile } from "@/components/business/OrgTile";
import { RemindersForm } from "@/components/business/RemindersForm";
import { isOver, serverKey } from "@/lib/business/collections";
import { requireBusiness } from "@/lib/business/config";
import { requireCollectionPage } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Setup — PulsHealth" };

export default async function CollectedPage({ params }: { params: Promise<{ id: string }> }) {
  const { org, collection: c, collections } = await requireCollectionPage((await params).id);
  const hidden = { collection: c.publicId };
  const key = serverKey(requireBusiness(), c);
  const over = isOver(c);
  return (
    <Console org={org} collections={collections} current={c} tab="collected">
      {over && <p className="biz-msg">This collection is closed. Phones have stopped sending. The list of people is deleted 30 days after it closed.</p>}
      {!over && (
        <section className="biz-panel biz-stack" id="server">
          <div className="biz-between">
            <div>
              <h2>Connect your server</h2>
              <p className="biz-muted">The key tells your server which iPhones to let in. You add it once.</p>
            </div>
            <span className={`biz-status ${c.serverResult === "ok" ? "good" : c.serverResult ? "help" : ""}`}><i aria-hidden="true" />{c.serverResult === "ok" ? <>Connected, checked <When at={c.serverCheckedAt} /></> : c.serverResult ? "Not connected" : "Not tested yet"}</span>
          </div>
          <p className="biz-soft">1. Copy this line into the .env file on your server.</p>
          <div className="biz-row"><code className="biz-code wrap" style={{ flex: "1 1 320px" }}>{`PULS_COLLECTION_KEYS=${key}`}</code><CopyButton text={`PULS_COLLECTION_KEYS=${key}`} className="biz-btn" /></div>
          <p className="biz-soft">2. Restart your server.</p>
          <p className="biz-soft">3. Test the connection.</p>
          <div className="biz-row" style={{ alignItems: "flex-start" }}>
            <ActionForm action={testConnection} hidden={hidden} submit="Test the connection" />
            <ActionButton action={replaceServerKey} hidden={hidden} label="Replace the key" confirm="Phones switch at their next check-in. Until then keep both keys on your server with a comma between them. Replace it?" className="biz-btn quiet" />
          </div>
          <p className="biz-small biz-muted">Not using the PulsHealth server? <a className="biz-link" href="/business/docs#server" target="_blank">Add the key to your own code</a></p>
        </section>
      )}
      {!over && (
        <CollectionForm
          key={c.publicId}
          publicId={c.publicId}
          initial={{ title: c.title, serverUrl: c.serverUrl, definition: c.definition, ethicsRef: c.ethicsRef, endsAt: c.endsAt }}
          business={org.name}
          tile={<OrgTile org={org} size={56} />}
          organization={org.plan === "organization"}
          locked={c.members > 0}
        />
      )}
      {!over && c.definition.cadence === "ongoing" && (
        <section className="biz-panel biz-stack" id="reminders">
          <div><h2>Reminders</h2><p className="biz-muted">A notification on their iPhone. Each person can turn it off there.</p></div>
          <RemindersForm collection={c.publicId} initial={c.reminders} />
        </section>
      )}
      {!over && (
        <section className="biz-panel biz-between" style={{ alignItems: "center" }}>
          <div><h2>Close this collection</h2><p className="biz-muted">Every phone stops sending. What your server has stays.</p></div>
          <ActionButton action={endCollection} hidden={hidden} label="Close collection" confirm="This cannot be undone. Close it?" className="biz-btn small danger" />
        </section>
      )}
    </Console>
  );
}
