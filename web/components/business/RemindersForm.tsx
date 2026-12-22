"use client";

import { useState, useTransition } from "react";

import { saveReminders } from "@/app/business/actions";
import { AFTER_DAYS, REPEAT_DAYS, type Reminders } from "@/lib/business/reminders";

/** When this collection's phones remind their people that data stopped. */
export function RemindersForm({ collection, initial }: { collection: string; initial: Reminders | null }) {
  const [on, setOn] = useState(initial !== null);
  const [choice, setChoice] = useState<Reminders>(initial ?? { afterDays: 7, repeatDays: null });
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const [pending, start] = useTransition();
  const change = (next: Partial<Reminders>) => {
    setChoice({ ...choice, ...next });
    setMessage(null);
  };
  const save = () =>
    start(async () => {
      const result = await saveReminders(collection, on ? choice : null);
      if (result) setMessage(result.ok ? { ok: true, text: result.message ?? "Saved" } : { ok: false, text: result.error });
    });
  return (
    <>
      <label className="biz-check" style={{ padding: 0 }}>
        <input type="checkbox" checked={on} onChange={(e) => { setOn(e.target.checked); setMessage(null); }} />
        <span>Remind people when their data stops</span>
      </label>
      {on && (
        <div className="biz-row">
          <label className="biz-field">
            <span>First reminder after</span>
            <select className="biz-input" value={choice.afterDays} onChange={(e) => change({ afterDays: Number(e.target.value) })}>
              {AFTER_DAYS.map((d) => <option key={d} value={d}>{d} days</option>)}
            </select>
          </label>
          <label className="biz-field">
            <span>Remind again</span>
            <select className="biz-input" value={choice.repeatDays ?? 0} onChange={(e) => change({ repeatDays: Number(e.target.value) || null })}>
              <option value={0}>Never</option>
              {REPEAT_DAYS.map((d) => <option key={d} value={d}>{d === 7 ? "Every week" : `Every ${d} days`}</option>)}
            </select>
          </label>
        </div>
      )}
      <div className="biz-row">
        <button className="biz-btn" type="button" disabled={pending} onClick={save}>{pending ? "Saving…" : "Save reminders"}</button>
        {message && <p role="status" className={`biz-msg ${message.ok ? "good" : "error"}`} style={{ margin: 0 }}>{message.text}</p>}
      </div>
    </>
  );
}
