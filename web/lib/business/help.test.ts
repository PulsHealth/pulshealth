import { describe, expect, it } from "vitest";

import { helpFor, helpMessage, phoneName } from "./help";
import { eventLabel, type Member } from "./members";

const member = (iosVersion: string | null, status: Member["status"]) =>
  ({ status, name: "Ana Lee", iosVersion, types: [{ type: "HKQuantityTypeIdentifierStepCount", lastSent: 1_760_000_000_000, access: "probably_off" }], readableSince: 1_760_000_000_000, lastCheckInAt: 1_760_000_000_000, serverError: null }) as unknown as Member;
const words = (version: string | null) => (["check_access", "limited", "quiet"] as const).map((status) => {
  const m = member(version, status), help = helpFor(m);
  return [help.title, help.why, helpMessage(m, "Example", "https://x.test/fix/1")].join(" | ");
}).join("\n") + eventLabel({ id: "1", type: "member.limited", detail: "", at: 0 }, version);

describe("what a business reads about a phone", () => {
  it("names the iPhone, also before the first check-in", () => {
    expect(phoneName(null)).toBe("iPhone");
    expect(words("27.0")).toContain("Apple does not let any app confirm it.");
    expect(words("27.0").match(/iPhone/g)).toHaveLength(4);
    expect(words(null)).toBe(words("27.0"));
  });
  it("names neither Apple nor an iPhone to someone with Android", () => {
    expect(words("Android 17")).not.toMatch(/iPhone|iOS|Apple/);
    expect(words("Android 17")).toContain("your phone stopped sending to Example");
  });
});
