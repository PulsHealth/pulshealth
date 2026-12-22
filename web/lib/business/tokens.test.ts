import { createHmac } from "node:crypto";
import { describe, expect, it } from "vitest";

import { collectionKey, displayCode, fixCode, inviteCode, memberToken, normalizeCode, personToken, signWebhook, webhookSecret } from "./tokens";

const SECRET = "s".repeat(32);
const ID = "5ea4d000-0000-4000-8000-000000000001";

describe("what a business and its people hold", () => {
  it("makes the person token the Go server makes (server/ingest/collection_keys_test.go)", () => {
    const key = `pck_${"A".repeat(43)}`;
    expect(personToken(key, ID)).toBe("pcm_aZgYdOJg0mU30fY4RyzJNypYnU0Ga9GblguYxNw8etQ");
    expect(personToken(key, ID.toUpperCase())).toBe(personToken(key, ID));
  });

  it("never gives two purposes or two secrets the same value", () => {
    const all = [SECRET, "t".repeat(32)].flatMap((s) => [memberToken(s, ID, ID), collectionKey(s, ID, 1), collectionKey(s, ID, 2), webhookSecret(s, ID), fixCode(s, ID), inviteCode(s, ID, "personal"), inviteCode(s, ID, "group")]);
    expect(new Set(all.map((v) => v.replace(/^[a-z]+_/, ""))).size).toBe(all.length);
    expect(collectionKey(SECRET, ID, 1)).toMatch(/^pck_[A-Za-z0-9_-]{43}$/);
  });

  it("reads a code the way people type it", () => {
    const code = inviteCode(SECRET, ID, "group");
    expect(code).toMatch(/^[0-9A-Z]{8}$/);
    expect(normalizeCode(` ${displayCode(code).toLowerCase()} `)).toBe(code);
  });

  it("signs a webhook over its time and exact body", () => {
    const signature = signWebhook("whsec_x", '{"a":1}', 1797857280000);
    expect(signature).toBe(`t=1797857280000,v1=${createHmac("sha256", "whsec_x").update('1797857280000.{"a":1}').digest("hex")}`);
    expect(signWebhook("whsec_x", '{"a":1}', 1797857280001)).not.toBe(signature);
  });
});
