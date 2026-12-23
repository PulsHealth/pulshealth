import { describe, expect, it } from "vitest";

import { InvalidInput } from "./definition";
import { answerLabel, askedRounds, canNotice, isOneTap, parseQuestions, parseSchedule, type Schedule, roundsBetween, roundsFor, scheduleLabel, TEMPLATES } from "./surveys";

const at = (s: string) => Date.parse(`${s}Z`);
const NOW = at("2026-12-23T16:00:00");
const friday: Schedule = { repeat: "weekly", start: "2026-12-04", time: "17:00", dueDays: 2 };
const person = (joined: string, done: Record<string, number> = {}) => ({ joinedAt: at(joined), sentAt: at("2026-12-01T00:00:00"), done });

describe("a survey's rounds", () => {
  it("lists what was answered, what is open and the next 60 days", () => {
    const rounds = roundsFor(friday, person("2026-11-01T00:00:00", { "2026-12-04": 5, "2026-12-18": NOW }), NOW);
    // The 4th was answered too long ago to be in range only by its time.
    expect(rounds.map((r) => r.round)).toEqual(["2026-12-18", "2026-12-25", "2027-01-01", "2027-01-08", "2027-01-15", "2027-01-22", "2027-01-29", "2027-02-05", "2027-02-12", "2027-02-19"]);
    expect(rounds[1]).toEqual({ round: "2026-12-25", opens: "2026-12-25T17:00", due: "2026-12-27", answeredAt: null });
  });
  it("asks nobody about a time before they joined", () => {
    expect(roundsFor({ ...friday, repeat: "once", start: "2026-12-22" }, person("2026-12-26T00:00:00"), at("2026-12-24T12:00:00"))).toEqual([]);
  });
  it("starts a repeating one with the first asked after they joined", () => {
    const daily: Schedule = { repeat: "daily", start: "2026-12-01", time: "00:00", dueDays: 0 };
    const first = (s: Schedule, joined: string) => roundsFor(s, person(joined), at(joined))[0].round;
    expect(first(daily, "2026-12-23T19:54:00")).toBe("2026-12-23");
    // Five in the afternoon in Los Angeles, where it is still the 23rd.
    expect(first(daily, "2026-12-24T01:00:00")).toBe("2026-12-23");
    // Friday's is open until Sunday, but not for someone who joins on Saturday evening.
    expect(first(friday, "2026-12-19T18:00:00")).toBe("2026-12-25");
    expect(first({ ...friday, repeat: "once", start: "2026-12-18" }, "2026-12-19T18:00:00")).toBe("2026-12-18");
  });
  it("is a shorter month's last day", () => {
    expect(roundsBetween({ repeat: "monthly", start: "2026-12-31", time: "08:00", dueDays: 0 }, "2027-01-01", "2027-04-30").map((r) => r.round)).toEqual(["2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30"]);
  });
  it("goes to someone who joins after it was made, at once and only once", () => {
    const s: Schedule = { repeat: "joining", start: null, time: "00:00", dueDays: 14 };
    expect(roundsFor(s, person("2026-11-30T00:00:00"), NOW)).toEqual([]);
    expect(roundsFor(s, person("2026-12-20T03:00:00"), NOW)).toEqual([{ round: "joined", opens: "2026-12-19T00:00", due: "2027-01-03", answeredAt: null }]);
    expect(roundsFor(s, person("2026-12-02T03:00:00"), NOW)).toEqual([]);
  });
  it("is every day", () => {
    const daily = parseSchedule({ ...friday, repeat: "daily", dueDays: 0 }, NOW);
    expect(askedRounds(daily, NOW).slice(0, 2).map((r) => r.round)).toEqual(["2026-12-22", "2026-12-21"]);
    expect(roundsFor(daily, person("2026-12-23T00:00:00"), NOW).slice(0, 2).map((r) => r.round)).toEqual(["2026-12-22", "2026-12-23"]);
    expect(scheduleLabel(daily)).toBe("Every day");
  });
  it("has no rounds of ours when the phone notices the moment", () => {
    const after = (when: unknown) => parseSchedule({ repeat: "event", when, start: "2026-12-01", lockScreen: true }, NOW);
    const s = after({ kind: "shortSleep", hours: 6, name: "x" });
    expect(s).toEqual({ repeat: "event", when: { kind: "shortSleep", hours: 6 }, lockScreen: true, start: null, time: "00:00", dueDays: 1 });
    expect([askedRounds(s, NOW), roundsFor(s, person("2026-12-02T00:00:00"), NOW)]).toEqual([[], []]);
    const all = [{ kind: "workout" }, { kind: "noWorkout", days: 5 }, { kind: "reading", type: "HKQuantityTypeIdentifierBodyMass" }, { kind: "anytime" }].map(after);
    expect(all.map((x) => scheduleLabel(x))).toEqual(["After each workout", "After 5 days without a workout", "After a new reading: Body Weight", "Whenever they like"]);
    const runs = after({ kind: "workout", minutes: 10, activities: ["cycling", "running"] });
    expect([runs.when, scheduleLabel(runs)]).toEqual([{ kind: "workout", minutes: 10, activities: ["running", "cycling"] }, "After each workout of at least 10 minutes: running, cycling"]);
    const shares = [{ key: "HKQuantityTypeIdentifierBodyMass", name: "Body Weight" }, { key: "daily:HKQuantityTypeIdentifierStepCount", name: "Steps" }];
    expect([s, ...all].map((x) => canNotice(x.when!, shares))).toEqual([false, false, false, true, true]);
  });
  it("shows the business the latest first", () => {
    expect(askedRounds(friday, NOW).map((r) => r.round)).toEqual(["2026-12-18", "2026-12-11", "2026-12-04"]);
  });
  it("reads as a person would say it", () => {
    expect([friday, { ...friday, repeat: "monthly" as const, start: "2026-12-02" }, { ...friday, repeat: "once" as const }].map((s) => scheduleLabel(s))).toEqual(["Every Friday", "Every month on the 2nd", "Once, Dec 4"]);
  });
  it("refuses a schedule that cannot be", () => {
    for (const bad of [{ ...friday, start: "2026-02-30" }, { ...friday, time: "25:00" }, { ...friday, dueDays: 7 }, { ...friday, repeat: "hourly" }, { ...friday, repeat: "daily" }, { repeat: "event", when: { kind: "birthday" } }, { repeat: "event", when: { kind: "shortSleep", hours: 1 } }, { repeat: "event", when: { kind: "workout", minutes: 1 } }, { repeat: "event", when: { kind: "workout", activities: ["chess"] } }, null]) expect(() => parseSchedule(bad, NOW)).toThrow(InvalidInput);
    expect(parseSchedule(friday, NOW)).toEqual(friday);
  });
});

describe("a survey's questions", () => {
  it("takes every one it offers to start from", () => {
    for (const t of TEMPLATES.filter((x) => x.questions.length > 0)) expect(parseQuestions(t.questions.map((q, i) => ({ ...q, id: `q${i}` })))).toHaveLength(t.questions.length);
  });
  it("keeps only what a question of that kind has", () => {
    expect(parseQuestions([{ id: "q1", kind: "number", text: " Waist ", unit: "cm", options: ["x"], required: 1 }])).toEqual([{ id: "q1", kind: "number", text: "Waist", unit: "cm", required: false }]);
  });
  it("refuses one nobody could answer", () => {
    const q = { id: "q1", kind: "text", text: "Hi?", required: true };
    for (const bad of [[], [q, q], [{ ...q, text: " " }], [{ ...q, kind: "photo" }], [{ ...q, kind: "choice", options: ["one", ""] }], [{ ...q, kind: "choice", options: ["a", "a"] }], [{ ...q, kind: "scale", min: 1, max: 100 }]]) expect(() => parseQuestions(bad)).toThrow(InvalidInput);
  });
  it("is one tap when the first question is and the rest can wait", () => {
    const [ask, more] = [{ id: "a", kind: "choice" as const, text: "", options: ["1", "2", "3", "4"], multiple: false, required: true }, { id: "b", kind: "text" as const, text: "", required: false }];
    expect([[ask, more], [{ ...ask, kind: "yesno" as const }], [ask, { ...more, required: true }], [{ ...ask, multiple: true }], [{ ...ask, options: [..."12345"] }], [more], []].map(isOneTap)).toEqual([true, true, false, false, false, false, false]);
  });
  it("says what kind of answer it takes", () => {
    expect(answerLabel({ id: "a", kind: "scale", text: "", min: 1, max: 10, required: true })).toBe("1 to 10");
    expect(answerLabel({ id: "a", kind: "number", text: "", unit: "cm", required: false })).toBe("Number, cm, optional");
  });
});
