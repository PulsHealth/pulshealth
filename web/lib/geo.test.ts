import { describe, expect, it } from "vitest";
import { climb, routeSummary } from "./geo";

// Two hills of 36 m, from 55 m up to 73, down to 37, and back twice.
const hills = (points: number) => Array.from({ length: points + 1 }, (_, i) => 55 + 18 * Math.sin((i / points) * 4 * Math.PI));

describe("climb", () => {
  it("counts a slow climb the same however often the watch records", () => {
    for (const points of [100, 300, 3000]) {
      const { gain, loss } = climb(hills(points));
      expect(gain).toBeCloseTo(72, 0);
      expect(loss).toBeCloseTo(72, 0);
    }
  });

  it("does not add up the wobble of a flat route", () => {
    const flat = Array.from({ length: 3000 }, (_, i) => 10 + Math.sin(i * 1.7) + 0.4 * Math.sin(i * 0.3));
    expect(climb(flat)).toEqual({ gain: 0, loss: 0 });
  });

  it("adds little for the wobble on a real climb", () => {
    const noisy = hills(3000).map((a, i) => a + Math.sin(i * 1.7));
    expect(climb(noisy).gain).toBeGreaterThan(71);
    expect(climb(noisy).gain).toBeLessThan(78);
  });

  it("handles one way up, one way down, and nothing", () => {
    expect(climb([0, 0.5, 1, 40])).toEqual({ gain: 40, loss: 0 });
    expect(climb([40, 39.5, 0])).toEqual({ gain: 0, loss: 40 });
    expect(climb([5])).toEqual({ gain: 0, loss: 0 });
    expect(climb([])).toEqual({ gain: 0, loss: 0 });
  });
});

describe("routeSummary", () => {
  it("skips fixes without an altitude", () => {
    const route = [50, null, 60, null, 45].map((altitude, i) => ({ t: i * 1000, lat: 0, lon: i / 1000, altitude, speed: null }));
    expect(routeSummary(route)).toMatchObject({ elevGainM: 10, elevLossM: 15, minAltM: 45, maxAltM: 60, hasAltitude: true });
  });
});
