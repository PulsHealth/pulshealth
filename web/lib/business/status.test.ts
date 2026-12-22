import { describe, expect, it } from "vitest";

import { eventFor, type StatusFacts, statusOf } from "./status";

const now = Date.UTC(2026, 11, 22);
const DAY = 86_400_000;
const fine: StatusFacts = { state: "joined", firstDataAt: now - 9 * DAY, lastCheckInAt: now - 1000, serverError: null, someTypeEmpty: false, readableSince: null, wantedSince: now - 300 * DAY };

describe("someone's status", () => {
  it.each<[string, Partial<StatusFacts>]>([
    ["active", {}],
    ["waiting", { firstDataAt: null }],
    ["waiting", { firstDataAt: null, lastCheckInAt: now - 30 * DAY }],
    ["server_refused", { firstDataAt: null, serverError: "unauthorized" }],
    ["server_refused", { serverError: "unreachable" }],
    ["quiet", { lastCheckInAt: now - 3 * DAY - 1 }],
    ["active", { lastCheckInAt: now - 3 * DAY + 1000 }],
    ["check_access", { someTypeEmpty: true }],
    ["limited", { readableSince: now - 30 * DAY }],
    ["active", { readableSince: now - 300 * DAY + 1000 }],
    ["limited", { readableSince: now - 30 * DAY, wantedSince: null }],
    ["paused", { state: "paused", lastCheckInAt: now - 30 * DAY }],
    ["left", { state: "left", someTypeEmpty: true }],
  ])("is %s for %j", (want, facts) => expect(statusOf({ ...fine, ...facts }, now)).toBe(want));

  it("tells the business once when it changes", () => {
    expect(eventFor("active", "active")).toBeNull();
    expect(eventFor("active", "quiet")).toBe("member.quiet");
    expect(eventFor("quiet", "active")).toBe("member.recovered");
    expect(eventFor("quiet", "limited")).toBe("member.recovered");
    expect(eventFor("active", "limited")).toBe("member.limited");
    expect(eventFor("waiting", "active")).toBeNull();
  });
});
