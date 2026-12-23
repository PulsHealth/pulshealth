"use client";

import { useState, useTransition } from "react";

import { saveApprove } from "@/app/business/actions";

/** Whether people who join by the link for everyone wait for a yes. Saved as it is switched. */
export function ApproveSwitch({ collection, initial }: { collection: string; initial: boolean }) {
  const [on, setOn] = useState(initial);
  const [error, setError] = useState("");
  const [pending, start] = useTransition();
  const change = (next: boolean) => {
    setOn(next);
    setError("");
    start(async () => {
      const result = await saveApprove(collection, next);
      if (result?.ok) return;
      setOn(!next);
      setError(result?.error ?? "That did not work. Try again in a moment.");
    });
  };
  return (
    <div>
      <label className="biz-check" style={{ padding: 0 }}>
        <input type="checkbox" checked={on} disabled={pending} onChange={(e) => change(e.target.checked)} />
        <span>Approve each person first<br /><span className="biz-small biz-muted">{on ? "Nobody’s data is sent until you approve them. Personal links need no approval." : "Anyone with this link can join."}</span></span>
      </label>
      {error && <p className="biz-msg error" role="alert">{error}</p>}
    </div>
  );
}
