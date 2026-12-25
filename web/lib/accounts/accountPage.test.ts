// The account page (app/account/page.tsx) for the shared demo account,
// rendered to HTML: what it is and the way out, and none of the account's
// own sections — no email, browsers, devices, assistants, password or
// deletion, and none of their lookups.

import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("@/lib/reportingTimeZone", () => ({ reportingTimeZone: async () => "Pacific/Auckland" }));
const viewer = vi.hoisted(() => ({ currentSession: vi.fn() }));
const client = vi.hoisted(() => ({ userAgent: "" }));
vi.mock("next/headers", () => ({ headers: async () => new Headers({ "user-agent": client.userAgent }) }));
const lookups = vi.hoisted(() => ({ listSessions: vi.fn(), myDevices: vi.fn(), listConnectedApps: vi.fn() }));
vi.mock("@/lib/viewer", () => viewer);
const data = vi.hoisted(() => ({ platforms: { android: false, iphone: true } }));
vi.mock("@/lib/queries", () => ({ getPlatforms: async () => data.platforms }));
vi.mock("next/navigation", () => ({
  redirect: (to: string) => {
    throw new Error(`redirect:${to}`);
  },
  notFound: () => {
    throw new Error("notFound");
  },
}));
vi.mock("@/lib/accounts/session", async (importOriginal) => ({
  ...(await importOriginal<typeof import("./session")>()),
  listSessions: lookups.listSessions,
}));
vi.mock("@/lib/accounts/signups", async (importOriginal) => ({ ...(await importOriginal<typeof import("./signups")>()), myDevices: lookups.myDevices }));
vi.mock("@/lib/oauth/store", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../oauth/store")>()),
  listConnectedApps: lookups.listConnectedApps,
}));

const DEMO = {
  id: Buffer.alloc(32, 3),
  accountId: "00000000-0000-4000-8000-000000000001",
  userId: "0d3a0000-0000-4000-8000-0000000000ab",
  email: "demo@demo.invalid",
  isAdmin: false,
  selfService: false,
  demo: true,
  refreshed: false,
};

const saved = { ...process.env };
beforeAll(() => {
  process.env.WEB_ACCOUNTS = "true";
});
afterAll(() => {
  process.env = saved;
});
beforeEach(() => {
  viewer.currentSession.mockReset().mockResolvedValue(DEMO);
  for (const fn of Object.values(lookups)) fn.mockReset();
  delete process.env.WEB_SIGNUPS;
  client.userAgent = "";
  data.platforms = { android: false, iphone: true };
});

async function render(query: Record<string, string> = {}): Promise<string> {
  const { default: AccountPage } = await import("@/app/account/page");
  const element = await AccountPage({ searchParams: Promise.resolve(query) });
  return renderToStaticMarkup(createElement(() => element));
}

describe("the account page for a demo session", () => {
  it("says what the account is and offers a personal sign-in", async () => {
    const html = await render();
    expect(html).toContain("Demo account");
    expect(html).toContain("de-identified sample data");
    expect(html).toContain('href="/login?next=%2Fconnect%2Fiphone"');
    expect(html).toContain('action="/api/auth/logout"');
    for (const absent of ["demo@demo.invalid", "/api/auth/password", "/api/auth/sessions", "/api/auth/devices", "/api/auth/assistants", "/api/auth/delete-account", 'href="/signup"']) {
      expect(html, absent).not.toContain(absent);
    }
    for (const fn of Object.values(lookups)) expect(fn).not.toHaveBeenCalled();
  });

  it("links to sign-up when it is open, and shows why a change was refused", async () => {
    process.env.WEB_SIGNUPS = "true";
    const html = await render({ error: "demo" });
    expect(html).toContain('href="/signup"');
    expect(html).toContain("Not available on the demo account");
  });
});


describe("personal phone pairing", () => {
  it.each([false, true])("offers pairing regardless of signup origin (selfService=%s)", async (selfService) => {
    viewer.currentSession.mockResolvedValue({ ...DEMO, demo: false, selfService, canDelete: selfService });
    lookups.listSessions.mockResolvedValue([]);
    lookups.myDevices.mockResolvedValue([]);
    lookups.listConnectedApps.mockResolvedValue([]);
    const html = await render();
    expect(html).toContain("Connect this iPhone");
    expect(lookups.myDevices).toHaveBeenCalledWith(DEMO.id);
    // Granting pairing must not expose operator-managed account deletion.
    expect(html.includes('action="/api/auth/delete-account"')).toBe(selfService);
  });

  it("opens a focused connection page for an existing personal session without minting on GET", async () => {
    viewer.currentSession.mockResolvedValue({ ...DEMO, demo: false });
    const { default: ConnectPage } = await import("@/app/connect/iphone/page");
    const element = await ConnectPage({ searchParams: Promise.resolve({}) });
    const html = renderToStaticMarkup(createElement(() => element));
    expect(html).toContain('action="/api/auth/connect-iphone"');
    expect(html).toContain("Save &amp; Apply before Health data is uploaded");
    expect(html).toContain('name="next" value="/connect/iphone"');
    for (const fn of Object.values(lookups)) expect(fn).not.toHaveBeenCalled();
  });

  it("takes a demo session to personal sign-in instead of presenting a Connect form", async () => {
    const { default: ConnectPage } = await import("@/app/connect/iphone/page");
    const element = await ConnectPage({ searchParams: Promise.resolve({}) });
    const html = renderToStaticMarkup(createElement(() => element));
    expect(html).toContain('href="/login?next=%2Fconnect%2Fiphone"');
    expect(html).not.toContain('action="/api/auth/connect-iphone"');
  });
});


it("returns directly to the app from the account page on an iPhone, for older app versions", async () => {
  client.userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_5 like Mac OS X) Safari/605.1.15";
  viewer.currentSession.mockResolvedValue({ ...DEMO, demo: false, selfService: false });
  lookups.listSessions.mockResolvedValue([]);
  lookups.myDevices.mockResolvedValue([]);
  lookups.listConnectedApps.mockResolvedValue([]);
  const html = await render();
  expect(html).toContain('action="/api/auth/connect-iphone"');
  expect(html).toContain("return to PulsHealth");
});

describe("an Android phone", () => {
  const ANDROID = "Mozilla/5.0 (Linux; Android 16; SM-S931B) AppleWebKit/537.36 Chrome/143.0 Mobile Safari/537.36";
  const account = async (userAgent: string, platforms: typeof data.platforms) => {
    client.userAgent = userAgent;
    data.platforms = platforms;
    viewer.currentSession.mockResolvedValue({ ...DEMO, demo: false, selfService: true, canDelete: true });
    lookups.listSessions.mockResolvedValue([]);
    lookups.myDevices.mockResolvedValue([]);
    lookups.listConnectedApps.mockResolvedValue([]);
    return render();
  };

  it("connects itself from its own browser and returns to the app", async () => {
    const html = await account(ANDROID, { android: false, iphone: true });
    expect(html).toContain('action="/api/auth/connect-android"');
    expect(html).toContain("Connect this phone");
    expect(html).not.toContain("iPhone");
  });

  it("is named on a computer only for someone who has one", async () => {
    expect(await account("", { android: true, iphone: true })).not.toContain("iPhone");
    const iphoneOnly = await account("", { android: false, iphone: true });
    expect(iphoneOnly).toContain("Your iPhones");
    expect(iphoneOnly).not.toContain("Android");
  });

  it("has a page of its own to connect from the app", async () => {
    viewer.currentSession.mockResolvedValue({ ...DEMO, demo: false });
    const { default: ConnectPage } = await import("@/app/connect/android/page");
    const element = await ConnectPage({ searchParams: Promise.resolve({}) });
    const html = renderToStaticMarkup(createElement(() => element));
    expect(html).toContain('action="/api/auth/connect-android"');
    expect(html).toContain('name="next" value="/connect/android"');
    expect(html).not.toContain("iPhone");
  });
});
