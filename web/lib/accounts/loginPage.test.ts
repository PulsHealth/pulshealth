// The sign-in page says how to delete an account to someone who came for that:
// app stores link /account#delete-account, and a reviewer opens it signed out.

import { renderToStaticMarkup } from "react-dom/server";
import { afterAll, beforeAll, expect, it, vi } from "vitest";

vi.mock("@/lib/viewer", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/lib/viewer")>()),
  currentSession: async () => null,
}));

const saved = { ...process.env };
beforeAll(() => {
  process.env.WEB_ACCOUNTS = "true";
  process.env.WEB_SIGNUPS = "true";
});
afterAll(() => {
  process.env = saved;
});

async function render(query: Record<string, string>): Promise<string> {
  const { default: LoginPage } = await import("@/app/login/page");
  return renderToStaticMarkup(await LoginPage({ searchParams: Promise.resolve(query) }));
}

it("explains deletion on the way to the account page, and nowhere else", async () => {
  expect(await render({ next: "/account" })).toContain("To delete your PulsHealth account");
  expect(await render({})).not.toContain("To delete");
  expect(await render({ next: "/connect/android" })).not.toContain("To delete");
  delete process.env.WEB_SIGNUPS;
  expect(await render({ next: "/account" })).not.toContain("To delete");
});
