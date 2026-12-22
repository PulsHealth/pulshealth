import test from "node:test";
import assert from "node:assert/strict";
import { readSetupLink } from "../src/lib/setup-link";
import { isUnmeasuredPage, sanitizeSitePayload } from "../src/lib/site-analytics";

const user = "5ea4d000-0000-4000-8000-000000000001";
const link = (server: string, rest = "") => `#url=${encodeURIComponent(server)}&token=t&user=${user}${rest}`;

test("a setup link becomes the pairing link the app opens", () => {
  const data = "&types=HKWorkoutTypeIdentifier,HKQuantityTypeIdentifierBodyMass&daily=HKQuantityTypeIdentifierStepCount&workouts=enhanced,routes";
  assert.deepEqual(readSetupLink(link("https://sync.example.test:8443/ingest/", data)), {
    state: "ready",
    server: "sync.example.test:8443/ingest",
    encrypted: true,
    appLink: `puls://pair?url=https%3A%2F%2Fsync.example.test%3A8443%2Fingest&token=t&user=${user}`
      + "&types=HKWorkoutTypeIdentifier%2CHKQuantityTypeIdentifierBodyMass&daily=HKQuantityTypeIdentifierStepCount&workouts=enhanced%2Croutes",
  });
});

test("tokens survive unchanged, plus signs and all", () => {
  for (const [written, token] of [["a+b", "a+b"], ["a%2Bb%2F%3D%3D", "a+b/=="], ["a%20b", "a b"]]) {
    const read = readSetupLink(`#url=https%3A%2F%2Fsync.example.test&token=${written}&user=${user}`);
    assert.equal(read.state, "ready");
    if (read.state === "ready") assert.equal(new URLSearchParams(read.appLink.split("?")[1]).get("token"), token);
  }
});

test("only known values reach the app, and the first of each counts", () => {
  const read = readSetupLink(link("https://sync.example.test", "&url=https%3A%2F%2Fother.example.test&name=Trusted%20Clinic"));
  assert.ok(read.state === "ready");
  assert.equal(read.server, "sync.example.test");
  assert.ok(!read.appLink.includes("other") && !read.appLink.includes("Trusted"));
});

test("the server shown is the server the app is sent to", () => {
  // Browsers and iOS disagree about a backslash, so the normalized address is passed on.
  const read = readSetupLink(link("https://sync.example.test\\@evil.example.test"));
  assert.ok(read.state === "ready");
  assert.equal(read.server, "sync.example.test/@evil.example.test");
  assert.ok(read.appLink.startsWith("puls://pair?url=https%3A%2F%2Fsync.example.test%2F%40evil.example.test&"));
});

test("an address the app would refuse is not offered", () => {
  assert.deepEqual(readSetupLink(""), { state: "none" });
  assert.deepEqual(readSetupLink("#"), { state: "none" });
  for (const hash of [
    "#main", "#url=https%3A%2F%2Fsync.example.test&token=t", `#token=t&user=${user}`,
    `#url=https%3A%2F%2Fsync.example.test&token=&user=${user}`,
    "#url=https%3A%2F%2Fsync.example.test&token=t&user=c-1042", `#url=%E0%A4%A&token=t&user=${user}`,
    link("http://sync.example.test"), link("https://user:pass@sync.example.test"), link("javascript:alert(1)"),
    link("sync.example.test"), link("http://172.32.0.1"), link("http://10.example.test"),
  ]) assert.deepEqual(readSetupLink(hash), { state: "broken" }, hash);
});

test("plain http is accepted on the local network, and said so", () => {
  for (const host of ["192.168.1.20:8080", "10.0.0.2", "172.16.0.1", "puls.local", "localhost:8080", "[fe80::1]"]) {
    const read = readSetupLink(link(`http://${host}`));
    assert.ok(read.state === "ready", host);
    assert.equal(read.encrypted, false);
  }
});

test("the page that holds a token is never measured", () => {
  assert.ok(isUnmeasuredPage("/setup") && isUnmeasuredPage("/setup/"));
  assert.ok(!isUnmeasuredPage("/docs/setup/") && !isUnmeasuredPage("/"));
  assert.equal(sanitizeSitePayload("event", { name: "app_store_click" }, "/setup/"), false);
});
