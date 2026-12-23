"use client";

import { useState, useTransition } from "react";

import { writeMessage } from "@/app/business/actions";
import { persons } from "@/lib/business/surveys";
import { type Group, reached, type Who, WhoPicker } from "./WhoPicker";

const MAX = 2000;
export function MessageForm({ groups, initial }: { groups: Group[]; initial: Who }) {
  const [who, setWho] = useState(initial);
  const [words, setWords] = useState("");
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const [pending, start] = useTransition();
  const n = reached(groups, who);
  const send = () =>
    start(async () => {
      const result = await writeMessage(who.collection, words, who.people);
      if (!result) return;
      setMessage(result.ok ? { ok: true, text: "Sent. Each iPhone shows it when it next checks in." } : { ok: false, text: result.error });
      if (result.ok) setWords("");
    });
  return (
    <section className="biz-panel biz-stack">
      <h2>To</h2>
      <WhoPicker groups={groups} value={who} onChange={(w) => { setWho(w); setMessage(null); }} />
      <label className="biz-field">
        <span>Message</span>
        <textarea className="biz-input" rows={5} maxLength={MAX} value={words} onChange={(e) => { setWords(e.target.value); setMessage(null); }} />
      </label>
      <p className="biz-small biz-muted">People can’t reply here. Don’t put health details in a message.</p>
      <div className="biz-row">
        <button type="button" className="biz-btn primary" disabled={pending || n === 0 || !words.trim()} onClick={send}>{pending ? "Sending…" : n > 0 ? `Send to ${persons(n)}` : "Send"}</button>
        {message && <p className={`biz-msg ${message.ok ? "good" : "error"}`} role={message.ok ? "status" : "alert"} style={{ margin: 0 }}>{message.text}</p>}
      </div>
    </section>
  );
}
