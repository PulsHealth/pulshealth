import type { Metadata } from "next";
import Link from "next/link";

import { Refresh } from "@/components/business/client";
import { Console } from "@/components/business/Frame";
import { DailyChart, NeedsHelp, OverviewStats, peopleHref, PeopleTable, readPeopleQuery, ToApprove } from "@/components/business/People";
import { BarChart } from "@/components/business/parts";
import { isOver } from "@/lib/business/collections";
import { listMembers, overview } from "@/lib/business/members";
import { read, requireCollectionPage } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "People — PulsHealth" };

const n = (v: number) => v.toLocaleString("en-US");

export default async function PeoplePage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const page = await requireCollectionPage((await params).id);
  const { org, collection: c, collections } = page;
  const query = readPeopleQuery(await searchParams);
  const [o, list, help, asked] = await read(page, async (q) => [
    await overview(q, c.id),
    await listMembers(q, c.id, query),
    await listMembers(q, c.id, { filter: "help", limit: 4, offset: 0 }),
    await listMembers(q, c.id, { filter: "asked", limit: 5, offset: 0 }),
  ] as const);
  const base = `/business/c/${c.publicId}/people`;

  return (
    <Console
      org={org}
      collections={collections}
      current={c}
      tab="people"
      actions={<><a className="biz-btn quiet" href={`/api/business/export?c=${c.publicId}`} download>Export list</a>{!isOver(c) && <Link className="biz-btn primary" href={`/business/c/${c.publicId}/invite`}>Invite people</Link>}</>}
    >
      <Refresh />
      {isOver(c) && <p className="biz-msg">This collection is closed. Phones have stopped sending.</p>}
      {!isOver(c) && <ToApprove o={o} asked={asked.members} collections={[c]} all={peopleHref(base, { filter: "asked" })} />}
      <OverviewStats o={o} sent={c.definition.cadence === "once"} />
      <div className="biz-cols">
        <NeedsHelp o={o} help={help.members} business={org.name} collections={[c]} all={peopleHref(base, { filter: "help" })} />
        <DailyChart o={o} />
      </div>
      {o.counts.all > 100 && (
        <section className="biz-panel">
          <div className="biz-row" style={{ justifyContent: "space-between", marginBottom: 12 }}><h2>Joined in total</h2><span className="biz-small biz-muted">By week</span></div>
          <div style={{ maxWidth: 440 }}><BarChart points={o.joined.map((j) => ({ day: j.week, value: j.total }))} format={(v) => n(Math.round(v))} label="People who joined, in total, each week for 12 weeks" /></div>
        </section>
      )}
      <PeopleTable o={o} list={list} query={query} base={base} collections={[c]} codes={c.definition.known === "code"} invite={`/business/c/${c.publicId}/invite`} />
    </Console>
  );
}
