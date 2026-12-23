import type { Metadata } from "next";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";

import { endSurvey, remind } from "@/app/business/actions";
import { ActionButton, CopyButton, Refresh, When } from "@/components/business/client";
import { Console } from "@/components/business/Frame";
import { param } from "@/lib/accounts/messages";
import { isOver, isReady, listCollections } from "@/lib/business/collections";
import { askedPeople, canRemind, findSurvey } from "@/lib/business/inbox";
import { read, requireStaff } from "@/lib/business/staff";
import { answerLabel, askedRounds, dayLabel, hasSurveys, isOpen, persons, type Round, roundsBetween, scheduleLabel, toDay } from "@/lib/business/surveys";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Survey — PulsHealth" };
const LISTED = 300;

const span = (r: Round) => (r.round === r.due ? dayLabel(r.round) : `${dayLabel(r.round)} to ${dayLabel(r.due)}`);

export default async function SurveyPage({ params, searchParams }: { params: Promise<{ id: string }>; searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  const staff = await requireStaff();
  if (!isReady(staff.org)) redirect("/business/agreement");
  const [{ id }, search] = [await params, await searchParams];
  const now = new Date().getTime();
  const found = await read(staff, async (q) => {
    const s = await findSurvey(q, id);
    if (!s) return null;
    const rounds = askedRounds(s.schedule, now).slice(0, 12);
    const round = rounds.find((r) => r.round === param(search.round)) ?? rounds[0] ?? null;
    return { s, rounds, round, people: await askedPeople(q, s, round), collections: await listCollections(q) };
  });
  if (!found) notFound();
  const { s, rounds, round, people, collections } = found;
  const c = collections.find((x) => x.id === s.collectionId)!;
  const joining = s.schedule.repeat === "joining";
  const event = s.schedule.repeat === "event";
  const answered = people.filter((p) => p.answeredAt !== null).length;
  const missing = people.length - answered;
  const running = s.stoppedAt === null && !isOver(c);
  const latest = joining || (round !== null && round === rounds[0] && isOpen(round, now));
  const next = running && !joining && !event ? roundsBetween(s.schedule, toDay(now), toDay(now + 60 * 86_400_000)).find((r) => r.round !== rounds[0]?.round) : undefined;
  const sql = `SELECT person, ${event ? "about_kind, about_name, about_start, " : ""}question, answer, answered_at FROM survey_results WHERE survey = '${s.id}' ORDER BY answered_at DESC, position;`;
  return (
    <Console org={staff.org} collections={collections} tab="surveys">
      <Refresh />
      <div className="biz-between">
        <div style={{ minWidth: 0 }}>
          <p className="biz-small"><Link className="biz-link" href="/business/surveys">Surveys</Link></p>
          <h1 style={{ overflowWrap: "anywhere" }}>{s.title}</h1>
          <p className="biz-lead">{s.stoppedAt !== null ? "Stopped" : scheduleLabel(s.schedule)}{next && `, next ${dayLabel(next.round)}`}</p>
        </div>
        <div className="biz-row">
          {hasSurveys(staff.org.plan) && <Link className="biz-btn small" href={`/business/surveys/new?from=${s.id}`}>Use again</Link>}
          {running && <ActionButton action={endSurvey} hidden={{ survey: s.id }} label="Stop" confirm="Nobody is asked again, and it cannot be started again. Stop it?" className="biz-btn small danger" />}
        </div>
      </div>
      <div className="biz-column">
        {rounds.length > 1 && (
          <nav className="biz-row" style={{ gap: 8 }} aria-label="Each time it was asked">
            {rounds.map((r) => <Link key={r.round} className="biz-pill" href={`/business/surveys/${s.id}?round=${r.round}`} aria-current={r.round === round?.round ? "true" : undefined}>{dayLabel(r.round)}</Link>)}
          </nav>
        )}
        {!event && <section className="biz-panel">
          <div className="biz-between" style={{ alignItems: "center", marginBottom: 8 }}>
            <h2>{people.length === 0 ? (round || joining ? "Nobody was asked yet" : `First asked ${dayLabel(s.schedule.start!)}`) : `${answered.toLocaleString("en-US")} of ${people.length.toLocaleString("en-US")} answered`}{round && people.length > 0 && <span className="biz-small biz-muted" style={{ fontWeight: 400 }}> · {span(round)}</span>}</h2>
            {running && latest && missing > 0 && (canRemind(s, now) ? <ActionButton action={remind} hidden={{ survey: s.id }} label={`Remind ${persons(missing)}`} className="biz-btn small primary" /> : <span className="biz-small biz-muted">Reminded <When at={s.remindedAt} /></span>)}
          </div>
          {people.slice(0, LISTED).map((p) => (
            <div className="biz-item" key={p.member}>
              <Link className="grow" style={{ fontWeight: 500, textDecoration: "none", overflowWrap: "anywhere" }} href={`/business/c/${c.publicId}/people/${p.member}`}>{p.label}</Link>
              <span className={p.answeredAt === null ? "biz-status help" : "biz-muted"}>{p.answeredAt === null ? "Not yet" : <When at={p.answeredAt} />}</span>
            </div>
          ))}
          {people.length > LISTED && <p className="biz-muted" style={{ paddingTop: 12 }}>And {persons(people.length - LISTED)} more who answered.</p>}
        </section>}
        <section className="biz-panel biz-stack">
          <div><h2>The answers</h2><p className="biz-muted">They are on {new URL(c.serverUrl).host}. PulsHealth never gets them{event && ", nor who answered: that would tell us about their day"}. On a PulsHealth server, open the dashboard “Survey answers”, or run this in its database.</p></div>
          <pre className="biz-code wrap">{sql}</pre>
          <div className="biz-row"><CopyButton text={sql} /><Link className="biz-link biz-small" href="/business/docs#surveys">Not using the PulsHealth server?</Link></div>
        </section>
        <section className="biz-panel">
          <h2>Questions</h2>
          {s.questions.map((q) => <div className="biz-item" key={q.id}><span className="grow" style={{ overflowWrap: "anywhere" }}>{q.text}</span><span className="biz-muted">{answerLabel(q)}</span></div>)}
          {s.schedule.lockScreen && <p className="biz-muted" style={{ paddingTop: 12 }}>The first question can be answered on the lock screen.</p>}
        </section>
      </div>
    </Console>
  );
}
