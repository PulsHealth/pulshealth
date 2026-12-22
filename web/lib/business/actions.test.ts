// Every business server action, and every administrator one, refuses a caller
// without the standing for it before the database is reached: nobody signed
// in, someone with no business, and the shared demo. A new action is covered
// the day it is exported.

import { beforeEach, describe, expect, it, vi } from "vitest";

const reached = vi.hoisted(() => vi.fn(async () => { throw new Error("the business database was reached"); }));
const session = vi.hoisted(() => ({ current: null as Record<string, unknown> | null }));
const query = vi.hoisted(() => vi.fn(async () => [] as unknown[]));

vi.mock("@/lib/business/db", () => ({ inOrg: reached, lookup: reached }));
vi.mock("@/lib/db", async (original) => ({ ...(await original<typeof import("@/lib/db")>()), query }));
vi.mock("@/lib/viewer", () => ({ currentSession: async () => session.current }));
vi.mock("@/lib/business/config", async (original) => ({
  ...(await original<typeof import("./config")>()),
  businessConfig: () => ({ secret: "s".repeat(32), databaseUrl: "", base: "https://viewer.example", allowPrivate: false }),
}));
vi.mock("next/cache", () => ({ revalidatePath: vi.fn() }));
vi.mock("next/headers", () => ({ cookies: async () => ({ get: () => undefined }), headers: async () => new Headers({ host: "viewer.example" }) }));

const SOMEONE = { id: Buffer.alloc(32, 7), accountId: "1", userId: "11111111-1111-4111-8111-111111111111", email: "person@example.com", isAdmin: false, selfService: true, demo: false };

describe("business server actions", () => {
  beforeEach(() => vi.clearAllMocks());

  it.each([["nobody", null], ["a person with no business", SOMEONE], ["the demo", { ...SOMEONE, demo: true }]])("refuse %s", async (_, who) => {
    session.current = who;
    const [business, admin] = [await import("@/app/business/actions"), await import("@/app/admin/businesses/actions")];
    const actions = Object.entries({ ...business, ...admin }) as [string, (a: unknown, b: unknown) => Promise<unknown>][];
    expect(actions.length).toBeGreaterThan(20);
    const form = new FormData();
    form.set("id", SOMEONE.userId);
    // Good enough to get past the checks on the form itself.
    for (const [k, v] of [["change", "pause"], ["terms", "yes"], ["no_sale", "yes"], ["data", "yes"], ["privacy", "https://example.com"], ["name", "x"], ["url", "https://example.com"]]) form.set(k, v);
    for (const [name, action] of actions) expect(await action(null, name === "saveCollection" ? {} : form), name).toMatchObject({ ok: false });
    expect(reached).not.toHaveBeenCalled();
  });
});
