"use client";

import { useState } from "react";

import { GROUP_LABELS, GROUPS, type HealthType } from "@/lib/catalog";
import { amountOf, type Asked, COMMON, EVERYTHING, NOTHING, withAmount, withoutTypes, withTypes } from "@/lib/business/choose";
import { type Fn, FUNCTIONS, functionsOf, hasDaily, type Period, PERIODS, REQUESTABLE, typesOf, WORKOUT } from "@/lib/business/definition";

export function Segments<T extends string>({ label, value, options, onPick, small }: { label: string; value: T; options: readonly (readonly [T, string])[]; onPick: (v: T) => void; small?: boolean }) {
  return (
    <div className={`biz-seg${small ? " small" : ""}`} role="group" aria-label={label}>
      {options.map(([key, text]) => (
        <button key={key} type="button" aria-pressed={value === key} onClick={() => onPick(key)}>{text}</button>
      ))}
    </div>
  );
}
function Toggle({ on, label, flip }: { on: boolean; label: string; flip: () => void }) {
  return <button type="button" className="biz-toggle" role="switch" aria-checked={on} aria-label={label} onClick={flip} />;
}

/** Every reading, or which value of which period: the app's own menu. */
function Amount({ type, how, onPick }: { type: HealthType; how: Exclude<ReturnType<typeof amountOf>, null>; onPick: (how: Exclude<ReturnType<typeof amountOf>, null>) => void }) {
  const period = how === "each" ? "day" : how.period;
  return (
    <span className="biz-amount">
      <select className="biz-input" aria-label={`What is sent of ${type.name}`} value={how === "each" ? how : how.fn} onChange={(e) => onPick(e.target.value === "each" ? "each" : { fn: e.target.value as Fn, period })}>
        <option value="each">Every reading</option>
        {functionsOf(type).map((fn) => <option key={fn} value={fn}>{FUNCTIONS[fn]}</option>)}
      </select>
      {how !== "each" && (
        <select className="biz-input" aria-label={`How often for ${type.name}`} value={period} onChange={(e) => onPick({ fn: how.fn, period: e.target.value as Period })}>
          {(Object.keys(PERIODS) as Period[]).map((p) => <option key={p} value={p}>{PERIODS[p]}</option>)}
        </select>
      )}
    </span>
  );
}

const same = (a: Asked, b: Asked) => {
  const key = (x: Asked) => [...x.types, "|", ...x.daily, "|", ...(x.aggregates ?? [])].sort().join();
  return key(a) === key(b);
};

/** Every data type by category, as in the app: ready-made sets, a search, and a whole category at once. */
export function TypePicker({ value, onChange, routesRequired = true, without = [] }: { value: Asked; onChange: (v: Asked) => void; routesRequired?: boolean; /** Not offered: shared already. */ without?: readonly string[] }) {
  const offered = without.length > 0 ? REQUESTABLE.filter((t) => !without.includes(t.identifier)) : REQUESTABLE;
  const [find, setFind] = useState("");
  const [open, setOpen] = useState<string[]>([]);
  const on = (id: string) => typesOf(value).includes(id);
  const count = typesOf(value).length;
  const words = find.trim().toLowerCase().split(/\s+/).filter(Boolean);
  const matches = words.length ? offered.filter((t) => words.every((w) => `${t.name} ${GROUP_LABELS[t.group]}`.toLowerCase().includes(w))) : null;

  const row = (t: HealthType) => (
    <div key={t.identifier}>
      <div className="biz-item">
        <h3 className="grow">{t.name}</h3>
        {on(t.identifier) && hasDaily(t) && (
          <Amount type={t} how={amountOf(value, t) ?? "each"} onPick={(how) => onChange(withAmount(value, t, how))} />
        )}
        <Toggle on={on(t.identifier)} label={t.name} flip={() => onChange(on(t.identifier) ? withoutTypes(value, [t.identifier]) : withTypes(value, [t.identifier]))} />
      </div>
      {t.identifier === WORKOUT && on(WORKOUT) && (
        <>
          <div className="biz-item sub">
            <div className="grow">
              <h3>Heart rate and splits</h3>
              <div className="biz-small biz-muted">Second by second during each workout</div>
            </div>
            <Toggle on={value.workouts.length > 0} label="Heart rate and splits" flip={() => onChange({ ...value, workouts: value.workouts.length ? [] : ["enhanced"] })} />
          </div>
          <div className="biz-item sub">
            <div className="grow">
              <h3>Workout routes</h3>
              <div className="biz-small biz-muted">GPS maps. These can show where someone lives</div>
            </div>
            <Segments small label="Workout routes" value={value.routes} options={routesRequired ? [["off", "Off"], ["optional", "Optional"], ["required", "Required"]] : [["off", "Off"], ["optional", "On"]]} onPick={(routes) => onChange({ ...value, routes })} />
          </div>
        </>
      )}
    </div>
  );

  return (
    <div>
      <div className="biz-row" style={{ gap: 8, padding: "14px 0" }}>
        {(without.length > 0 ? [] : ([["Common", COMMON], ["Everything", EVERYTHING], ["None", NOTHING]] as const)).map(([label, set]) => (
          <button key={label} type="button" className="biz-pill" aria-pressed={same(value, set)} onClick={() => onChange(set)}>{label}</button>
        ))}
        <span className="biz-small biz-muted" role="status" style={{ marginLeft: "auto" }}>{count} of {offered.length} chosen</span>
      </div>
      <input className="biz-input" type="search" value={find} placeholder="Search data types" aria-label="Search data types" onChange={(e) => setFind(e.target.value)} style={{ marginBottom: 8 }} />
      {matches ? (
        <>
          {matches.map(row)}
          {matches.length === 0 && <p className="biz-muted" style={{ padding: "12px 0" }}>Nothing matches.</p>}
        </>
      ) : (
        GROUPS.map((g) => {
          const all = offered.filter((t) => t.group === g);
          if (all.length === 0) return null;
          const chosen = all.filter((t) => on(t.identifier));
          const ids = all.map((t) => t.identifier);
          const label = GROUP_LABELS[g];
          const shown = open.includes(g);
          const names = chosen.length === all.length ? "All" : `${chosen.slice(0, 3).map((t) => t.name).join(", ")}${chosen.length > 3 ? ` and ${chosen.length - 3} more` : ""}`;
          return (
            <section key={g} className="biz-group">
              <div className="biz-item">
                <button type="button" className="biz-fold grow" aria-expanded={shown} onClick={() => setOpen(shown ? open.filter((x) => x !== g) : [...open, g])}>
                  <span aria-hidden="true">{shown ? "▾" : "▸"}</span>
                  <span><b>{label}</b><span className="biz-small biz-muted">{names || `${all.length} data type${all.length === 1 ? "" : "s"}`}</span></span>
                </button>
                <Toggle on={chosen.length > 0} label={chosen.length > 0 ? `Turn off all of ${label}` : `Turn on all of ${label}`} flip={() => onChange(chosen.length > 0 ? withoutTypes(value, ids) : withTypes(value, ids))} />
              </div>
              {shown && (
                <div style={{ paddingLeft: 24 }}>
                  {chosen.length > 0 && chosen.length < all.length && <div className="biz-item"><button type="button" className="biz-btn small" onClick={() => onChange(withTypes(value, ids))}>Turn all on</button></div>}
                  {all.map(row)}
                </div>
              )}
            </section>
          );
        })
      )}
    </div>
  );
}
