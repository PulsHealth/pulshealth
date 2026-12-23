"use client";

import { useState, useTransition } from "react";

import { saveListed } from "@/app/business/actions";
import type { Listed } from "@/lib/business/collections";

type Choice = Listed | "no";
const LABELS: Record<Choice, string> = { no: "Not shown", anyone: "Anyone can join", code: "People need a code" };

/** Whether the first screen of PulsHealth Share lists this collection. Saved as it is chosen. */
export function ListedChoice({ collection, initial, canAnyone, approve }: { collection: string; initial: Listed | null; canAnyone: boolean; approve: boolean }) {
  const [choice, setChoice] = useState<Choice>(initial ?? "no");
  const [error, setError] = useState("");
  const [pending, start] = useTransition();
  const change = (next: Choice) => {
    const before = choice;
    setChoice(next);
    setError("");
    start(async () => {
      const result = await saveListed(collection, next === "no" ? null : next);
      if (result?.ok) return;
      setChoice(before);
      setError(result?.error ?? "That did not work. Try again in a moment.");
    });
  };
  const choices: Choice[] = canAnyone ? ["no", "anyone", "code"] : ["no", "code"];
  return (
    <div className="biz-stack">
      <div className="biz-seg" role="radiogroup" aria-label="Show in PulsHealth Share">
        {choices.map((key) => (
          <label key={key}><input type="radio" name="listed" value={key} checked={choice === key} disabled={pending} onChange={() => change(key)} />{LABELS[key]}</label>
        ))}
      </div>
      {choice === "anyone" && <p className="biz-muted">{approve ? "Anyone who opens the app can ask to join. You approve each person." : "Anyone who opens the app can join, without asking you. To decide yourself, turn on “Approve each person first” above."}</p>}
      {choice === "code" && <p className="biz-muted">People see your name, and join with a code or link from you.</p>}
      {error && <p className="biz-msg error" role="alert">{error}</p>}
    </div>
  );
}
