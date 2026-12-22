import { describe, expect, it } from "vitest";

import { parseReminders, type Reminders, reminderDue } from "./reminders";

const DAY = 86_400_000;
const since = 1_797_900_000_000;

describe("reminders", () => {
  it("accepts only the choices the form offers", () => {
    expect(parseReminders({ afterDays: 7, repeatDays: null })).toEqual({ afterDays: 7, repeatDays: null });
    expect(parseReminders({ afterDays: 2, repeatDays: 3 })).toEqual({ afterDays: 2, repeatDays: 3 });
    expect(parseReminders(null)).toBeNull();
    for (const [afterDays, repeatDays] of [[1, null], [NaN, null], [7, 1], [7, 0], ["7", null]]) expect(() => parseReminders({ afterDays, repeatDays } as Reminders)).toThrow("Choose when");
  });
  it("says when the next one is due", () => {
    const once = { afterDays: 7, repeatDays: null };
    const weekly = { afterDays: 7, repeatDays: 7 };
    expect(reminderDue(once, since, since + 4 * DAY)).toEqual({ at: since + 7 * DAY, past: false });
    expect(reminderDue(once, since, since + 9 * DAY)).toEqual({ at: since + 7 * DAY, past: true });
    expect(reminderDue(weekly, since, since + 9 * DAY)).toEqual({ at: since + 14 * DAY, past: false });
    expect(reminderDue(weekly, since, since + 14 * DAY)).toEqual({ at: since + 21 * DAY, past: false });
    expect(reminderDue(null, since)).toBeNull();
    expect(reminderDue(once, null)).toBeNull();
  });
});
