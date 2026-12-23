// The free setup link (docs/setup-links.md): no account and no server of ours
// involved. Everything after the # stays in the browser that opens it.

import { isUuid } from "../uuid";
import { type Definition, typesOf } from "./definition";

export type SetupLink = { ok: true; url: string } | { ok: false; missing: string };

export function setupLink({ url, token, user, asked }: { url: string; token: string; user: string; asked: Pick<Definition, "types" | "daily" | "aggregates" | "workouts" | "routes"> }): SetupLink {
  const missing = (text: string): SetupLink => ({ ok: false, missing: text });
  if (typesOf(asked).length === 0) return missing("Choose at least one data type.");
  let server: URL;
  try {
    server = new URL(url.trim());
  } catch {
    return missing("Enter your server’s address, starting with https://.");
  }
  if (server.protocol !== "https:" || server.username || server.search || server.hash) return missing("Enter your server’s address, starting with https://.");
  if (!token.trim() || /\s/.test(token.trim())) return missing("Enter the token your server expects from this person.");
  if (!isUuid(user.trim())) return missing("Enter their id, or make a new one.");
  const workouts = [...asked.workouts, ...(asked.routes === "off" ? [] : ["routes"])];
  const parts: [string, string][] = [
    ["url", server.href.replace(/\/+$/, "")],
    ["token", token.trim()],
    ["user", user.trim().toLowerCase()],
    ["types", asked.types.join(",")],
    ["daily", asked.daily.join(",")],
    ["aggregates", (asked.aggregates ?? []).join(",")],
    ["workouts", workouts.join(",")],
  ];
  return { ok: true, url: `https://pulshealth.com/setup/#${parts.filter(([, v]) => v).map(([k, v]) => `${k}=${encodeURIComponent(v)}`).join("&")}` };
}
