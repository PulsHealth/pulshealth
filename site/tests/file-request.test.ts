import test from "node:test";
import assert from "node:assert/strict";
import { appLinks } from "../scripts/app-links";
import { readRequestLink, type FileRequest } from "../src/lib/file-request";

const now = Date.parse("2026-12-29T20:00:00Z");
const steps = { type: "HKQuantityTypeIdentifierStepCount", function: "sum" };
const heart = "HKQuantityTypeIdentifierHeartRate";
const base = {
  version: 1, id: "fc4060c4-3049-4656-aa4a-85f4c50c7c87", title: "Request from Sam", requester: "Sam",
  purpose: "For our running challenge", contact: "Not given", startDay: "2026-12-21", endDay: "2026-12-27",
  expiresAt: now + 86_400_000, metrics: [steps] as object[], format: "csv",
};
const hash = (fields: object) => `#data=${Buffer.from(JSON.stringify(fields)).toString("base64url")}`;
const state = (changes: object) => readRequestLink(hash({ ...base, ...changes }), now).state;
function read(changes: object): FileRequest {
  const link = readRequestLink(hash({ ...base, ...changes }), now);
  assert.ok(link.state === "ready" && link.request, JSON.stringify(changes));
  return link.request;
}

test("a request is shown as the app's review shows it, and passed on unchanged", () => {
  const link = readRequestLink(hash(base), now);
  assert.deepEqual(link, {
    state: "ready", appLink: `puls://request?data=${hash(base).slice(6)}`,
    request: {
      name: "Sam", message: "For our running challenge", contact: null, title: null, routes: false, goesTo: null,
      types: [{ type: steps.type, detail: "One total a day" }], dates: "Dec 21 to Dec 27, 2026",
    },
  });
});

test("what its author left out is not shown", () => {
  const request = read({ title: "Request for health data", requester: "No name given", purpose: "Not given" });
  assert.deepEqual([request.name, request.message, request.title], [null, null, null]);
  assert.equal(read({ title: "Monthly activity" }).title, "Monthly activity");
});

test("a type is listed once, with everything asked of it", () => {
  const request = read({ version: 2, metrics: [
    { type: heart, function: "max", interval: "hour", devices: "watch" }, steps, { type: heart }, { type: heart, function: "average" },
  ] });
  assert.deepEqual(request.types, [
    { type: heart, detail: "Every reading, the highest of each hour from Apple Watch, and one average a day" },
    { type: steps.type, detail: "One total a day" },
  ]);
});

test("workouts say what comes with them", () => {
  const metrics = [{ type: "HKWorkoutTypeIdentifier" }];
  assert.equal(read({ metrics }).types[0].detail, "Every workout, without its route");
  const all = read({ metrics, workouts: ["enhanced", "routes"] });
  assert.equal(all.types[0].detail, "Each workout, with heart rate, pace and splits");
  assert.equal(all.routes, true);
  assert.equal(read({ metrics: [steps], workouts: ["routes"] }).routes, false);
});

test("where the file goes is the server's own host or a plain address", () => {
  assert.equal(read({ email: "sam@example.com" }).goesTo, "sam@example.com");
  const destination = { name: "Trusted Clinic", url: "https://files.example.org/upload" };
  assert.equal(read({ destination }).goesTo, "files.example.org");
  for (const changes of [
    { email: "sam@example.com, eve@example.com" }, { email: "Sam <sam@example.com>" }, { email: "sam@example.com", destination },
    ...["http://a.example", "https://a@b.example", "https://a.example/?x", "https://a.example/#x", "https://a.example\\@b.example", "javascript:alert(1)"]
      .map((url) => ({ destination: { name: "x", url } })),
  ]) assert.equal(state(changes), "broken", JSON.stringify(changes));
});

test("dates name the year once, or both", () => {
  assert.equal(read({ startDay: "2025-12-21" }).dates, "Dec 21, 2025 to Dec 27, 2026");
  assert.equal(read({ startDay: "2026-12-27" }).dates, "Dec 27, 2026");
});

test("an old request says so", () => {
  assert.equal(state({ expiresAt: now }), "expired");
});

test("a later version is left to the app", () => {
  const link = readRequestLink(hash({ version: 3, anything: true }), now);
  assert.ok(link.state === "ready" && link.request === null);
});

test("what the app would refuse is not offered", () => {
  assert.deepEqual(readRequestLink("", now), { state: "none" });
  for (const text of ["#data=", "#data=a&data=b", "#data=a%26x", "#url=a", "#data=eyJ2_-1", "#data=bnVsbA", `#data=${"a".repeat(2800)}`])
    assert.deepEqual(readRequestLink(text, now), { state: "broken" }, text.slice(0, 20));
  for (const changes of [
    { version: 0 }, { id: "x" }, { requester: "" }, { requester: "\u202e" }, { purpose: "a\nb" }, { purpose: "x".repeat(301) }, { title: 7 },
    { startDay: "2026-02-30" }, { startDay: "2026-12-28" }, { endDay: "2027-01-05" }, { expiresAt: "soon" }, { expiresAt: now * 2 },
    { metrics: [] }, { metrics: [steps, steps] }, { metrics: [steps, { type: steps.type }] }, { metrics: [{ ...steps, interval: "hour" }] },
    { version: 2, metrics: [{ ...steps, interval: "minute" }] }, { metrics: [{ ...steps, function: "constructor" }] },
    { version: 2, metrics: [{ ...steps, devices: "toString" }] }, { metrics: [{ type: "<b>" }] }, { format: "pdf" },
  ]) assert.equal(state(changes), "broken", JSON.stringify(changes));
});

test("a name cannot reorder the words around it", () => {
  assert.equal(read({ requester: "Sam\u202e\u2066 Lee", title: "x" }).name, "Sam Lee");
});

test("iOS leaves the page behind the QR code to the browser", () => {
  const { components } = JSON.parse(appLinks("ABCDE12345.com.example.app")).applinks.details[0];
  const pages: string[] = components.map((component: Record<string, string>) => component["/"]);
  assert.ok(pages.includes("/request/"));
  assert.ok(!pages.some((page) => page.includes("*") || page.startsWith("/request/scan")));
});
