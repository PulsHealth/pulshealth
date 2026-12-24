"use client";

import { useState, useTransition } from "react";

import { askMore } from "@/app/business/actions";
import { type Asked, NOTHING } from "@/lib/business/choose";
import { typesOf } from "@/lib/business/definition";
import { persons } from "@/lib/business/surveys";
import { TypePicker } from "./TypePicker";

/** Asks people who already joined for more data types. */
export function MoreForm({ collection, shared, people }: { collection: string; shared: string[]; people: number }) {
  const [more, setMore] = useState<Asked>(NOTHING);
  const [note, setNote] = useState("");
  const [asked, setAsked] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [pending, start] = useTransition();
  const send = () =>
    start(async () => {
      const result = await askMore(collection, more, note);
      setError(result && !result.ok ? result.error : null);
      if (result?.ok) {
        setAsked(asked + 1);
        setMore(NOTHING);
        setNote("");
      }
    });
  return (
    <>
      <section className="biz-panel">
        <h2>What else do you want?</h2>
        <TypePicker key={asked} value={more} onChange={setMore} routesRequired={false} without={shared} />
      </section>
      <section className="biz-panel biz-stack">
        <label className="biz-field"><span>Why (optional)</span><input className="biz-input" value={note} maxLength={300} placeholder="Your sleep helps me plan your rest days." onChange={(e) => setNote(e.target.value)} /></label>
        <p className="biz-soft">Each person can say no and stay connected. New people are asked when they join.</p>
        <div className="biz-row">
          <button type="button" className="biz-btn primary" disabled={pending || typesOf(more).length === 0} onClick={send}>{pending ? "Asking…" : `Ask ${persons(people)}`}</button>
          {error && <p className="biz-msg error" role="alert" style={{ margin: 0 }}>{error}</p>}
        </div>
      </section>
    </>
  );
}
