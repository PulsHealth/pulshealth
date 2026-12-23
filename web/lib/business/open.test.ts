import { describe, expect, it } from "vitest";

import { detailOf } from "./open";

describe("detailOf", () => {
  it("names what fits in one line", () => {
    expect(detailOf(["Workouts"])).toBe("Workouts");
    expect(detailOf(["Workouts", "Weight"])).toBe("Workouts and weight");
    expect(detailOf(["Steps", "VO2 Max", "Weight"])).toBe("Steps, VO2 max and weight");
    const many = ["Workouts", "Heart Rate Variability", "Resting Heart Rate", "Respiratory Rate", "Weight"];
    expect(detailOf(many)).toBe("Workouts, heart rate variability and 3 more");
    expect(detailOf(many).length).toBeLessThanOrEqual(60);
    expect(detailOf(["x".repeat(80), "Weight"])).toBe("2 kinds of data");
  });
});
