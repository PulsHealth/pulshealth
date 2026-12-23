"use client";

import Link from "next/link";
import { useMemo, useState, useTransition } from "react";

import { saveCollection } from "@/app/business/actions";
import { USUAL } from "@/lib/business/choose";
import { type Definition, HISTORY_LABELS, items, KNOWN, KNOWN_ASKS, KNOWN_LABELS } from "@/lib/business/definition";
import { AskAi } from "./AskAi";
import { Segments, TypePicker } from "./TypePicker";

export interface FormValue {
  title: string;
  serverUrl: string;
  definition: Definition;
  ethicsRef: string;
  endsAt: number | null;
}

const PREVIEW_ITEMS = 9;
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
        {items(d).slice(0, items(d).length > PREVIEW_ITEMS + 1 ? PREVIEW_ITEMS : undefined).map((i) => (
          <div className="line" key={i.key}>
            <span>{i.name}{i.optional ? <span style={{ color: "#98989f" }}> · optional</span> : null}</span>
            <span>{i.detail}</span>
          </div>
        ))}
        {items(d).length > PREVIEW_ITEMS + 1 && <div className="line"><span>{items(d).length - PREVIEW_ITEMS} more</span><span /></div>}
        {items(d).length === 0 && <div className="line"><span>Nothing chosen yet</span><span /></div>}
      </div>
      <div className="card">
        <div className="line"><span>Starts from</span><span>{{ today: "Today", "30d": "30 days ago", "12m": "12 months ago", all: "The beginning" }[d.history]}</span></div>
        <div className="line"><span>Goes to</span><span style={{ overflowWrap: "anywhere" }}>{host}</span></div>
        <div className="line"><span>Known by</span><span>{{ name_email: "Your name and email", name: "Your name", email: "Your email", code: "Your code" }[d.known]}</span></div>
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
  const [v, setV] = useState<FormValue>(initial ?? { title: "", serverUrl: "", definition: { ...USUAL, cadence: "ongoing", history: "12m", known: "name_email" }, ethicsRef: "", endsAt: null });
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
            <div>{items(d).map((i) => <div className="biz-item" key={i.key}><h3 className="grow">{i.name}</h3><span className="biz-muted">{i.detail}{i.optional ? " (optional)" : ""}</span></div>)}</div>
            <p className="biz-muted biz-small">People agreed to this list, so it only grows by what each of them says yes to.</p>
            {publicId && d.cadence === "ongoing" && <div><Link className="biz-btn small" href={`/business/c/${publicId}/more`}>Ask for more data</Link></div>}
          </div>
        ) : (
          <>
            <div className="biz-panel">
              <h2>What to collect</h2>
              <AskAi collection studies={organization} onLoad={({ title, ...part }) => setV({ ...v, title: title ?? v.title, definition: { ...d, ...part } })} />
              <TypePicker value={d} onChange={define} />
            </div>
            <div className="biz-panel biz-stack">
              <h2>How often</h2>
              <Segments label="How often" value={d.cadence} options={[["ongoing", "Ongoing"], ["once", "Once"]]} onPick={(cadence) => define({ cadence })} />
              <p className="biz-muted biz-small">{d.cadence === "once" ? "Each person sends one copy." : "Data keeps coming until they leave or you close the collection."}</p>
              <h2>How far back</h2>
              <Segments label="How far back" value={d.history} options={Object.entries(HISTORY_LABELS) as [Definition["history"], string][]} onPick={(history) => define({ history })} />
            </div>
          </>
        )}
        {!(locked && d.known === "code") && (
          <div className="biz-panel biz-stack">
            <h2>How people say who they are</h2>
            {/* Someone who joined by name cannot become a code. */}
            <Segments label="How people say who they are" value={d.known} options={KNOWN.filter((k) => k !== "code" || (organization && !locked)).map((k) => [k, KNOWN_LABELS[k]])} onPick={(known) => define({ known })} />
            <p className="biz-muted biz-small">{d.known === "code" ? "You give each person a code. The app never asks for a name, so only you know who is who." : `The app asks each person for ${KNOWN_ASKS[d.known]}.${locked ? " This is for people who join from now on." : ""}`}</p>
          </div>
        )}
        {organization && (
          <div className="biz-panel biz-stack">
            <h2>For a study</h2>
            <div className="biz-row" style={{ alignItems: "flex-end" }}>
              <label className="biz-field"><span>Ethics approval number (optional)</span><input className="biz-input" value={v.ethicsRef} maxLength={200} onChange={(e) => setV({ ...v, ethicsRef: e.target.value })} /></label>
              <label className="biz-field"><span>Last day (optional)</span><input className="biz-input" type="date" value={dateInput(v.endsAt)} onChange={(e) => setV({ ...v, endsAt: e.target.value ? new Date(`${e.target.value}T23:59:59`).getTime() : null })} /></label>
            </div>
          </div>
        )}
        <div className="biz-panel biz-stack">
          <label className="biz-field">
            <span>Your server’s address</span>
            <input className="biz-input" type="url" inputMode="url" value={v.serverUrl} placeholder="https://sync.example.com" onChange={(e) => setV({ ...v, serverUrl: e.target.value })} />
          </label>
          <p className="biz-muted biz-small">Readings go straight there. PulsHealth never gets them. <a className="biz-link" href="/business/docs#server" target="_blank">What the server needs</a></p>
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
