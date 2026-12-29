import test from "node:test";
import assert from "node:assert/strict";
import { appLinks } from "../scripts/app-links";

test("only whole links open in the app", () => {
  const [detail] = JSON.parse(appLinks("ABCDE12345.com.example.Puls")).applinks.details;
  assert.deepEqual(detail.appIDs, ["ABCDE12345.com.example.Puls"]);
  assert.ok(detail.components.every((c: Record<string, string>) => /^\/(setup|once|request)\/?$/.test(c["/"]) && c["#"] === "?*"));
  assert.throws(() => appLinks("com.example.Puls"));
});
