import { describe, expect, it } from "vitest";
import { metric, parseArgs, requestDefinition, startOfDay } from "../../scripts/data-request.mjs";
import { definition } from "./model";

const user = "11111111-2222-4333-8444-555555555555";
const args = (...more: string[]) => parseArgs(["--user", user, "--url", "https://viewer.example/", ...more]);

describe("scripts/data-request.mjs", () => {
  it("reads what is asked for", () => {
    expect(metric("StepCount:sum:hour")).toEqual({ type: "HKQuantityTypeIdentifierStepCount", function: "sum", required: true, unit: "count", interval: "hour" });
    expect(metric("HKQuantityTypeIdentifierHeartRate:average:day:watch", false)).toEqual({ type: "HKQuantityTypeIdentifierHeartRate", function: "average", required: false, unit: "count/min", devices: "watch" });
    for (const bad of ["Nope:sum", "StepCount", "StepCount:average", "StepCount:raw:hour", "StepCount:sum:year", "StepCount:sum:hour:week", "WorkoutType:raw"]) {
      expect(() => metric(bad), bad).toThrow();
    }
  });
  it("makes a request the viewer accepts unchanged", () => {
    for (const more of [["--days", "62", "--time-zone", "America/Los_Angeles"], ["--once", "--days", "40", "--name", "Sam", "--message", "A test"]]) {
      const { options, error } = args("--ask", "StepCount:sum:hour", "--optional", "HeartRateVariabilitySDNN:average:month:watch", "--ask", "SleepAnalysis:raw", ...more);
      expect(error).toBeUndefined();
      const made = requestDefinition(options);
      expect(definition(made)).toEqual(made);
    }
  });
  it("starts at midnight where whoever asks lives, over a clock change", () => {
    const now = Date.parse("2026-12-24T03:30:00Z");
    expect(new Date(startOfDay(now, 0, "America/Los_Angeles")).toISOString()).toBe("2026-12-23T08:00:00.000Z");
    expect(new Date(startOfDay(now, 62, "America/Los_Angeles")).toISOString()).toBe("2026-10-22T07:00:00.000Z");
    expect(new Date(startOfDay(now, 0, "Asia/Kathmandu")).toISOString()).toBe("2026-12-23T18:15:00.000Z");
  });
  it("refuses what cannot work", () => {
    expect(args().error).toMatch(/--ask/);
    expect(args("--ask", "StepCount:sum", "--ask", "StepCount:raw").error).toMatch(/once/);
    expect(args("--ask", "StepCount:sum:month", "--once", "--days", "31").error).toMatch(/32/);
    expect(args("--ask", "StepCount:sum", "--url", "http://viewer.example").error).toMatch(/https/);
    expect(args("--ask", "StepCount:sum", "--time-zone", "Mars/Base").error).toMatch(/zone/);
    expect(parseArgs(["--user", "x", "--ask", "StepCount:sum"]).error).toMatch(/UUID/);
  });
});
