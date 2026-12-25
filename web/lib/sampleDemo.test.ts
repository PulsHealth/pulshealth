import { expect, it } from "vitest";
import { CATALOG } from "./catalog";
import { isCumulative } from "./metrics";
import { sampleDemo } from "./sampleDemo";
import { sleepSessions } from "./sleep";

const HEART = "HKQuantityTypeIdentifierHeartRate";
const STEPS = "HKQuantityTypeIdentifierStepCount";
const ZONE = "America/New_York";
const NOW = Date.parse("2026-11-04T20:10:00Z"); // a Wednesday, 15:10, days after the clocks changed

it("ends now, at local midnights, with matching weekdays", () => {
  const demo = sampleDemo(NOW, ZONE);
  expect(new Date(demo.today).toISOString()).toBe("2026-11-04T05:00:00.000Z");
  const steps = demo.daily[STEPS];
  expect(steps.at(-1)!.t).toBe(demo.today);
  expect(new Date(steps.at(-5)!.t).toISOString()).toBe("2026-10-31T04:00:00.000Z");
  expect(steps.length).toBeGreaterThan(365);
  // Long rides are for Sundays.
  const long = demo.workouts.filter((w) => w.activityType === "cycling" && w.distanceM! > 20_000);
  expect(long.length).toBeGreaterThan(5);
  for (const w of long) expect(new Intl.DateTimeFormat("en", { weekday: "short", timeZone: ZONE }).format(w.start)).toBe("Sun");
  for (const points of [...Object.values(demo.daily), ...Object.values(demo.hourly)]) {
    for (const p of points) expect(p.t <= NOW && Number.isFinite(p.value)).toBe(true);
  }
  expect(demo.workouts.every((w) => w.end <= NOW && w.route.every((p) => p.t >= w.start && p.t <= w.end))).toBe(true);
});

it("has every type, and today is a part of a day", () => {
  const demo = sampleDemo(NOW, ZONE);
  for (const { identifier } of CATALOG) {
    expect(demo.daily[identifier].length, identifier).toBeGreaterThan(50);
    expect(demo.latest[identifier].t, identifier).toBeLessThan(NOW);
  }
  const early = sampleDemo(Date.parse("2026-11-04T13:00:00Z"), ZONE).daily[STEPS].at(-1)!.value;
  expect(early).toBeLessThan(demo.daily[STEPS].at(-1)!.value);
});

it("does not repeat itself like a wave", () => {
  // A sine comes back to the same value after each period; people don't.
  const demo = sampleDemo(NOW, ZONE);
  const correlation = (v: number[], lag: number) => {
    const mean = v.reduce((a, b) => a + b, 0) / v.length;
    const at = (k: number) => v.slice(k).reduce((n, x, i) => n + (x - mean) * (v[i] - mean), 0);
    return at(lag) / at(0);
  };
  for (const { identifier } of CATALOG) {
    if (!isCumulative(identifier)) continue;
    const values = demo.daily[identifier].map((p) => p.value);
    for (let lag = 10; lag < 60; lag++) expect(Math.abs(correlation(values, lag)), `${identifier} ${lag}`).toBeLessThan(0.45);
  }
  const heart = demo.workoutSeries["demo-1"].find((s) => s.type === HEART)!;
  expect(heart.points.length).toBeGreaterThan(50);
});

it("sleeps at night, in stages", () => {
  const nights = sleepSessions(sampleDemo(NOW, ZONE).sleep, ZONE);
  expect(nights.length).toBeGreaterThan(330);
  for (const n of nights) {
    const hours = n.sources[0].asleep / 60;
    expect(hours).toBeGreaterThan(4);
    expect(hours).toBeLessThan(11);
  }
});
