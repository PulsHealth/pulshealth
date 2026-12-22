import type { Metadata } from "next";

import { endCollection, replaceServerKey, testConnection } from "@/app/business/actions";
import { ActionButton, ActionForm, CopyButton, When } from "@/components/business/client";
import { CollectionForm } from "@/components/business/CollectionForm";
import { Console, OrgTile } from "@/components/business/Frame";
import { isOver, serverKey } from "@/lib/business/collections";
import { requireBusiness } from "@/lib/business/config";
import { requireCollectionPage } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "What is collected — PulsHealth" };

export default async function CollectedPage({ params }: { params: Promise<{ id: string }> }) {
  const { org, collection: c, collections } = await requireCollectionPage((await params).id);
  const hidden = { collection: c.publicId };
  const key = serverKey(requireBusiness(), c);
  const over = isOver(c);
  return (
    <Console org={org} collections={collections} current={c} tab="collected">
      <div className="biz-between">
        <h1>What is collected</h1>
        {!over && <ActionButton action={endCollection} hidden={hidden} label="Close collection" confirm="Every phone stops sending, and this cannot be undone. Close it?" className="biz-btn small danger" />}
      </div>
      {over && <p className="biz-msg">This collection is closed. Phones have stopped sending. The list of people is deleted 30 days after it closed.</p>}
      {!over && (
        <section className="biz-panel biz-stack" id="server">
          <div className="biz-between">
            <div>
              <h2>Your server’s key</h2>
              <p className="biz-muted">Put it on your server once. It proves that a phone belongs to this collection, so you never keep a list of tokens.</p>
            </div>
            <span className={`biz-status ${c.serverResult === "ok" ? "good" : c.serverResult ? "help" : ""}`}><i aria-hidden="true" />{c.serverResult === "ok" ? <>Connected, checked <When at={c.serverCheckedAt} /></> : c.serverResult ? "Not connected" : "Not tested yet"}</span>
          </div>
          <div className="biz-row"><code className="biz-code wrap" style={{ flex: "1 1 320px" }}>{`PULS_COLLECTION_KEYS=${key}`}</code><CopyButton text={`PULS_COLLECTION_KEYS=${key}`} className="biz-btn" /></div>
          <p className="biz-small biz-muted">On the PulsHealth server, add this line to its .env and restart it. <a className="biz-link" href="/business/docs#server" target="_blank">Using a server of your own</a></p>
          <div className="biz-row" style={{ alignItems: "flex-start" }}>
            <ActionForm action={testConnection} hidden={hidden} submit="Test the connection" />
            <ActionButton action={replaceServerKey} hidden={hidden} label="Replace the key" confirm="Phones move to the new key at their next check-in. Until then, keep both on your server, separated by a comma. Replace it?" className="biz-btn quiet" />
          </div>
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
    </Console>
  );
}
