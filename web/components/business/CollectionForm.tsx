"use client";

import { useMemo, useState, useTransition } from "react";

import { saveCollection } from "@/app/business/actions";
import { GROUP_LABELS, GROUPS } from "@/lib/catalog";
import { type Definition, hasDaily, HISTORY_LABELS, items, REQUESTABLE, ROUTES, WORKOUT } from "@/lib/business/definition";

export type Asked = Pick<Definition, "types" | "daily" | "workouts" | "routes">;

const WEIGHT = "HKQuantityTypeIdentifierBodyMass";
const FAT = "HKQuantityTypeIdentifierBodyFatPercentage";
const STEPS = "HKQuantityTypeIdentifierStepCount";
export const USUAL: Asked = { types: [WORKOUT, WEIGHT, FAT], daily: [STEPS], workouts: ["enhanced"], routes: "optional" };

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

/** The data types: the usual four with a switch each, and any other from the list. */
export function TypePicker({ value, onChange, routesRequired = true }: { value: Asked; onChange: (v: Asked) => void; routesRequired?: boolean }) {
  const [shown, setShown] = useState(() => [...new Set([WORKOUT, WEIGHT, FAT, STEPS, ...value.types, ...value.daily])]);
  const on = (id: string) => value.types.includes(id) || value.daily.includes(id);
  const set = (id: string, how: "each" | "daily" | "off") =>
    onChange({
      ...value,
      types: [...value.types.filter((t) => t !== id), ...(how === "each" ? [id] : [])],
      daily: [...value.daily.filter((t) => t !== id), ...(how === "daily" ? [id] : [])],
      ...(id === WORKOUT ? { workouts: how === "off" ? [] : ["enhanced" as const], routes: how === "off" ? ("off" as const) : ("optional" as const) } : {}),
    });
  const usual = (id: string): "each" | "daily" => {
    const type = REQUESTABLE.find((t) => t.identifier === id)!;
    // What adds up, or arrives by the hundred, is one value a day unless asked otherwise.
    return hasDaily(type) && (type.aggregationStyle === "cumulative" || type.perDay > 100) ? "daily" : "each";
  };
  return (
    <div>
      {shown.map((id) => {
        const type = REQUESTABLE.find((t) => t.identifier === id);
        if (!type) return null;
        return (
          <div key={id}>
            <div className="biz-item">
              <div className="grow">
                <h3>{type.name}</h3>
                {id === WORKOUT && <div className="biz-small biz-muted">Type, time, distance, energy</div>}
              </div>
              {on(id) && hasDaily(type) && (
                <Segments small label={`How ${type.name} is sent`} value={value.daily.includes(id) ? "daily" : "each"} options={[["each", "Each reading"], ["daily", type.aggregationStyle === "cumulative" ? "Daily total" : "Daily average"]]} onPick={(how) => set(id, how)} />
              )}
              <Toggle on={on(id)} label={type.name} flip={() => set(id, on(id) ? "off" : usual(id))} />
            </div>
            {id === WORKOUT && on(id) && (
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
      })}
      <div className="biz-item">
        <select
          className="biz-input"
          aria-label="Add another data type"
          value=""
          onChange={(e) => {
            const id = e.target.value;
            setShown([...shown, id]);
            set(id, usual(id));
          }}
        >
          <option value="" disabled>＋ Add another data type</option>
          {GROUPS.map((g) => {
            const rest = REQUESTABLE.filter((t) => t.group === g && !shown.includes(t.identifier));
            return rest.length > 0 && <optgroup key={g} label={GROUP_LABELS[g]}>{rest.map((t) => <option key={t.identifier} value={t.identifier}>{t.name}</option>)}</optgroup>;
          })}
        </select>
      </div>
    </div>
  );
}

export interface FormValue {
  title: string;
  serverUrl: string;
  definition: Definition;
  ethicsRef: string;
  endsAt: number | null;
}

/** The invitation as a phone shows it. */
export function Preview({ business, tile, value }: { business: string; tile: React.ReactNode; value: FormValue }) {
  const d = value.definition;
  let host = "Your server";
  try {
    host = new URL(value.serverUrl).host || host;
  } catch {
    // Not a full address yet.
  }
  return (
    <div className="biz-phone" aria-label="What people see">
      <div style={{ display: "flex", flexDirection: "column", alignItems: "center", gap: 8, textAlign: "center" }}>
        {tile}
        <div className="biz-small" style={{ color: "#98989f" }}>
          {business}
          <br />
          Verified
        </div>
        <h2 style={{ fontSize: 22, lineHeight: "28px", overflowWrap: "anywhere" }}>{value.title || "Your title"}</h2>
      </div>
      <div className="card">
        {items(d).map((i) => (
          <div className="line" key={i.key}>
            <span>{i.name}{i.key === ROUTES && i.optional ? <span style={{ color: "#98989f" }}> · optional</span> : null}</span>
            <span>{i.detail}</span>
          </div>
        ))}
        {items(d).length === 0 && <div className="line"><span>Nothing chosen yet</span><span /></div>}
      </div>
      <div className="card">
        <div className="line"><span>Starts from</span><span>{{ today: "Today", "30d": "30 days ago", "12m": "12 months ago", all: "The beginning" }[d.history]}</span></div>
        <div className="line"><span>Goes to</span><span style={{ overflowWrap: "anywhere" }}>{host}</span></div>
        <div className="line"><span>Known by</span><span>{d.known === "name" ? "Your name or email" : "Your code"}</span></div>
        <div className="line">
          <span>Ends</span>
          <span>{d.cadence === "once" ? "After one copy" : value.endsAt ? new Date(value.endsAt).toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" }) : "When you leave"}</span>
        </div>
        {value.ethicsRef ? <div className="line"><span>Ethics approval</span><span style={{ overflowWrap: "anywhere" }}>{value.ethicsRef}</span></div> : null}
      </div>
      <div className="go">Continue</div>
    </div>
  );
}

const dateInput = (t: number | null) => {
  if (t === null) return "";
  const d = new Date(t);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

export function CollectionForm({ publicId, initial, business, tile, organization, locked }: { publicId: string | null; initial?: FormValue; business: string; tile: React.ReactNode; organization: boolean; locked?: boolean }) {
  const [v, setV] = useState<FormValue>(initial ?? { title: "", serverUrl: "", definition: { ...USUAL, cadence: "ongoing", history: "12m", known: "name" }, ethicsRef: "", endsAt: null });
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const [pending, start] = useTransition();
  const d = v.definition;
  const define = (part: Partial<Definition>) => setV({ ...v, definition: { ...d, ...part } });
  const count = useMemo(() => items(d).length, [d]);
  const save = () =>
    start(async () => {
      const result = await saveCollection(publicId, v);
      if (result) setMessage(result.ok ? { ok: true, text: result.message ?? "Saved" } : { ok: false, text: result.error });
    });
  return (
    <div className="biz-cols" style={{ alignItems: "flex-start", gap: 24 }}>
      <div className="biz-stack" style={{ flex: "1 1 460px" }}>
        <div className="biz-panel biz-stack">
          <label className="biz-field">
            <span>Title</span>
            <input className="biz-input" value={v.title} maxLength={120} placeholder="Share your training with your coach" onChange={(e) => setV({ ...v, title: e.target.value })} />
          </label>
        </div>
        {locked ? (
          <div className="biz-panel biz-stack">
            <h2>What is collected</h2>
            <div>{items(d).map((i) => <div className="biz-item" key={i.key}><h3 className="grow">{i.name}</h3><span className="biz-muted">{i.detail}{i.optional ? ", optional" : ""}</span></div>)}</div>
            <p className="biz-muted biz-small">People have agreed to this list, so it stays as it is. To ask for something else, create a new collection.</p>
          </div>
        ) : (
          <>
            <div className="biz-panel">
              <h2>What to collect</h2>
              <TypePicker value={d} onChange={define} />
            </div>
            <div className="biz-panel biz-stack">
              <h2>How often</h2>
              <Segments label="How often" value={d.cadence} options={[["ongoing", "Ongoing"], ["once", "Once"]]} onPick={(cadence) => define({ cadence })} />
              <p className="biz-muted biz-small">{d.cadence === "once" ? "Each person sends one copy, and it ends there." : "New data keeps coming until they leave or you close the collection."}</p>
              <h2>How far back</h2>
              <Segments label="How far back" value={d.history} options={Object.entries(HISTORY_LABELS) as [Definition["history"], string][]} onPick={(history) => define({ history })} />
              {organization && (
                <>
                  <h2>How people are known</h2>
                  <Segments label="How people are known" value={d.known} options={[["name", "Name or email"], ["code", "Participant code"]]} onPick={(known) => define({ known })} />
                  <p className="biz-muted biz-small">{d.known === "name" ? "The app asks each person for their name or email." : "The app never asks for a name. Only you know who has which code."}</p>
                </>
              )}
            </div>
          </>
        )}
        {organization && (
          <div className="biz-panel biz-stack">
            <h2>For a study</h2>
            <div className="biz-row" style={{ alignItems: "flex-end" }}>
              <label className="biz-field"><span>Ethics approval number, optional</span><input className="biz-input" value={v.ethicsRef} maxLength={200} onChange={(e) => setV({ ...v, ethicsRef: e.target.value })} /></label>
              <label className="biz-field"><span>Last day, optional</span><input className="biz-input" type="date" value={dateInput(v.endsAt)} onChange={(e) => setV({ ...v, endsAt: e.target.value ? new Date(`${e.target.value}T23:59:59`).getTime() : null })} /></label>
            </div>
          </div>
        )}
        <div className="biz-panel biz-stack">
          <label className="biz-field">
            <span>Your server’s address</span>
            <input className="biz-input" type="url" inputMode="url" value={v.serverUrl} placeholder="https://sync.example.com" onChange={(e) => setV({ ...v, serverUrl: e.target.value })} />
          </label>
          <p className="biz-muted biz-small">Readings go straight there. PulsHealth never receives one. <a className="biz-link" href="/business/docs#server" target="_blank">What the server needs</a></p>
        </div>
        <div className="biz-row">
          <button className="biz-btn primary" type="button" disabled={pending || count === 0} onClick={save}>{pending ? "Saving…" : publicId ? "Save" : "Create collection"}</button>
          {message && <p className={`biz-msg ${message.ok ? "good" : "error"}`} role={message.ok ? "status" : "alert"}>{message.text}</p>}
        </div>
      </div>
      <div className="biz-stack" style={{ flex: "0 1 340px" }}>
        <h2>What people see</h2>
        <Preview business={business} tile={tile} value={v} />
      </div>
    </div>
  );
}
