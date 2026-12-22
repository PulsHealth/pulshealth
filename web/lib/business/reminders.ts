// When a phone reminds its person that their data stopped. A collection's
// setting: the phone reads it at each check-in and does the reminding itself,
// so whether one was shown is never known here. Safe in the browser.

import { InvalidInput } from "./definition";

export interface Reminders {
  /** Days without sending before the first one. */
  afterDays: number;
  /** Days between the ones after that; null for one only. */
  repeatDays: number | null;
}
export const AFTER_DAYS = [2, 3, 5, 7, 14];
export const REPEAT_DAYS = [3, 7];

const DAY = 86_400_000;

/** Null turns reminders off; anything else must be one of the choices offered. */
export function parseReminders(input: Reminders | null): Reminders | null {
  if (input === null) return null;
  const { afterDays, repeatDays } = input;
  if (!AFTER_DAYS.includes(afterDays) || (repeatDays !== null && !REPEAT_DAYS.includes(repeatDays))) throw new InvalidInput("Choose when to remind people.");
  return { afterDays, repeatDays };
}

/** When a phone last heard from at `since` is next due to remind its person, or when its only reminder was. */
export function reminderDue(r: Reminders | null, since: number | null, now = Date.now()): { at: number; past: boolean } | null {
  if (!r || since === null) return null;
  const first = since + r.afterDays * DAY;
  if (first > now) return { at: first, past: false };
  if (r.repeatDays === null) return { at: first, past: true };
  const every = r.repeatDays * DAY;
  return { at: first + (Math.floor((now - first) / every) + 1) * every, past: false };
}
