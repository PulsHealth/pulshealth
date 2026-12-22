import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";

import { addWebhook, removeWebhook, replaceApiKey, testWebhook } from "@/app/business/actions";
import { ActionButton, ActionForm, CopyButton, KeepOutcome, Refresh, When } from "@/components/business/client";
import { Console } from "@/components/business/Frame";
import { isReady, listCollections } from "@/lib/business/collections";
import { requireBusiness } from "@/lib/business/config";
import { EVENTS } from "@/lib/business/events";
import { listMembers, memberJson } from "@/lib/business/members";
import { read, requireStaff } from "@/lib/business/staff";
import { webhookSecret } from "@/lib/business/tokens";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Developers — PulsHealth" };

export default async function DevelopersPage() {
  const page = await requireStaff();
  const { org } = page;
  if (!isReady(org)) redirect("/business/agreement");
  const config = requireBusiness();
  const { collections, key, hooks, deliveries, first } = await read(page, async (q) => ({
    collections: await listCollections(q),
    key: (await q<{ last4: string; last_used_at: Date | null }>("SELECT last4, last_used_at FROM api_keys WHERE revoked_at IS NULL"))[0],
    hooks: await q<{ id: string; url: string }>("SELECT id, url FROM webhooks ORDER BY created_at"),
    deliveries: await q<{ id: string; created_at: Date; type: string; payload: { member: { name: string | null; ref: string | null; id: string } }; attempts: number; delivered_at: Date | null; next_at: Date | null; last_result: string | null }>(
      `SELECT d.id, d.created_at, e.type, d.payload, d.attempts, d.delivered_at, d.next_at, d.last_result FROM deliveries d JOIN events e ON e.id = d.event_id
        ORDER BY d.created_at DESC LIMIT 15`),
    first: (await listMembers(q, null, { limit: 1, offset: 0 })).members[0],
  }));
  const example = first
    ? memberJson(first)
    : { id: "mem_4F7K2M9QXW3T", ref: "c-1042", name: "Marco Vidal", status: "check_access", lastCheckIn: 1797857280000, lastSent: 1797857280000, types: [{ type: "HKQuantityTypeIdentifierBodyMass", access: "probably_off", lastSent: 1797080700000 }], fixUrl: `${config.base}/fix/…` };
  const at = collections.find((c) => c.id === first?.collectionId) ?? collections[0];
  const path = `/v1/collections/${at?.publicId ?? "col_…"}/members/${first?.ref ?? first?.publicId ?? "c-1042"}`;

  return (
    <Console org={org} collections={collections} tab="developers">
      <Refresh />
      <div>
        <h1>Developers</h1>
        <p className="biz-lead">Show connection status in your own app. Health values are never included. <Link className="biz-link" href="/business/docs">Read the documentation</Link></p>
      </div>
      <div className="biz-cols" style={{ alignItems: "flex-start" }}>
        <div className="biz-stack" style={{ flex: "1 1 460px" }}>
          <section className="biz-panel biz-stack">
            <h2>API key</h2>
            {key ? <p><span className="biz-mono">puls_live_••••••••{key.last4}</span><span className="biz-muted"> · {key.last_used_at ? <>last used <When at={key.last_used_at.getTime()} /></> : "not used yet"}</span></p> : <p className="biz-muted">You have no key yet.</p>}
            <p className="biz-small biz-muted">It can manage people and invitations. It cannot read health data. It is shown once.</p>
            <KeepOutcome copyValue="Copy key">
              <div>{key ? <ActionButton key="replace" action={replaceApiKey} label="Replace" confirm="The old key stops working at once. Replace it?" className="biz-btn" /> : <ActionButton key="create" action={replaceApiKey} label="Create a key" className="biz-btn primary" />}</div>
            </KeepOutcome>
          </section>
          {collections.length > 0 && (
            <section className="biz-panel flush">
              <h2 style={{ padding: "16px 14px 4px" }}>Your collections</h2>
              <table className="biz-table"><tbody>{collections.map((c) => <tr key={c.id}><th scope="row">{c.title}<div className="biz-mono biz-small biz-muted" style={{ fontWeight: 400 }}>{c.publicId}</div></th><td className="right"><CopyButton text={c.publicId} label="Copy ID" /></td></tr>)}</tbody></table>
            </section>
          )}
          <section className="biz-panel biz-stack">
            <div className="biz-row" style={{ justifyContent: "space-between" }}><h2>Status of one person</h2><Link className="biz-link biz-small" href="/business/docs#status">Every status</Link></div>
            <pre className="biz-code">{`curl ${config.base}${path} \\\n  -H "Authorization: Bearer puls_live_…"`}</pre>
            <pre className="biz-code" style={{ maxHeight: 420, overflowY: "auto" }}>{JSON.stringify(example, null, 2)}</pre>
          </section>
        </div>
        <div className="biz-stack" style={{ flex: "1 1 400px" }}>
          <section className="biz-panel biz-stack">
            <h2>Webhooks</h2>
            {hooks.map((h) => (
              <div key={h.id} className="biz-stack" style={{ gap: 8, borderBottom: "1px solid var(--border)", paddingBottom: 14 }}>
                <span className="biz-mono">{h.url}</span>
                <div className="biz-row" style={{ gap: 8 }}>
                  <CopyButton text={webhookSecret(config.secret, h.id)} label="Copy signing secret" />
                  <ActionButton action={testWebhook} hidden={{ webhook: h.id }} label="Send a test" />
                  <ActionButton action={removeWebhook} hidden={{ webhook: h.id }} label="Remove" confirm="Remove it?" className="biz-btn small danger" />
                </div>
              </div>
            ))}
            {hooks.length < 5 && (
              <ActionForm action={addWebhook} submit="Add webhook" tone="">
                <label className="biz-field"><span>Address</span><input className="biz-input" type="url" name="url" required maxLength={500} placeholder="https://example.com/hooks/puls" /></label>
              </ActionForm>
            )}
            <details>
              <summary className="biz-link" style={{ cursor: "pointer" }}>Every event</summary>
              <table className="biz-table"><tbody>{EVENTS.map(([e, meaning]) => <tr key={e}><td className="biz-mono" style={{ color: "var(--fg)" }}>{e}</td><td>{meaning}</td></tr>)}</tbody></table>
            </details>
          </section>
          <section className="biz-panel flush">
            <h2 style={{ padding: "16px 14px 4px" }}>Recent deliveries</h2>
            {deliveries.length === 0 ? <p className="biz-muted" style={{ padding: "4px 14px 16px" }}>Nothing sent yet.</p> : (
              <div className="biz-scroll">
                <table className="biz-table">
                  <thead><tr><th scope="col">Time</th><th scope="col">Event</th><th scope="col">Person</th><th scope="col">Result</th></tr></thead>
                  <tbody>
                    {deliveries.map((d) => (
                      <tr key={d.id}>
                        <td className="nowrap"><When at={d.created_at.getTime()} /></td>
                        <td className="biz-mono">{d.type}</td>
                        <td>{d.payload.member.name ?? d.payload.member.ref ?? d.payload.member.id}</td>
                        <td>{d.delivered_at ? (d.attempts > 1 ? `Delivered on try ${d.attempts}` : "Delivered") : d.last_result ? `${d.last_result}${d.next_at ? ", will retry" : ", gave up"}` : "Sending"}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </section>
        </div>
      </div>
    </Console>
  );
}
