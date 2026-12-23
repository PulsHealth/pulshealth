"use client";

import { useState, useTransition } from "react";

import { createSurvey } from "@/app/business/actions";
import { ACTIVITIES, activityLabel, canNotice, DAYS_OFF, HOURS, isOneTap, KIND_LABELS, type Kind, KINDS, MAX_QUESTIONS, MINUTES, type Question, type Readings, type Schedule, scheduleLabel, type When } from "@/lib/business/surveys";
import { Segments } from "./TypePicker";
import { type Group, type Who, WhoPicker } from "./WhoPicker";

export interface SurveyDraft {
  title: string;
  questions: Question[];
  schedule: Schedule;
}

const fresh = (kind: Kind, q: Pick<Question, "id" | "text" | "required" | "help">): Question => ({
  ...q,
  kind,
  ...(kind === "scale" && { min: 1, max: 10, minLabel: "", maxLabel: "" }),
  ...(kind === "number" && { unit: "" }),
  ...(kind === "choice" && { options: ["", ""], multiple: false }),
});

function QuestionEditor({ q, n, last, onChange, onMove, onRemove }: { q: Question; n: number; last: boolean; onChange: (q: Question) => void; onMove: (by: -1 | 1) => void; onRemove: () => void }) {
  const set = (part: Partial<Question>) => onChange({ ...q, ...part });
  return (
    <section className="biz-panel biz-stack" aria-label={`Question ${n}`}>
      <div className="biz-between" style={{ alignItems: "center" }}>
        <h2>Question {n}</h2>
        <div className="biz-row" style={{ gap: 4 }}>
          <button type="button" className="biz-btn small quiet" disabled={n === 1} aria-label={`Move question ${n} up`} onClick={() => onMove(-1)}>↑</button>
          <button type="button" className="biz-btn small quiet" disabled={last} aria-label={`Move question ${n} down`} onClick={() => onMove(1)}>↓</button>
          <button type="button" className="biz-btn small quiet" aria-label={`Remove question ${n}`} onClick={onRemove}>Remove</button>
        </div>
      </div>
      <input className="biz-input" value={q.text} maxLength={300} placeholder="How did training feel this week?" aria-label={`Question ${n}`} onChange={(e) => set({ text: e.target.value })} />
      <Segments small label={`Kind of answer to question ${n}`} value={q.kind} options={KINDS.map((k) => [k, KIND_LABELS[k]] as const)} onPick={(k) => k !== q.kind && onChange(fresh(k, q))} />
      {q.kind === "scale" && (
        <div className="biz-row">
          <label className="biz-field"><span>From</span><select className="biz-input" value={q.min} onChange={(e) => set({ min: Number(e.target.value) })}><option value={0}>0</option><option value={1}>1</option></select></label>
          <label className="biz-field"><span>To</span><select className="biz-input" value={q.max} onChange={(e) => set({ max: Number(e.target.value) })}>{[3, 4, 5, 6, 7, 8, 9, 10].map((x) => <option key={x} value={x}>{x}</option>)}</select></label>
          <label className="biz-field"><span>Lowest means</span><input className="biz-input" value={q.minLabel ?? ""} maxLength={40} placeholder="very easy" onChange={(e) => set({ minLabel: e.target.value })} /></label>
          <label className="biz-field"><span>Highest means</span><input className="biz-input" value={q.maxLabel ?? ""} maxLength={40} placeholder="all I had" onChange={(e) => set({ maxLabel: e.target.value })} /></label>
        </div>
      )}
      {q.kind === "number" && <label className="biz-field" style={{ maxWidth: 220 }}><span>Unit (optional)</span><input className="biz-input" value={q.unit ?? ""} maxLength={20} placeholder="cm" onChange={(e) => set({ unit: e.target.value })} /></label>}
      {q.kind === "choice" && (
        <div className="biz-stack" style={{ gap: 8 }}>
          {(q.options ?? []).map((o, i) => (
            <div className="biz-row" key={i} style={{ flexWrap: "nowrap", gap: 8 }}>
              <input className="biz-input" value={o} maxLength={120} placeholder={`Choice ${i + 1}`} aria-label={`Choice ${i + 1} of question ${n}`} onChange={(e) => set({ options: q.options!.map((x, j) => (j === i ? e.target.value : x)) })} />
              {q.options!.length > 2 && <button type="button" className="biz-btn small quiet" aria-label={`Remove choice ${i + 1}`} onClick={() => set({ options: q.options!.filter((_, j) => j !== i) })}>Remove</button>}
            </div>
          ))}
          <div className="biz-row">
            {q.options!.length < 20 && <button type="button" className="biz-btn small" onClick={() => set({ options: [...q.options!, ""] })}>Add a choice</button>}
            <label className="biz-tick"><input type="checkbox" checked={q.multiple ?? false} onChange={(e) => set({ multiple: e.target.checked })} />Allow more than one</label>
          </div>
        </div>
      )}
      <div className="biz-row">
        <input className="biz-input" style={{ flex: "1 1 240px", width: "auto" }} value={q.help ?? ""} maxLength={200} placeholder="Help under the question (optional)" aria-label={`Help for question ${n}`} onChange={(e) => set({ help: e.target.value })} />
        <label className="biz-tick"><input type="checkbox" checked={q.required} onChange={(e) => set({ required: e.target.checked })} />Must be answered</label>
      </div>
    </section>
  );
}

const DUE: Record<Schedule["repeat"], number[]> = { daily: [0], event: [1], once: [0, 1, 2, 3, 5, 7, 14, 30], weekly: [0, 1, 2, 3, 6], monthly: [0, 1, 2, 3, 5, 7, 14], joining: [1, 3, 7, 14, 30] };
const EVENTS: [When["kind"], string][] = [["workout", "A workout"], ["shortSleep", "A short night"], ["noWorkout", "Days without a workout"], ["reading", "A new reading"], ["anytime", "Nothing: they log it whenever they like"]];
const readingsOf = (shares: Readings) => shares.filter((i) => canNotice({ kind: "reading", type: i.key }, shares));

function AfterWhat({ when, shares, onChange }: { when: When; shares: Readings; onChange: (w: When) => void }) {
  const readings = readingsOf(shares);
  const make = (kind: When["kind"]): When =>
    kind === "shortSleep" ? { kind, hours: 6 } : kind === "noWorkout" ? { kind, days: 5 } : kind === "reading" ? { kind, type: readings[0]?.key ?? "" } : { kind };
  const workouts = when.kind === "workout" || when.kind === "noWorkout" ? when : null;
  const picked = workouts?.activities ?? [];
  const flip = (a: string) => {
    const activities = picked.includes(a) ? picked.filter((x) => x !== a) : [...picked, a];
    onChange({ ...workouts!, activities: activities.length > 0 ? activities : undefined });
  };
  return (
    <>
    <div className="biz-row">
      <label className="biz-field"><span>Ask after</span>
        <select className="biz-input" value={when.kind} onChange={(e) => onChange(make(e.target.value as When["kind"]))}>
          {EVENTS.filter(([kind]) => canNotice(make(kind), shares)).map(([kind, label]) => <option key={kind} value={kind}>{label}</option>)}
        </select>
      </label>
      {when.kind === "shortSleep" && <label className="biz-field"><span>Less than</span><select className="biz-input" value={when.hours} onChange={(e) => onChange({ ...when, hours: Number(e.target.value) })}>{HOURS.map((h) => <option key={h} value={h}>{h} hours</option>)}</select></label>}
      {when.kind === "noWorkout" && <label className="biz-field"><span>For</span><select className="biz-input" value={when.days} onChange={(e) => onChange({ ...when, days: Number(e.target.value) })}>{DAYS_OFF.map((d) => <option key={d} value={d}>{d} days</option>)}</select></label>}
      {when.kind === "reading" && <label className="biz-field"><span>Of</span><select className="biz-input" value={when.type} onChange={(e) => onChange({ ...when, type: e.target.value })}>{readings.map((i) => <option key={i.key} value={i.key}>{i.name}</option>)}</select></label>}
      {workouts && <label className="biz-field"><span>Workouts that count</span><select className="biz-input" value={workouts.minutes ?? 0} onChange={(e) => onChange({ ...workouts, minutes: Number(e.target.value) || undefined })}><option value={0}>Of any length</option>{MINUTES.map((m) => <option key={m} value={m}>{m} minutes or longer</option>)}</select></label>}
    </div>
    {workouts && (
      <details>
        <summary className="biz-link" style={{ cursor: "pointer" }}>{picked.length === 0 ? "Every kind of workout" : picked.length > 3 ? `${picked.length} kinds of workout` : `Only ${picked.map((a) => activityLabel(a)).join(", ")}`}</summary>
        <div className="biz-row" style={{ gap: 8, paddingTop: 12 }}>
          {ACTIVITIES.map((a) => <button key={a} type="button" className="biz-pill" aria-pressed={picked.includes(a)} onClick={() => flip(a)}>{activityLabel(a)}</button>)}
        </div>
      </details>
    )}
    </>
  );
}

const today = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

export function SurveyForm({ groups, initialWho, draft, hosts }: { groups: Group[]; initialWho: Who; draft: SurveyDraft; /** Each collection's server, by its id. */ hosts: Record<string, string> }) {
  const [title, setTitle] = useState(draft.title);
  const [questions, setQuestions] = useState(draft.questions);
  const [s, setS] = useState(draft.schedule);
  const [who, setWho] = useState(initialWho);
  const [error, setError] = useState<string | null>(null);
  const [pending, start] = useTransition();
  const joining = s.repeat === "joining";
  const shares = groups.find((g) => g.id === who.collection)?.shares ?? [];
  // Another collection may not share what sets it off.
  const when: When | null = s.repeat !== "event" ? null : s.when && canNotice(s.when, shares) ? s.when : { kind: "anytime" };
  const oneTap = isOneTap(questions);
  const locks = when !== null && when.kind !== "anytime" && oneTap && s.lockScreen === true;

  const add = () => {
    const n = Math.max(0, ...questions.map((q) => Number(q.id.slice(1)) || 0)) + 1;
    setQuestions([...questions, fresh("text", { id: `q${n}`, text: "", required: false })]);
  };
  const move = (i: number, by: -1 | 1) => {
    const next = [...questions];
    [next[i], next[i + by]] = [next[i + by], next[i]];
    setQuestions(next);
  };
  const repeat = (to: Schedule["repeat"]) => setS({ ...s, repeat: to, start: to === "joining" || to === "event" ? null : (s.start ?? today()), ...(to === "event" && !s.when && { when: { kind: "workout" as const }, lockScreen: true }), dueDays: DUE[to].includes(s.dueDays) ? s.dueDays : (DUE[to][2] ?? DUE[to][0]) });
  const send = () =>
    start(async () => {
      setError(null);
      const result = await createSurvey(who.collection, { title, questions, schedule: when ? { ...s, when, lockScreen: locks } : s, people: joining ? null : who.people });
      if (result && !result.ok) setError(result.error);
    });

  return (
    <div className="biz-column">
      <section className="biz-panel biz-stack">
        <label className="biz-field"><span>Title</span><input className="biz-input" value={title} maxLength={120} placeholder="Weekly reflection" onChange={(e) => setTitle(e.target.value)} /></label>
      </section>
      {questions.map((q, i) => (
        <QuestionEditor key={q.id} q={q} n={i + 1} last={i === questions.length - 1} onChange={(next) => setQuestions(questions.map((x) => (x.id === q.id ? next : x)))} onMove={(by) => move(i, by)} onRemove={() => setQuestions(questions.filter((x) => x.id !== q.id))} />
      ))}
      {questions.length < MAX_QUESTIONS && <div><button type="button" className="biz-btn" onClick={add}>Add a question</button></div>}
      <section className="biz-panel biz-stack">
        <h2>When</h2>
        <Segments label="When" value={s.repeat} options={[["once", "Once"], ["daily", "Every day"], ["weekly", "Every week"], ["monthly", "Every month"], ["joining", "When someone joins"], ["event", "After something happens"]]} onPick={repeat} />
        {when && <AfterWhat when={when} shares={shares} onChange={(w) => setS({ ...s, when: w })} />}
        {when && when.kind !== "anytime" && (
          <label className="biz-check" style={{ padding: 0 }}>
            <input type="checkbox" checked={locks} disabled={!oneTap} onChange={(e) => setS({ ...s, lockScreen: e.target.checked })} />
            <span>Answer on the lock screen<br /><span className="biz-small biz-muted">{oneTap ? "One tap answers the first question. Anyone who sees the phone can read it." : "For this, start with yes or no, or one of up to 4 choices, and make the other questions optional."}</span></span>
          </label>
        )}
        {when && <p className="biz-small biz-muted">{when.kind === "anytime" ? "A card stays in the app, and they fill it in as often as they like." : "Their iPhone notices it and asks until the end of the next day."}</p>}
        {!when && <div className="biz-row">
          {!joining && <label className="biz-field"><span>{s.repeat === "once" ? "Day" : "First day"}</span><input className="biz-input" type="date" value={s.start ?? ""} onChange={(e) => setS({ ...s, start: e.target.value || null })} /></label>}
          {!joining && <label className="biz-field"><span>Time</span><input className="biz-input" type="time" value={s.time} onChange={(e) => setS({ ...s, time: e.target.value })} /></label>}
          {DUE[s.repeat].length > 1 && <label className="biz-field"><span>Time to answer</span><select className="biz-input" value={s.dueDays} onChange={(e) => setS({ ...s, dueDays: Number(e.target.value) })}>{DUE[s.repeat].map((d) => <option key={d} value={d}>{d === 0 ? "The same day" : d === 1 ? "1 day" : `${d} days`}</option>)}</select></label>}
        </div>}
        {(joining || s.start) && <p className="biz-small biz-muted">{joining ? "Only people who join from now on get it." : `${scheduleLabel(s)}, at that time where each person is.`}</p>}
      </section>
      <section className="biz-panel biz-stack">
        <h2>Who gets it</h2>
        <WhoPicker groups={groups} value={who} onChange={setWho} everyoneOnly={joining} />
        {joining && <p className="biz-soft">Everyone who joins{groups.length > 1 ? " this collection" : ""}.</p>}
      </section>
      <p className="biz-muted">Answers go to {hosts[who.collection] ?? "your server"}. PulsHealth never gets them{when ? ", and does not learn when someone answered" : ""}.</p>
      <div className="biz-row">
        <button type="button" className="biz-btn primary" disabled={pending || questions.length === 0 || (!joining && who.people?.length === 0)} onClick={send}>{pending ? "Checking your server…" : "Start sending"}</button>
        {error && <p className="biz-msg error" role="alert" style={{ margin: 0 }}>{error}</p>}
      </div>
    </div>
  );
}
