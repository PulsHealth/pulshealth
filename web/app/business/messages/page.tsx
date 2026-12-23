import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";

import { removeMessage } from "@/app/business/actions";
import { ActionButton, When } from "@/components/business/client";
import { Console } from "@/components/business/Frame";
import { MessageForm } from "@/components/business/MessageForm";
import { param } from "@/lib/accounts/messages";
import { isReady } from "@/lib/business/collections";
import { readGroups, startWith } from "@/lib/business/groups";
import { listMessages } from "@/lib/business/inbox";
import { read, requireStaff } from "@/lib/business/staff";
import { persons } from "@/lib/business/surveys";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Messages — PulsHealth" };
const PER_PAGE = 20;

export default async function MessagesPage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const staff = await requireStaff();
  if (!isReady(staff.org)) redirect("/business/agreement");
  const search = await searchParams;
  const at = Math.max(1, Math.min(100_000, Number.parseInt(param(search.page) ?? "1", 10) || 1));
  const [{ collections, groups }, sent] = await read(staff, async (q) => [await readGroups(q), await listMessages(q, PER_PAGE, (at - 1) * PER_PAGE)] as const);
  const anyone = groups.some((g) => g.people.length > 0);
  const titleOf = (id: string) => collections.find((c) => c.id === id)?.title;
  const start = anyone ? startWith(groups, param(search.to)) : null;
  return (
    <Console org={staff.org} collections={collections} tab="messages">
      <div><h1>Messages</h1><p className="biz-lead">Write to the people who share with you.</p></div>
      <div className="biz-column">
        {start ? <MessageForm key={param(search.to)} groups={groups} initial={start} /> : <section className="biz-panel"><p className="biz-muted">Nobody has joined yet. <Link className="biz-link" href={groups[0] ? `/business/c/${groups[0].id}/invite` : "/business/collections"}>Invite people</Link></p></section>}
        {sent.total > 0 && (
          <section className="biz-panel">
            <h2>Sent</h2>
            {sent.messages.map((m) => (
              <div className="biz-item" key={m.id} style={{ alignItems: "flex-start" }}>
                <div className="grow">
                  <p style={{ whiteSpace: "pre-wrap", overflowWrap: "anywhere" }}>{m.text}</p>
                  <p className="biz-small biz-muted">{m.everyone ? `Everyone, ${persons(Number(m.to))}` : typeof m.to === "number" ? persons(m.to) : m.to}{collections.length > 1 && ` · ${titleOf(m.collectionId)}`} · <When at={m.sentAt} /></p>
                </div>
                <ActionButton action={removeMessage} hidden={{ message: m.id }} label="Delete" confirm="It also goes from their iPhones. Delete it?" className="biz-btn small quiet" />
              </div>
            ))}
            {sent.total > PER_PAGE && (
              <div className="biz-row biz-small" style={{ justifyContent: "flex-end", paddingTop: 12 }}>
                {at > 1 && <Link className="biz-link" href={`/business/messages?page=${at - 1}`}>Newer</Link>}
                {at * PER_PAGE < sent.total && <Link className="biz-link" href={`/business/messages?page=${at + 1}`}>Older</Link>}
              </div>
            )}
          </section>
        )}
      </div>
    </Console>
  );
}
