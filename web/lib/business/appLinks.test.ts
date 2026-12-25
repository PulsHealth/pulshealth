import { describe, expect, it } from "vitest";

import { appLinks, ASSET_LINKS_PATH, assetLinks, clientApp, isPublicBusinessPath, memberApp } from "./config";

const accounts = { WEB_ACCOUNTS: "true", WEB_DATABASE_URL: "postgres://x", DATABASE_URL: "postgres://x", WEB_PUBLIC_URL: "https://viewer.example.test" };
const business = { ...accounts, WEB_BUSINESS: "true", WEB_BUSINESS_DATABASE_URL: "postgres://x", WEB_BUSINESS_SECRET: "s".repeat(32) };
const puls = "ABCDE12345.com.example.Puls", share = "ABCDE12345.com.example.Share";
const paths = (env: Record<string, string>) => appLinks(env).map((l) => [l.appIDs[0], ...l.components.map((c) => c["/"])]);

describe("links Android opens in PulsHealth", () => {
  const print = Array.from({ length: 32 }, () => "ab").join(":");
  it("names the app for whole fingerprints only, without the business feature", () => {
    expect(assetLinks({ ...accounts, WEB_ANDROID_CERT_SHA256: `${print}, ${print}` })).toEqual([{
      relation: ["delegate_permission/common.handle_all_urls"],
      target: { namespace: "android_app", package_name: "com.pulshealth.app", sha256_cert_fingerprints: [print.toUpperCase(), print.toUpperCase()] },
    }]);
    for (const env of [accounts, { WEB_ANDROID_CERT_SHA256: print }, { ...accounts, WEB_ANDROID_CERT_SHA256: "ab:cd" }, { ...accounts, WEB_ANDROID_CERT_SHA256: `${print},` }]) expect(assetLinks(env)).toBeNull();
    expect(isPublicBusinessPath(ASSET_LINKS_PATH)).toBe(true);
  });
});

describe("links iOS opens in an app", () => {
  it("needs accounts mode and a whole app ID", () => {
    expect(appLinks({ WEB_APP_ID: puls })).toEqual([]);
    expect(appLinks(accounts)).toEqual([]);
    expect(appLinks({ ...accounts, WEB_APP_ID: "com.example.Puls" })).toEqual([]);
  });
  it("opens requests in PulsHealth without the business feature", () => {
    expect(paths({ ...accounts, WEB_APP_ID: puls })).toEqual([[puls, "/collect/*"]]);
  });
  it("opens invitations in PulsHealth until PulsHealth Share is there, and never in both", () => {
    expect(paths({ ...business, WEB_APP_ID: puls })).toEqual([[puls, "/collect/*", "/join/*"]]);
    const both = { ...business, WEB_APP_ID: puls, WEB_SHARE_APP_ID: share, WEB_SHARE_APP_URL: "https://apps.apple.com/app/id1" };
    expect(paths(both)).toEqual([[puls, "/collect/*"], [share, "/join/*", "/fix/*"]]);
  });
  it("keeps the named invitations and everyone who joined with PulsHealth there after the switch", () => {
    const env = { ...business, WEB_APP_ID: puls, WEB_SHARE_APP_ID: share, WEB_SHARE_APP_URL: "https://apps.apple.com/app/id1", WEB_APP_INVITES: "2FK1-R1FF, " };
    expect(appLinks(env)).toEqual([
      { appIDs: [puls], components: [{ "/": "/collect/*" }, { "/": "/join/2FK1R1FF" }] },
      { appIDs: [share], components: [{ "/": "/join/2FK1R1FF", exclude: true }, { "/": "/join/*" }, { "/": "/fix/*" }] },
    ]);
    expect(clientApp("2FK1R1FF", env).name).toBe("PulsHealth");
    expect(clientApp("5AFA8XXH", env).name).toBe("PulsHealth Share");
    expect(memberApp("2.7", env).name).toBe("PulsHealth");
    expect(memberApp("Share 1.0", env).name).toBe("PulsHealth Share");
    expect(memberApp("Share 1.0", business).name).toBe("PulsHealth Share");
    expect(memberApp(null, business).name).toBe("PulsHealth");
  });
});
