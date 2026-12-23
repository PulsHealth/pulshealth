import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

import { aiPrompt, amountOf, COMMON, EVERYTHING, NOTHING, readAnswer, USUAL, withAmount, withoutTypes, withTypes } from "./choose";
import { parseDefinition, REQUESTABLE, WORKOUT } from "./definition";

const STEPS = "HKQuantityTypeIdentifierStepCount";
const WEIGHT = "HKQuantityTypeIdentifierBodyMass";
const HEART = "HKQuantityTypeIdentifierHeartRate";
const SLEEP = "HKCategoryTypeIdentifierSleepAnalysis";
const rest = { cadence: "ongoing", history: "12m", known: "name" };

describe("ready-made sets", () => {
  it("are collections the server accepts", () => {
    for (const { aggregates, ...set } of [USUAL, COMMON, EVERYTHING]) {
      expect(aggregates).toEqual([]);
      expect(parseDefinition({ ...set, ...rest })).toMatchObject(set);
    }
    expect(EVERYTHING.types.length + EVERYTHING.daily.length).toBe(REQUESTABLE.length);
  });
  it("match the app's Common Set", () => {
    const swift = readFileSync(new URL("../../../PulsHealth/Sources/RawSamplesPickerView.swift", import.meta.url), "utf8");
    const app = [...swift.slice(swift.indexOf("enum TypePresets"), swift.indexOf("struct RawSamplesPickerView")).matchAll(/"(HK\w+)"/g)].map((m) => m[1]);
    expect([...COMMON.types, ...COMMON.daily].sort()).toEqual([...app, WORKOUT].sort());
  });
  it("add and remove a category without touching the rest", () => {
    const daily = { ...NOTHING, types: [STEPS] };
    expect(withTypes(daily, [STEPS, WEIGHT])).toMatchObject({ types: [STEPS, WEIGHT], daily: [] });
    expect(withoutTypes(USUAL, [WORKOUT])).toMatchObject({ workouts: [], routes: "off", daily: [STEPS] });
  });
});

describe("how one type is sent", () => {
  it("goes from every reading to a value of a period and back, in one list at a time", () => {
    const steps = REQUESTABLE.find((t) => t.identifier === STEPS)!;
    const weekly = withAmount(USUAL, steps, { fn: "sum", period: "week" });
    expect([amountOf(USUAL, steps), amountOf(weekly, steps), weekly.daily, weekly.aggregates]).toEqual([{ fn: "sum", period: "day" }, { type: STEPS, fn: "sum", period: "week" }, [], [`${STEPS}:sum:week`]]);
    expect(withAmount(weekly, steps, { fn: "sum", period: "day" })).toEqual(USUAL);
    expect(withAmount(weekly, steps, "each")).toMatchObject({ types: [...USUAL.types, STEPS], daily: [], aggregates: [] });
    expect(withoutTypes(weekly, [STEPS]).aggregates).toEqual([]);
  });
});

describe("an AI assistant's answer", () => {
  it("names every type in the prompt, and its own example loads", () => {
    for (const p of [aiPrompt({ collection: true, studies: true }), aiPrompt({ collection: false })]) {
      for (const t of REQUESTABLE) expect(p).toContain(t.identifier);
      const { loaded, skipped } = readAnswer(p.slice(0, p.indexOf("- types:")));
      expect(skipped).toEqual([]);
      expect(parseDefinition({ ...rest, ...loaded })).toMatchObject({ daily: [STEPS], routes: "off" });
    }
  });
  it("is read with words around it, and mistakes are put right or named", () => {
    const answer = `Here you go!\n\`\`\`json\n${JSON.stringify({ title: " Sleep ", types: [STEPS, "HKMadeUp"], daily: [STEPS, SLEEP], routes: "always", history: "30d", known: 4 })}\n\`\`\`\nPaste it in.`;
    expect(readAnswer(answer)).toEqual({ loaded: { title: "Sleep", types: [SLEEP], daily: [STEPS], aggregates: [], workouts: [], routes: "off", history: "30d" }, skipped: ["HKMadeUp"] });
  });
  it("may ask for another value or period, once for each type", () => {
    const answer = JSON.stringify({ types: [WEIGHT], daily: [], aggregates: [`${HEART}:max:hour`, `${HEART}:min:hour`, `${STEPS}:sum:day`, `${WEIGHT}:average:week`, `${STEPS}:max:day`] });
    expect(readAnswer(answer)).toMatchObject({ loaded: { types: [WEIGHT], daily: [STEPS], aggregates: [`${HEART}:max:hour`] }, skipped: [`${STEPS}:max:day`] });
  });
  it.each(["", "Sure, what do you do?", '{ "types": [', '{ "types": ["HKMadeUp"] }', "{}"])("is refused: %s", (text) => expect(() => readAnswer(text)).toThrow());
});
