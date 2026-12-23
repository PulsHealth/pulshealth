// The collections a message or a survey can go to, with their people, for the
// pages that write one. Server-only.

import type { Group } from "@/components/business/WhoPicker";
import type { QueryFn } from "../db";
import { type Collection, isOver, listCollections } from "./collections";
import { items, parseDefinition } from "./definition";
import { peopleOf } from "./inbox";

export async function readGroups(q: QueryFn): Promise<{ collections: Collection[]; groups: Group[]; hosts: Record<string, string> }> {
  const collections = await listCollections(q);
  const open = collections.filter((c) => !isOver(c));
  const groups: Group[] = [];
  for (const c of open) groups.push({ id: c.publicId, title: c.title, shares: items(parseDefinition(c.definition)).map(({ key, name }) => ({ key, name })), people: (await peopleOf(q, c.id)).map((p) => ({ id: p.publicId, label: p.label })) });
  return { collections, groups, hosts: Object.fromEntries(open.map((c) => [c.publicId, new URL(c.serverUrl).host])) };
}

/** Where the form starts: one person from their page, one collection from its page, else the one with the most people. */
export function startWith(groups: Group[], person?: string, collection?: string): { collection: string; people: string[] | null } {
  const theirs = person ? groups.find((g) => g.people.some((p) => p.id === person)) : undefined;
  if (theirs) return { collection: theirs.id, people: [person!] };
  const named = groups.find((g) => g.id === collection);
  return { collection: (named ?? [...groups].sort((a, b) => b.people.length - a.people.length)[0]).id, people: null };
}
