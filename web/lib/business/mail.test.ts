import { describe, expect, it } from "vitest";

import { signedCopyText } from "./mail";
import { BOXES, DATA_AGREEMENT, TERMS, TERMS_VERSION } from "./terms";

describe("the copy a business keeps", () => {
  it("holds everything it signed, and who signed when", () => {
    const text = signedCopyText({ to: "jonas@example.com", business: "Northside Strength", name: "Jonas Weber", at: new Date("2026-12-22T17:30:00Z") }, "https://app.example.com");
    expect(text).toContain("Jonas Weber (jonas@example.com) signed for Northside Strength on 2026-12-22 17:30 UTC.");
    expect(text).toContain(TERMS_VERSION);
    for (const part of [...BOXES.map((b) => b.label), ...TERMS.flatMap((c) => [c.title, c.text, ...(c.points ?? [])]), ...DATA_AGREEMENT.flat()]) expect(text).toContain(part);
  });
});
