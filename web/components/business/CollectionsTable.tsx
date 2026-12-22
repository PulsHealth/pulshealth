import Link from "next/link";

import { type Collection, isOver } from "@/lib/business/collections";
import type { CollectionCounts } from "@/lib/business/members";
import { When } from "./client";

const n = (v: number) => v.toLocaleString("en-US");

export function ServerMark({ c }: { c: Collection }) {
  return <span className={`biz-status ${c.serverResult === "ok" ? "good" : c.serverResult ? "help" : ""}`}><i aria-hidden="true" />{c.serverResult === "ok" ? "Connected" : c.serverResult ? "Not connected" : "Not tested yet"}</span>;
}

export function CollectionsTable({ collections, counts }: { collections: Collection[]; counts: Map<string, CollectionCounts> }) {
  return (
    <div className="biz-scroll">
      <table className="biz-table" style={{ minWidth: 720 }}>
        <thead><tr><th scope="col">Collection</th><th scope="col">People</th><th scope="col">Need help</th><th scope="col">Last received</th><th scope="col">Your server</th><th scope="col"><span className="biz-trap">Invite</span></th></tr></thead>
        <tbody>
          {collections.map((c) => {
            const has = counts.get(c.id);
            const over = isOver(c);
            return (
              <tr key={c.id}>
                <th scope="row"><Link href={`/business/c/${c.publicId}/people`}>{c.title}</Link>{over ? <div className="biz-small biz-muted" style={{ fontWeight: 400 }}>Closed</div> : c.endsAt !== null && <div className="biz-small biz-muted" style={{ fontWeight: 400 }}>Ends <When at={c.endsAt} day /></div>}</th>
                <td>{n(has?.people ?? 0)}</td>
                <td>{!over && has?.help ? <span className="biz-status help"><i aria-hidden="true" />{n(has.help)}</span> : "0"}</td>
                <td className="nowrap"><When at={has?.lastSentAt ?? null} /></td>
                <td>{over ? "" : <Link href={`/business/c/${c.publicId}/collected#server`} style={{ textDecoration: "none" }}><ServerMark c={c} /></Link>}</td>
                <td className="right">{!over && <Link className="biz-btn small" href={`/business/c/${c.publicId}/invite`}>Invite</Link>}</td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}
