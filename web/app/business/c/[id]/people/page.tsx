import type { Metadata } from "next";
import Link from "next/link";

import { CopyButton, Refresh, When } from "@/components/business/client";
import { Console } from "@/components/business/Frame";
import { Avatar, BarChart, size, Spark, Stat, StatusMark } from "@/components/business/parts";
import { param } from "@/lib/accounts/messages";
import { isOver } from "@/lib/business/collections";
import { requireBusiness } from "@/lib/business/config";
import { FILTERS, type Filter, fixUrl, listMembers, type Member, overview } from "@/lib/business/members";
import { helpFor, helpMessage } from "@/lib/business/help";
import { read, requireCollectionPage } from "@/lib/business/staff";
import { NEEDS_HELP, STATUS_LABELS, STATUS_MEANINGS } from "@/lib/business/status";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "People — PulsHealth" };

const PER_PAGE = 12;
const LABELS: Record<Filter, string> = { all: "All", help: "Need help", active: "Active", paused: "Paused", waiting: "Waiting", gone: "Left" };
const n = (v: number) => v.toLocaleString("en-US");

export default async function PeoplePage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const page = await requireCollectionPage((await params).id);
  const { org, collection: c, collections } = page;
  const search = await searchParams;
  const wanted = param(search.show) as Filter;
  const show: Filter = FILTERS.includes(wanted) ? wanted : "all";
  const find = (param(search.q) ?? "").slice(0, 80);
  const at = Math.max(1, Math.min(100_000, Number.parseInt(param(search.page) ?? "1", 10) || 1));
  const [o, list, help] = await read(page, async (q) => [
    await overview(q, c.id),
    await listMembers(q, c.id, { filter: show, search: find, limit: PER_PAGE, offset: (at - 1) * PER_PAGE }),
    await listMembers(q, c.id, { filter: "help", limit: 4, offset: 0 }),
  ] as const);
  const codes = c.definition.known === "code";
  const large = o.counts.all > 100;
  const link = (part: Record<string, string>) => {
    const query = new URLSearchParams({ ...(show !== "all" ? { show } : {}), ...(find ? { q: find } : {}), ...part });
    return `/business/c/${c.publicId}/people?${query}`;
  };
  const config = requireBusiness();
  const pages = Math.max(1, Math.ceil(list.total / PER_PAGE));

  return (
    <Console org={org} collections={collections} current={c} tab="people">
      <Refresh />
      <div className="biz-between">
        <div>
          <h1 style={{ overflowWrap: "anywhere" }}>{c.title}</h1>
          <p className="biz-lead">
            {isOver(c) ? "Closed. " : ""}
            {o.counts.all === 1 ? "1 person" : `${n(o.counts.all)} people`}. Everything goes to your server at {new URL(c.serverUrl).host}.
          </p>
        </div>
        <div className="biz-row">
          <a className="biz-btn quiet" href={`/api/business/export?c=${c.publicId}`} download>Export list</a>
          <Link className="biz-btn primary" href={`/business/c/${c.publicId}/invite`}>Invite people</Link>
        </div>
      </div>

      <div className="biz-row" style={{ alignItems: "stretch" }}>
        <Stat label={c.definition.cadence === "once" ? "Sent" : "Active"} value={n(o.counts.active)} note={`of ${n(o.counts.all)}${o.invited > 0 ? `, ${n(o.invited)} invited` : ""}`} />
        <Stat label="Need help" value={n(o.counts.help)} />
        <Stat label="Last received" value={<When at={o.lastSentAt} />} />
        <Stat label="Received this week" value={size(o.weekBytes)} note={`${n(o.weekRecords)} records`} />
      </div>

      <div className="biz-cols">
        <section className="biz-panel" style={{ flex: "3 1 440px" }}>
          <h2>Needs help</h2>
          {o.counts.help === 0 && <p className="biz-muted" style={{ paddingTop: 10 }}>{o.counts.all === 0 ? "Nobody has joined yet." : "Everyone is connected."}</p>}
          {large
            ? NEEDS_HELP.filter((s) => o.byStatus[s]).map((s) => (
                <div className="biz-item" key={s}>
                  <strong style={{ minWidth: 48 }}>{n(o.byStatus[s]!)}</strong>
                  <div className="grow"><h3>{STATUS_LABELS[s]}</h3><div className="biz-small biz-muted">{STATUS_MEANINGS[s]}</div></div>
                </div>
              ))
            : help.members.map((m) => <Help key={m.id} m={m} fix={fixUrl(config, m.id)} business={org.name} href={`/business/c/${c.publicId}/people/${m.publicId}`} />)}
          {o.counts.help > 0 && (large || o.counts.help > help.members.length) && <p style={{ paddingTop: 10 }}><Link className="biz-link" href={link({ show: "help", page: "1" })}>See all {n(o.counts.help)}</Link></p>}
        </section>
        <section className="biz-panel" style={{ flex: "2 1 340px" }}>
          <div className="biz-row" style={{ justifyContent: "space-between", marginBottom: 12 }}><h2>Received each day</h2><span className="biz-small biz-muted">Last 30 days</span></div>
          <BarChart points={o.days.map((d) => ({ day: d.day, value: d.bytes }))} format={size} label="Data received each day for the last 30 days" />
        </section>
      </div>
      {large && (
        <section className="biz-panel">
          <div className="biz-row" style={{ justifyContent: "space-between", marginBottom: 12 }}><h2>Joined in total</h2><span className="biz-small biz-muted">By week</span></div>
          <div style={{ maxWidth: 440 }}><BarChart points={o.joined.map((j) => ({ day: j.week, value: j.total }))} format={(v) => n(Math.round(v))} label="People who joined, in total, each week for 12 weeks" /></div>
        </section>
      )}

      <section className="biz-panel flush">
        <div className="biz-tablehead">
          <h2>People</h2>
          <div className="biz-row" style={{ gap: 6, flex: "1 1 260px" }}>
            {FILTERS.filter((f) => f === "all" || f === show || o.counts[f] > 0).map((f) => <Link key={f} className="biz-pill" aria-current={f === show} href={link({ show: f, page: "1" })}>{LABELS[f]} {n(o.counts[f])}</Link>)}
          </div>
          <form action={`/business/c/${c.publicId}/people`}>
            {show !== "all" && <input type="hidden" name="show" value={show} />}
            <input className="biz-input" type="search" name="q" defaultValue={find} placeholder={codes ? "Find a code" : "Name or your ID"} aria-label="Search people" style={{ width: 200, minHeight: 40 }} />
          </form>
        </div>
        <div className="biz-scroll">
          <table className="biz-table" style={{ minWidth: 860 }}>
            <thead><tr><th scope="col">{codes ? "Code" : "Person"}</th><th scope="col">Status</th><th scope="col">Last sent</th><th scope="col">Data types</th><th scope="col">Last 14 days</th><th scope="col" className="right">This week</th></tr></thead>
            <tbody>
              {list.members.map((m) => (
                <tr key={m.id}>
                  <th scope="row"><Link href={`/business/c/${c.publicId}/people/${m.publicId}`}>{m.label}</Link>{m.ref && m.ref !== m.label && <div className="biz-mono biz-small biz-muted" style={{ fontWeight: 400 }}>{m.ref}</div>}</th>
                  <td><StatusMark status={m.status} />{!m.covered && show !== "gone" && <div className="biz-small biz-muted">Own plan’s limits</div>}</td>
                  <td className="nowrap"><When at={m.lastSentAt} /></td>
                  <td className="nowrap">{m.types.filter((t) => t.access === "ok").length} of {m.types.length}</td>
                  <td><Spark values={m.days} label={`Sent on ${m.days.filter((d) => d > 0).length} of the last 14 days`} /></td>
                  <td className="right nowrap">{n(m.weekRecords)} records<span className="biz-muted"> · {size(m.weekBytes)}</span></td>
                </tr>
              ))}
              {list.members.length === 0 && (
                <tr><td colSpan={6} style={{ padding: 28, textAlign: "center" }}>{o.counts.all === 0 && !find ? <>Nobody has joined yet. <Link className="biz-link" href={`/business/c/${c.publicId}/invite`}>Invite people</Link></> : "Nobody matches."}</td></tr>
              )}
            </tbody>
          </table>
        </div>
        <div className="biz-tablefoot">
          <span className="biz-row">
            {list.total > PER_PAGE ? `${n((at - 1) * PER_PAGE + 1)} to ${n(Math.min(at * PER_PAGE, list.total))} of ${n(list.total)}` : list.total === 1 ? "1 person" : `${n(list.total)} people`}
            {at > 1 && <Link className="biz-link" href={link({ page: String(at - 1) })}>Previous</Link>}
            {at < pages && <Link className="biz-link" href={link({ page: String(at + 1) })}>Next</Link>}
          </span>
          <span>Health values never appear here. They go straight to your server.</span>
        </div>
      </section>
    </Console>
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
