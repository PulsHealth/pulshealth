import test from "node:test";
import assert from "node:assert/strict";
import { getCatalog } from "../src/lib/catalog";
import { buildLink, defaultDetail, isUsableServer, isUserID, linkType, qrRows, readPairing, WORKOUTS, type LinkDraft } from "../src/lib/link-builder";
import { readSetupLink } from "../src/lib/setup-link";

const steps = "HKQuantityTypeIdentifierStepCount";
const weight = "HKQuantityTypeIdentifierBodyMass";
const draft: LinkDraft = {
  kind: "setup", server: "https://sync.example.test", token: "a+b/==", user: "5ea4d000-0000-4000-8000-000000000001",
  data: { [weight]: "readings", [steps]: { fn: "sum", period: "day" }, [WORKOUTS]: "readings" }, enhanced: true, routes: false,
  from: "2026-11-22", to: "2026-12-21",
};

test("Ongoing makes a setup link, without the dates", () => {
  assert.equal(buildLink(draft), "https://pulshealth.com/setup/#url=https%3A%2F%2Fsync.example.test&token=a%2Bb%2F%3D%3D"
    + `&user=${draft.user}&types=${weight},${WORKOUTS}&daily=${steps}&workouts=enhanced`);
});

test("Once makes a one-time link that its page opens", () => {
  const link = buildLink({ ...draft, kind: "once" });
  assert.ok(link);
  assert.ok(link.startsWith("https://pulshealth.com/once/#") && link.endsWith("&from=2026-11-22&to=2026-12-21"));
  const read = readSetupLink(new URL(link).hash, "once");
  assert.ok(read.state === "ready");
  assert.equal(new URLSearchParams(read.appLink.split("?")[1]).get("token"), draft.token);
  assert.ok(!buildLink({ ...draft, kind: "once", from: "", to: "" })?.includes("from="));
});

test("there is no link until the app would take it", () => {
  for (const part of [
    { server: "sync.example.test" }, { server: "http://sync.example.test" }, { token: " " }, { user: "client-1" }, { data: {} },
    { kind: "once" as const, from: "2026-12-22" },
  ]) assert.equal(buildLink({ ...draft, ...part }), null, JSON.stringify(part));
});

test("workout options go only with workouts", () => {
  assert.ok(!buildLink({ ...draft, routes: true, data: { [steps]: { fn: "sum", period: "day" } } })?.includes("workouts="));
});

test("fields are judged one by one", () => {
  assert.ok(isUsableServer(" http://192.168.1.20:8080 ") && !isUsableServer("ftp://x"));
  assert.ok(isUserID(draft.user) && !isUserID("1042"));
});

test("a pasted pairing link fills in the server, the token and its person", () => {
  const link = `puls://pair?url=https%3A%2F%2Fsync.example.test&token=a%2Bb%2F%3D%3D&user=${draft.user}`;
  const fields = { server: draft.server, token: draft.token, user: draft.user };
  assert.deepEqual(readPairing(link), fields);
  assert.deepEqual(readPairing(`Pairing payload:\n  <${link}>\n`), fields);
  for (const text of ["", "https://sync.example.test", link.replace("pair", "once"), "puls://pair?url=https%3A%2F%2Fa.test"]) {
    assert.equal(readPairing(text), null, text);
  }
});

test("asking for everything makes a whole link, too long for a QR code", () => {
  const types = getCatalog().types.map(linkType);
  const link = buildLink({ ...draft, data: Object.fromEntries(types.map((type) => [type.id, defaultDetail(type)])) });
  assert.ok(link);
  for (const { id } of types) assert.ok(link.includes(id), id);
  assert.equal(qrRows(link), null);
  const code = qrRows(buildLink(draft)!);
  assert.ok(code && code.length === code[0].length);
});

test("daily values follow the app's rule", () => {
  const types = new Map(getCatalog().types.map((type) => [type.identifier, linkType(type)]));
  assert.deepEqual(types.get(steps)?.functions, ["sum", "mostRecent"]);
  assert.deepEqual(types.get(weight)?.functions, ["average", "min", "max", "mostRecent"]);
  assert.deepEqual(types.get("HKCategoryTypeIdentifierSleepAnalysis")?.functions, []);
  assert.deepEqual(types.get(WORKOUTS)?.functions, []);
  assert.deepEqual(defaultDetail(types.get(steps)!), { fn: "sum", period: "day" });
  assert.equal(defaultDetail(types.get(weight)!), "readings");
});

test("another kind of value or period goes in aggregates", () => {
  const link = buildLink({ ...draft, data: { [weight]: { fn: "average", period: "day" }, [steps]: { fn: "sum", period: "week" }, HKQuantityTypeIdentifierHeartRate: { fn: "max", period: "hour" } } });
  assert.ok(link?.endsWith(`&daily=${weight}&aggregates=HKQuantityTypeIdentifierHeartRate%3Amax%3Ahour,${steps}%3Asum%3Aweek`), String(link));
  const read = readSetupLink(new URL(link!).hash);
  assert.ok(read.state === "ready" && read.appLink.includes("aggregates=HKQuantityTypeIdentifierHeartRate%3Amax%3Ahour"));
});
