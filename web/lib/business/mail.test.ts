import { describe, expect, it } from "vitest";

import { helpAlertText, signedCopyText } from "./mail";
import { BOXES, DATA_AGREEMENT, TERMS, TERMS_VERSION } from "./terms";

describe("the copy a business keeps", () => {
  it("holds everything it signed, and who signed when", () => {
    const text = signedCopyText({ to: "jonas@example.com", business: "Northside Strength", name: "Jonas Weber", at: new Date("2026-12-22T17:30:00Z") }, "https://app.example.com");
    expect(text).toContain("Jonas Weber (jonas@example.com) signed for Northside Strength on 2026-12-22 17:30 UTC.");
    expect(text).toContain(TERMS_VERSION);
    for (const part of [...BOXES.map((b) => b.label), ...TERMS.flatMap((c) => [c.title, c.text, ...(c.points ?? [])]), ...DATA_AGREEMENT.flat()]) expect(text).toContain(part);
  });
});

describe("the daily email", () => {
  it("counts who waits and who needs help, and names nobody", () => {
    const base = "https://app.example.com";
    expect(helpAlertText(1, 0, base)).not.toContain("approve");
    expect(helpAlertText(0, 2, base)).toContain("2 people wait for you to approve them.\nApprove them: https://app.example.com/business/people?show=asked");
    expect(helpAlertText(0, 2, base)).not.toContain("stopped");
    expect(helpAlertText(3, 1, base)).toMatch(/1 person waits[^]*3 people’s data/);
  });
});
