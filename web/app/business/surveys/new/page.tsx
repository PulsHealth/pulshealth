import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";

import { Console } from "@/components/business/Frame";
import { SurveyForm } from "@/components/business/SurveyForm";
import { param } from "@/lib/accounts/messages";
import { isReady } from "@/lib/business/collections";
import { readGroups, startWith } from "@/lib/business/groups";
import { findSurvey } from "@/lib/business/inbox";
import { read, requireStaff } from "@/lib/business/staff";
import { hasSurveys, type Schedule, TEMPLATES, toDay } from "@/lib/business/surveys";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "New survey — PulsHealth" };
const noDay = (s: Pick<Schedule, "repeat">) => s.repeat === "joining" || s.repeat === "event";

export default async function NewSurveyPage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const staff = await requireStaff();
  if (!isReady(staff.org)) redirect("/business/agreement");
  const search = await searchParams;
  const [{ collections, groups, hosts }, old] = await read(staff, async (q) => [await readGroups(q), await findSurvey(q, param(search.from) ?? "")] as const);
  if (!hasSurveys(staff.org.plan) || groups.length === 0) redirect("/business/surveys");
  const t = TEMPLATES.find((x) => x.key === param(search.start)) ?? TEMPLATES[TEMPLATES.length - 1];
  const today = toDay(new Date().getTime());
  const draft = old
    ? { title: old.title, questions: old.questions, schedule: { ...old.schedule, start: noDay(old.schedule) ? null : today, time: noDay(old.schedule) ? "17:00" : old.schedule.time } }
    : { title: t.title, questions: t.questions.map((q, i) => ({ ...q, id: `q${i + 1}` })), schedule: { ...t.schedule, start: noDay(t.schedule) ? null : today, time: "17:00" } };
  return (
    <Console org={staff.org} collections={collections} tab="surveys">
      <div><p className="biz-small"><Link className="biz-link" href="/business/surveys">Surveys</Link></p><h1>New survey</h1></div>
      <SurveyForm groups={groups} hosts={hosts} initialWho={startWith(groups, undefined, collections.find((c) => c.id === old?.collectionId)?.publicId)} draft={draft} />
    </Console>
  );
}
