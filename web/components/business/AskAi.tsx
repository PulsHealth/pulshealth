"use client";

import { useState } from "react";

import { aiPrompt, type Loaded, readAnswer } from "@/lib/business/choose";
import { InvalidInput } from "@/lib/business/definition";
import { CopyButton } from "./client";

/** Let an AI assistant choose: copy a prompt out, paste its answer back. */
export function AskAi({ collection = false, studies = false, onLoad }: { collection?: boolean; studies?: boolean; onLoad: (loaded: Loaded) => void }) {
  const [answer, setAnswer] = useState("");
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const load = () => {
    try {
      const { loaded, skipped } = readAnswer(answer);
      onLoad(loaded);
      setAnswer("");
      const n = loaded.types.length + loaded.daily.length;
      setMessage({ ok: true, text: `Loaded ${n} data type${n === 1 ? "" : "s"}. Check them below.${skipped.length ? ` Left out, not known: ${skipped.slice(0, 5).join(", ")}.` : ""}` });
    } catch (e) {
      setMessage({ ok: false, text: e instanceof InvalidInput ? e.message : "That did not work. Copy the whole code block from the answer." });
    }
  };
  return (
    <details className="biz-ai">
      <summary>Let AI help you choose</summary>
      <div className="biz-stack" style={{ paddingTop: 14 }}>
        <div className="biz-row"><b>1.</b><span className="grow">Paste this into Claude or ChatGPT and answer its questions.</span><CopyButton text={aiPrompt({ collection, studies })} label="Copy prompt" /></div>
        <label className="biz-field">
          <span><b>2.</b> <span style={{ fontWeight: 400 }}>Paste the code it gives you here.</span></span>
          <textarea className="biz-input biz-mono" rows={4} value={answer} spellCheck={false} placeholder='{ "types": […] }' onChange={(e) => setAnswer(e.target.value)} />
        </label>
        <div><button type="button" className="biz-btn small" disabled={!answer.trim()} onClick={load}>Load</button></div>
        {message && <p className={`biz-msg ${message.ok ? "good" : "error"}`} role={message.ok ? "status" : "alert"}>{message.text}</p>}
      </div>
    </details>
  );
}
