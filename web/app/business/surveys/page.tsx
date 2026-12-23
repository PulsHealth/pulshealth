import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";

import { Console } from "@/components/business/Frame";
import { isOver, isReady, listCollections } from "@/lib/business/collections";
import { listSurveys, NEEDS_TEAM } from "@/lib/business/inbox";
import { read, requireStaff } from "@/lib/business/staff";
import { hasSurveys, scheduleLabel, TEMPLATES } from "@/lib/business/surveys";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Surveys — PulsHealth" };

export default async function SurveysPage() {
  const staff = await requireStaff();
  if (!isReady(staff.org)) redirect("/business/agreement");
  const [collections, surveys] = await read(staff, async (q) => [await listCollections(q), await listSurveys(q)] as const);
  const allowed = hasSurveys(staff.org.plan);
  const any = collections.some((c) => !isOver(c));
  return (
    <Console org={staff.org} collections={collections} tab="surveys">
      <div><h1>Surveys</h1><p className="biz-lead">Ask questions in the app. The answers go to your own server.</p></div>
      {surveys.length > 0 && (
        <section className="biz-panel flush biz-scroll">
          <table className="biz-table" style={{ minWidth: 480 }}>
            <thead><tr><th scope="col">Survey</th><th scope="col">Answered</th><th scope="col">When</th></tr></thead>
            <tbody>
              {surveys.map((s) => (
                <tr key={s.id}>
                  <th scope="row"><Link href={`/business/surveys/${s.id}`}>{s.title}</Link>{collections.length > 1 && <div className="biz-small biz-muted" style={{ fontWeight: 400 }}>{collections.find((c) => c.id === s.collectionId)?.title}</div>}</th>
                  <td className="nowrap">{s.schedule.repeat === "event" ? "On your server" : s.schedule.repeat === "joining" && s.asked === 0 ? "Nobody new yet" : s.round === null && s.schedule.repeat !== "joining" ? "Not sent yet" : `${s.answered.toLocaleString("en-US")} of ${s.asked.toLocaleString("en-US")}`}</td>
                  <td className="nowrap">{s.stoppedAt !== null ? "Stopped" : scheduleLabel(s.schedule)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </section>
      )}
      {!allowed ? (
        <section className="biz-panel biz-between" style={{ alignItems: "center" }}>
          <p>{NEEDS_TEAM}</p>
          <Link className="biz-btn primary" href="/business/settings/plan">See plans</Link>
        </section>
      ) : !any ? (
        <section className="biz-panel"><p className="biz-muted">Create a collection first. <Link className="biz-link" href="/business/new">Create one</Link></p></section>
      ) : (
        <section className="biz-stack">
          <h2>Start a new one</h2>
          <div className="biz-tiles">
            {TEMPLATES.filter((t) => t.schedule.repeat !== "event").map((t) => <Link key={t.key} className="biz-panel" href={`/business/surveys/new?start=${t.key}`}><h3>{t.title || "Blank"}</h3><p className="biz-small biz-muted">{t.about}</p></Link>)}
          </div>
          <h2 style={{ marginTop: 12 }}>After something happens</h2>
          <div className="biz-tiles">
            {TEMPLATES.filter((t) => t.schedule.repeat === "event").map((t) => <Link key={t.key} className="biz-panel" href={`/business/surveys/new?start=${t.key}`}><h3>{t.title}</h3><p className="biz-small biz-muted">{t.about}</p></Link>)}
          </div>
        </section>
      )}
    </Console>
  );
}
