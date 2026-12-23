import Link from "next/link";

import { param } from "@/lib/accounts/messages";
import type { Collection } from "@/lib/business/collections";
import { requireBusiness } from "@/lib/business/config";
import { helpFor, helpMessage } from "@/lib/business/help";
import { type Filter, FILTERS, fixUrl, type Member, type Overview, type Page } from "@/lib/business/members";
import { NEEDS_HELP, STATUS_LABELS, STATUS_MEANINGS } from "@/lib/business/status";
import { memberAction } from "@/app/business/actions";
import { ActionButton, CopyButton, When } from "./client";
import { Avatar, BarChart, size, Spark, Stat, StatusMark } from "./parts";

// The people of one collection, or of all of a business's: the same numbers,
// help list and table on Home, People and a collection's own page.

const PER_PAGE = 12;
const LABELS: Record<Filter, string> = { all: "All", help: "Need help", active: "Active", paused: "Paused", waiting: "Waiting for data", asked: "To approve", gone: "Left" };
const n = (v: number) => v.toLocaleString("en-US");

export interface PeopleQuery {
  filter: Filter;
  search: string;
  page: number;
  limit: number;
  offset: number;
}
export function readPeopleQuery(search: Record<string, string | string[] | undefined>): PeopleQuery {
  const wanted = param(search.show) as Filter;
  const page = Math.max(1, Math.min(100_000, Number.parseInt(param(search.page) ?? "1", 10) || 1));
  return { filter: FILTERS.includes(wanted) ? wanted : "all", search: (param(search.q) ?? "").slice(0, 80), page, limit: PER_PAGE, offset: (page - 1) * PER_PAGE };
}
export function peopleHref(base: string, q: Partial<Pick<PeopleQuery, "filter" | "search" | "page">>): string {
  const query = new URLSearchParams({
    ...(q.filter && q.filter !== "all" ? { show: q.filter } : {}),
    ...(q.search ? { q: q.search } : {}),
    ...(q.page && q.page > 1 ? { page: String(q.page) } : {}),
  }).toString();
  return query ? `${base}?${query}` : base;
}
const personHref = (collections: Collection[], m: Member) => `/business/c/${collections.find((c) => c.id === m.collectionId)?.publicId}/people/${m.publicId}`;

export function OverviewStats({ o, sent = false }: { o: Overview; sent?: boolean }) {
  return (
    <div className="biz-row" style={{ alignItems: "stretch" }}>
      <Stat label={sent ? "Sent" : "Active"} value={n(o.counts.active)} note={`of ${n(o.counts.all)}${o.invited > 0 ? `, ${n(o.invited)} invited` : ""}`} />
      <Stat label="Need help" value={n(o.counts.help)} />
      <Stat label="Last received" value={<When at={o.lastSentAt} />} />
      <Stat label="Received this week" value={size(o.weekBytes)} note={`${n(o.weekRecords)} records`} />
    </div>
  );
}

export function DailyChart({ o }: { o: Overview }) {
  return (
    <section className="biz-panel" style={{ flex: "2 1 340px" }}>
      <div className="biz-row" style={{ justifyContent: "space-between", marginBottom: 12 }}><h2>Received each day</h2><span className="biz-small biz-muted">Last 30 days</span></div>
      <BarChart points={o.days.map((d) => ({ day: d.day, value: d.bytes }))} format={size} label="Data received each day for the last 30 days" />
    </section>
  );
}

/** People who joined by the link for everyone, and get nothing to send with until someone here says yes. */
export function ToApprove({ o, asked, collections, all }: { o: Overview; asked: Member[]; collections: Collection[]; all: string }) {
  if (o.counts.asked === 0) return null;
  return (
    <section className="biz-panel" style={{ borderColor: "var(--accent)" }}>
      <h2>Waiting for you to approve</h2>
      <p className="biz-muted" style={{ paddingBottom: 10 }}>Nothing is sent until you do. They typed this themselves, and PulsHealth has not checked it.</p>
      {asked.map((m) => (
        <div className="biz-item" key={m.id} style={{ flexWrap: "wrap" }}>
          <Avatar label={m.label} />
          <div className="grow">
            <div><Link href={personHref(collections, m)} style={{ fontWeight: 600, textDecoration: "none", overflowWrap: "anywhere" }}>{m.label}</Link></div>
            <div className="biz-small biz-muted" style={{ overflowWrap: "anywhere" }}>{m.email && m.email !== m.label && <>{m.email} · </>}Asked <When at={m.joinedAt} />{collections.length > 1 && <> · {collections.find((c) => c.id === m.collectionId)?.title}</>}</div>
          </div>
          <Decide member={m.id} />
        </div>
      ))}
      {o.counts.asked > asked.length && <p style={{ paddingTop: 10 }}><Link className="biz-link" href={all}>See all {n(o.counts.asked)}</Link></p>}
    </section>
  );
}
export function Decide({ member }: { member: string }) {
  return (
    <div className="biz-row">
      <ActionButton action={memberAction} hidden={{ member, change: "approve" }} label="Approve" className="biz-btn small primary" />
      <ActionButton action={memberAction} hidden={{ member, change: "remove" }} label="Turn down" confirm="They cannot use this link again. Turn them down?" />
    </div>
  );
}

/** Who needs help: by name, or by reason once there are too many to read. */
export function NeedsHelp({ o, help, business, collections, all }: { o: Overview; help: Member[]; business: string; collections: Collection[]; all: string }) {
  const large = o.counts.all > 100;
  const config = requireBusiness();
  return (
    <section className="biz-panel" style={{ flex: "3 1 440px" }}>
      <h2>Needs help</h2>
      {o.counts.help === 0 && <p className="biz-muted" style={{ paddingTop: 10 }}>{o.counts.all === 0 ? "Nobody has joined yet." : o.counts.all === o.counts.waiting ? "Nobody. We are waiting for the first data." : "Nobody. Everyone is connected."}</p>}
      {large
        ? NEEDS_HELP.filter((s) => o.byStatus[s]).map((s) => (
            <div className="biz-item" key={s}>
              <strong style={{ minWidth: 48 }}>{n(o.byStatus[s]!)}</strong>
              <div className="grow"><h3>{STATUS_LABELS[s]}</h3><div className="biz-small biz-muted">{STATUS_MEANINGS[s]}</div></div>
            </div>
          ))
        : help.map((m) => <Help key={m.id} m={m} fix={fixUrl(config, m.id)} business={business} href={personHref(collections, m)} />)}
      {o.counts.help > 0 && (large || o.counts.help > help.length) && <p style={{ paddingTop: 10 }}><Link className="biz-link" href={all}>See all {n(o.counts.help)}</Link></p>}
    </section>
  );
}

/** With more than one collection, says which one each person is in. */
export function PeopleTable({ o, list, query, base, collections, codes = false, invite }: { o: Overview; list: Page; query: PeopleQuery; base: string; collections: Collection[]; codes?: boolean; invite: string }) {
  const { filter: show, search: find, page: at } = query;
  const link = (part: Partial<PeopleQuery>) => peopleHref(base, { filter: show, search: find, ...part });
  const pages = Math.max(1, Math.ceil(list.total / PER_PAGE));
  const several = collections.length > 1;
  return (
      <section className="biz-panel flush">
        <div className="biz-tablehead">
          <h2>People</h2>
          <div className="biz-row" style={{ gap: 6, flex: "1 1 260px" }}>
            {FILTERS.filter((f) => f === "all" || f === show || o.counts[f] > 0).map((f) => <Link key={f} className="biz-pill" aria-current={f === show} href={link({ filter: f, page: 1 })}>{LABELS[f]} {n(o.counts[f])}</Link>)}
          </div>
          <form action={base}>
            {show !== "all" && <input type="hidden" name="show" value={show} />}
            <input className="biz-input" type="search" name="q" defaultValue={find} placeholder={codes ? "Find a code" : "Name, email or your ID"} aria-label="Search people" style={{ width: 200, minHeight: 40 }} />
          </form>
        </div>
        <div className="biz-scroll">
          <table className="biz-table" style={{ minWidth: 860 }}>
            <thead><tr><th scope="col">{codes ? "Code" : "Person"}</th>{several && <th scope="col">Collection</th>}<th scope="col">Status</th><th scope="col">Last sent</th><th scope="col">Data types</th><th scope="col">Last 14 days</th><th scope="col" className="right">This week</th></tr></thead>
            <tbody>
              {list.members.map((m) => (
                <tr key={m.id}>
                  <th scope="row"><Link href={personHref(collections, m)}>{m.label}</Link>{m.email && m.email !== m.label && <div className="biz-small biz-muted" style={{ fontWeight: 400, overflowWrap: "anywhere" }}>{m.email}</div>}{m.ref && m.ref !== m.label && <div className="biz-mono biz-small biz-muted" style={{ fontWeight: 400 }}>{m.ref}</div>}</th>
                  {several && <td>{collections.find((c) => c.id === m.collectionId)?.title}</td>}
                  <td><StatusMark status={m.status} />{!m.covered && show !== "gone" && m.status !== "asked" && <div className="biz-small biz-muted">Own plan’s limits</div>}</td>
                  <td className="nowrap"><When at={m.lastSentAt} /></td>
                  <td className="nowrap">{m.types.filter((t) => t.access === "ok").length} of {m.types.length}</td>
                  <td><Spark values={m.days} label={`Sent on ${m.days.filter((d) => d > 0).length} of the last 14 days`} /></td>
                  <td className="right nowrap">{n(m.weekRecords)} records<span className="biz-muted"> · {size(m.weekBytes)}</span></td>
                </tr>
              ))}
              {list.members.length === 0 && (
                <tr><td colSpan={several ? 7 : 6} style={{ padding: 28, textAlign: "center" }}>{o.counts.all === 0 && !find ? <>Nobody has joined yet. <Link className="biz-link" href={invite}>Invite people</Link></> : "Nobody matches."}</td></tr>
              )}
            </tbody>
          </table>
        </div>
        <div className="biz-tablefoot">
          <span className="biz-row">
            {list.total > PER_PAGE ? `${n((at - 1) * PER_PAGE + 1)} to ${n(Math.min(at * PER_PAGE, list.total))} of ${n(list.total)}` : list.total === 1 ? "1 person" : `${n(list.total)} people`}
            {at > 1 && <Link className="biz-link" href={link({ page: at - 1 })}>Previous</Link>}
            {at < pages && <Link className="biz-link" href={link({ page: at + 1 })}>Next</Link>}
          </span>
          <span>Health values never appear here.</span>
        </div>
      </section>
  );
}

function Help({ m, fix, business, href }: { m: Member; fix: string; business: string; href: string }) {
  const h = helpFor(m);
  return (
    <div className="biz-item">
      <Avatar label={m.label} />
      <div className="grow">
        <div><Link href={href} style={{ fontWeight: 600, textDecoration: "none" }}>{m.label}</Link><span className="biz-soft">: {h.short}</span></div>
        <div className="biz-small biz-muted">{h.why}</div>
      </div>
      {h.forPerson ? <CopyButton text={helpMessage(m, business, fix)} label="Copy fix-it message" /> : <Link className="biz-btn small" href={href}>Details</Link>}
    </div>
  );
}
