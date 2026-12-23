import type { Metadata } from "next";
import { redirect } from "next/navigation";

import { Refresh } from "@/components/business/client";
import { Console } from "@/components/business/Frame";
import { OverviewStats, peopleHref, PeopleTable, readPeopleQuery, ToApprove } from "@/components/business/People";
import { isReady, listCollections } from "@/lib/business/collections";
import { listMembers, overview } from "@/lib/business/members";
import { read, requireStaff } from "@/lib/business/staff";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "People — PulsHealth" };

/** Everyone, across the collections still running. */
export default async function EveryonePage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const staff = await requireStaff();
  if (!isReady(staff.org)) redirect("/business/agreement");
  const query = readPeopleQuery(await searchParams);
  const [collections, o, list, asked] = await read(staff, async (q) => [await listCollections(q), await overview(q, null), await listMembers(q, null, query), await listMembers(q, null, { filter: "asked", limit: 5, offset: 0 })] as const);
  return (
    <Console org={staff.org} collections={collections} tab="people">
      <Refresh />
      <div>
        <h1>People</h1>
        <p className="biz-lead">Everyone in your open collections.</p>
      </div>
      <ToApprove o={o} asked={asked.members} collections={collections} all={peopleHref("/business/people", { filter: "asked" })} />
      <OverviewStats o={o} />
      <PeopleTable o={o} list={list} query={query} base="/business/people" collections={collections} invite="/business/collections" />
    </Console>
  );
}
