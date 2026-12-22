"use client";

import { useActionState } from "react";

import { cover } from "@/app/business/actions";

/** Covering someone takes a place from someone, and only the business can say whose. */
export function CoverPerson({ member, label, covered }: { member: string; label: string; covered: { id: string; label: string }[] }) {
  const [state, run, pending] = useActionState(cover, null);
  return (
    <form action={run} className="biz-row" style={{ gap: 8 }}>
      <input type="hidden" name="member" value={member} />
      <select className="biz-input" name="replace" required defaultValue="" aria-label={`Whose place ${label} takes`} style={{ width: 200, minHeight: 38 }}>
        <option value="" disabled>In place of…</option>
        {covered.map((c) => <option key={c.id} value={c.id}>{c.label}</option>)}
      </select>
      <button className="biz-btn small" type="submit" disabled={pending}>Cover</button>
      {state && !state.ok && <span className="biz-msg error" role="alert">{state.error}</span>}
    </form>
  );
}
