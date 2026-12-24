"use client";

import { useState } from "react";

import { choosePlan } from "@/app/business/actions";
import { MONTHS_PAID_YEARLY, type Plan, PLANS, yearly as perYear } from "@/lib/business/plans";
import { ActionForm } from "./client";

/** The plans with their prices; each button leads to Stripe's payment page. */
export function PlanChooser({ suggested, disabled }: { suggested: Plan; disabled: boolean }) {
  const [year, setYear] = useState(false);
  return (
    <div className="biz-stack" style={{ gap: 20 }}>
      <div className="biz-seg" role="group" aria-label="How to pay" style={{ alignSelf: "flex-start" }}>
        <button type="button" aria-pressed={!year} onClick={() => setYear(false)}>Monthly</button>
        <button type="button" aria-pressed={year} onClick={() => setYear(true)}>Yearly, {12 - MONTHS_PAID_YEARLY} months free</button>
      </div>
      <div className="biz-plans">
        {(Object.keys(PLANS) as Plan[]).map((key) => {
          const p = PLANS[key];
          return (
            <section key={key} className={`biz-panel biz-plan ${key === suggested ? "lead" : ""}`}>
              <h2 className="name">{p.name}</h2>
              <div className="price">${(year ? perYear(key) : p.monthly).toLocaleString("en-US")}<span>a {year ? "year" : "month"}</span></div>
              {!disabled && <ActionForm action={choosePlan} hidden={{ plan: key, yearly: year ? "yes" : "no" }} submit={`Choose ${p.name}`} tone={key === suggested ? "primary" : ""} />}
              <ul className="biz-ticks">{p.points.map((x) => <li key={x}>{x}</li>)}</ul>
            </section>
          );
        })}
      </div>
    </div>
  );
}
