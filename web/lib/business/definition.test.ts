import { describe, expect, it } from "vitest";

import { atJoining, type Definition, historyStart, InvalidInput, itemName, items, narrow, parseDefinition, parseSelection, widen, WORKOUT } from "./definition";

const WEIGHT = "HKQuantityTypeIdentifierBodyMass";
const STEPS = "HKQuantityTypeIdentifierStepCount";
const asked: Definition = { types: [WORKOUT, WEIGHT], daily: [STEPS], workouts: ["enhanced"], routes: "optional", cadence: "ongoing", history: "12m", known: "name" };

describe("what a collection asks for", () => {
  it("keeps a good definition and drops what it does not know", () => {
    expect(parseDefinition({ ...asked, extra: 1 })).toEqual(asked);
    // Routes and workout detail mean nothing without workouts.
    expect(parseDefinition({ ...asked, types: [WEIGHT] })).toMatchObject({ routes: "off", workouts: [] });
  });
  it.each([
    ["nothing", { ...asked, types: [], daily: [] }],
    ["an unknown type", { ...asked, types: ["HKQuantityTypeIdentifierNope"] }],
    ["a type both ways", { ...asked, daily: [WEIGHT, STEPS] }],
    ["a daily value sleep does not have", { ...asked, daily: ["HKCategoryTypeIdentifierSleepAnalysis"] }],
    ["an unknown cadence", { ...asked, cadence: "hourly" }],
    ["no object", null],
  ])("refuses %s", (_, value) => expect(() => parseDefinition(value)).toThrow(InvalidInput));

  it("keeps what a request asks later out of the invitation", () => {
    const later = parseDefinition({ ...asked, optional: [WEIGHT], later: [WEIGHT, WORKOUT] });
    // Only something nobody has to share can wait.
    expect(later.later).toEqual([WEIGHT]);
    expect(atJoining(later).types).toEqual([WORKOUT]);
    expect(atJoining(asked)).toBe(asked);
  });
  it("asks for any value and period the app offers", () => {
    const HEART = "HKQuantityTypeIdentifierHeartRate";
    const hourly = parseDefinition({ ...asked, aggregates: [`${HEART}:max:hour`] });
    expect(items(hourly).at(-1)).toEqual({ key: `aggregate:${HEART}:max:hour`, name: "Heart Rate", detail: "The highest of each hour", optional: false });
    expect(itemName(`aggregate:${HEART}:max:hour`)).toBe("Heart Rate");
    // Without any, the definition is what it was, and so is consentVersion.
    expect(parseDefinition({ ...asked, aggregates: [] })).not.toHaveProperty("aggregates");
    for (const bad of [`${HEART}:sum:hour`, `${HEART}:max:minute`, `${HEART}:duration:day`, `${HEART}:max`, `${HEART}:max:hour:watch`, `${HEART}:average:day`, `${WEIGHT}:max:week`, "HKx:max:hour", 5]) {
      expect(() => parseDefinition({ ...asked, aggregates: [bad] }), String(bad)).toThrow(InvalidInput);
    }
    const wide = widen(asked, { types: [], daily: [], aggregates: [`${HEART}:min:month`], workouts: [], routes: "off" });
    expect(wide.keys).toEqual([`aggregate:${HEART}:min:month`]);
    expect(narrow(wide.definition, wide.keys)).toEqual(parseDefinition(asked));
  });
  it("lets a person leave out only what is optional", () => {
    const keys = items(asked).map((i) => i.key);
    expect(keys).toEqual([WORKOUT, "routes", WEIGHT, `daily:${STEPS}`]);
    expect(parseSelection(asked, keys.filter((k) => k !== "routes"))).not.toContain("routes");
    expect(() => parseSelection(asked, keys.filter((k) => k !== WEIGHT))).toThrow(/leaves out/);
    expect(() => parseSelection({ ...asked, routes: "required" }, keys.filter((k) => k !== "routes"))).toThrow(/leaves out/);
    // Not on an older iPhone, so not missing; but never both, and never nothing.
    expect(parseSelection(asked, keys.filter((k) => k !== WEIGHT), [WEIGHT])).not.toContain(WEIGHT);
    expect(() => parseSelection(asked, keys, [WEIGHT])).toThrow(/both/);
    expect(() => parseSelection(asked, [], keys)).toThrow(/empty/);
    expect(() => parseSelection(asked, [...keys, "HKQuantityTypeIdentifierHeartRate"])).toThrow(/does not ask/);
  });

  it("starts history where the invitation says", () => {
    const joined = Date.UTC(2026, 11, 22);
    expect(historyStart("all", joined)).toBeNull();
    expect(historyStart("today", joined)).toBe(joined);
    expect(historyStart("30d", joined)).toBe(Date.UTC(2026, 10, 22));
    expect(historyStart("12m", joined)).toBe(Date.UTC(2025, 11, 22));
  });
});
