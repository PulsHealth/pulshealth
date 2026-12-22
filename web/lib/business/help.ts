// What to say about someone whose phone needs help: to the business, and in
// the message the business sends them.

import { itemName } from "./definition";
import type { Member } from "./members";

const day = (t: number | null): string => (t === null ? "" : new Date(t).toLocaleDateString("en-US", { month: "long", day: "numeric", timeZone: "UTC" }));
/** "body weight and steps" */
export function named(types: string[]): string {
  const names = types.map((t) => itemName(t).toLowerCase());
  return names.length < 2 ? (names[0] ?? "data") : `${names.slice(0, -1).join(", ")} and ${names.at(-1)}`;
}

export interface Help {
  title: string;
  /** After "Name: ". */
  short: string;
  why: string;
  /** The person can fix it, so there is a message to send them. */
  forPerson: boolean;
}

export function helpFor(m: Member): Help {
  const off = m.types.filter((t) => t.access === "probably_off");
  const what = named(off.map((t) => t.type));
  const since = day(off.map((t) => t.lastSent ?? 0).sort((a, b) => a - b)[0] || null);
  switch (m.status) {
    case "check_access":
      return {
        title: `${what[0].toUpperCase()}${what.slice(1)} stopped${since ? ` on ${since}` : ""}`,
        short: `${what} stopped ${since}`.trim(),
        why: "The phone still connects, so Health access is probably off for this. Apple does not let any app confirm that.",
        forPerson: true,
      };
    case "quiet":
      return {
        title: `No contact since ${day(m.lastCheckInAt)}`,
        short: `no contact since ${day(m.lastCheckInAt)}`,
        why: "Phone off, app deleted, or background refresh off.",
        forPerson: true,
      };
    case "limited":
      return {
        title: "iPhone shares less history than you asked for",
        short: "sharing limited history",
        why: `Health access for PulsHealth is limited to readings since ${day(m.readableSince)}.`,
        forPerson: true,
      };
    default:
      return {
        title: m.serverError === "unauthorized" ? "Your server refuses this phone" : "This phone cannot reach your server",
        short: m.serverError === "unauthorized" ? "refused by your server" : "cannot reach your server",
        why: m.serverError === "unauthorized" ? "Check that your server has this collection’s key." : "Check that your server is running at its address.",
        forPerson: false,
      };
  }
}

export function helpMessage(m: Member, business: string, fix: string): string {
  // A name may be an email address; "Hi dana@…" reads badly.
  const first = m.name && !m.name.includes("@") ? ` ${m.name.split(/\s+/)[0]}` : "";
  const off = m.types.filter((t) => t.access === "probably_off").map((t) => t.type);
  const what = m.status === "check_access" ? `your ${named(off)} stopped reaching ${business}` : m.status === "limited" ? `your iPhone shares only part of your history with ${business}` : `your iPhone stopped sending to ${business}`;
  return `Hi${first}, ${what}. This page shows how to turn it back on, it takes a minute: ${fix}`;
}
