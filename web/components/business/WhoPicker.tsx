"use client";

import { useState } from "react";

import { persons } from "@/lib/business/surveys";
import { Segments } from "./TypePicker";

export interface Group {
  /** The collection's public id. */
  id: string;
  title: string;
  /** What its people share: only that can set off a question. */
  shares: { key: string; name: string }[];
  people: { id: string; label: string }[];
}
/** `people`: `mem_` ids, or null for everyone. */
export interface Who {
  collection: string;
  people: string[] | null;
}
export const reached = (groups: Group[], who: Who): number => who.people?.length ?? groups.find((g) => g.id === who.collection)?.people.length ?? 0;

const LISTED = 200;
/** One collection, then everyone in it or some of them. */
export function WhoPicker({ groups, value, onChange, everyoneOnly = false }: { groups: Group[]; value: Who; onChange: (w: Who) => void; everyoneOnly?: boolean }) {
  const [find, setFind] = useState("");
  const people = groups.find((g) => g.id === value.collection)?.people ?? [];
  const some = value.people;
  const word = find.trim().toLowerCase();
  const matches = people.filter((p) => p.label.toLowerCase().includes(word));
  return (
    <div className="biz-stack">
      {groups.length > 1 && (
        <label className="biz-field">
          <span>Collection</span>
          <select className="biz-input" value={value.collection} onChange={(e) => onChange({ collection: e.target.value, people: null })}>
            {groups.map((g) => <option key={g.id} value={g.id}>{g.title}</option>)}
          </select>
        </label>
      )}
      {!everyoneOnly && (
        <Segments label="Who gets it" value={some === null ? "all" : "some"} options={[["all", `Everyone, ${persons(people.length)}`], ["some", some?.length ? `${persons(some.length)} chosen` : "Choose people"]]} onPick={(v) => onChange({ ...value, people: v === "all" ? null : (some ?? []) })} />
      )}
      {!everyoneOnly && some !== null && (
        <div>
          {people.length > 8 && <input className="biz-input" type="search" value={find} placeholder="Search people" aria-label="Search people" onChange={(e) => setFind(e.target.value)} />}
          <div className="biz-choose">
            {matches.slice(0, LISTED).map((p) => (
              <label key={p.id}>
                <input type="checkbox" checked={some.includes(p.id)} onChange={(e) => onChange({ ...value, people: e.target.checked ? [...some, p.id] : some.filter((x) => x !== p.id) })} />
                <span>{p.label}</span>
              </label>
            ))}
            {matches.length === 0 && <p className="biz-muted">Nobody matches.</p>}
            {matches.length > LISTED && <p className="biz-muted">Search to see the other {(matches.length - LISTED).toLocaleString("en-US")}.</p>}
          </div>
        </div>
      )}
    </div>
  );
}
