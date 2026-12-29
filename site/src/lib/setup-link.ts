/**
 * Reads the address of `/request/` (below), of `/setup/`, the page a setup link is shared as, and of
 * `/once/`, the page of a one-time link:
 *
 *   https://pulshealth.com/setup/#url=…&token=…&user=…&types=…
 *   https://pulshealth.com/once/#url=…&token=…&user=…&types=…&from=…&to=…
 *
 * and turns it into the `puls://pair?…` or `puls://once?…` link the app opens.
 * The format is `docs/setup-links.md`; the rules are the app's
 * (`PairingPayload`, `OneTimeLink`, `ServerURLValidation`), so a link these
 * pages accept is one the app accepts.
 *
 * Everything after the `#` stays in the browser. It holds the token, so it must
 * never be put in a request, a log or an analytics event.
 */
export type SetupLink =
  /** The page was opened on its own, with no link in it. */
  | { state: "none" }
  /** There is a link, but the app would not take it. */
  | { state: "broken" }
  | {
      state: "ready";
      /** `host[:port][/path]`: who asks. The one fact the reader has to check. */
      server: string;
      /** Plain http://, which is accepted for a host on the local network only. */
      encrypted: boolean;
      /** The link the app opens. */
      appLink: string;
    };

export type LinkKind = "setup" | "once";

/** A request for a file (`docs/requests.md`) names no server and holds no token. */
export type RequestLink = { state: "none" } | { state: "broken" } | { state: "ready"; appLink: string };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
/** The items after the first three, in the order they are written. */
const DATA_ITEMS: Record<LinkKind, readonly string[]> = {
  setup: ["types", "daily", "aggregates", "workouts", "name", "message"],
  once: ["types", "daily", "aggregates", "workouts", "from", "to", "name", "message"],
};
const APP_HOST: Record<LinkKind, string> = { setup: "pair", once: "once" };

export function readSetupLink(hash: string, kind: LinkKind = "setup"): SetupLink {
  const items = hash.replace(/^#/, "");
  if (!items) return { state: "none" };

  // Not URLSearchParams: it reads "+" as a space, and the app does not.
  const values = new Map<string, string>();
  for (const item of items.split("&")) {
    const at = item.indexOf("=");
    if (at < 1) continue;
    try {
      const name = decodeURIComponent(item.slice(0, at)).toLowerCase();
      if (!values.has(name)) values.set(name, decodeURIComponent(item.slice(at + 1)).trim());
    } catch {
      return { state: "broken" };
    }
  }

  const server = readServer(values.get("url") ?? "");
  const token = values.get("token");
  const user = values.get("user") ?? "";
  if (!server || !token || !UUID.test(user)) return { state: "broken" };
  if (kind === "once" && !isWholeOneTimeLink(values)) return { state: "broken" };

  // Built from the values read above, never by passing the text along, so the
  // app is sent to the server this page shows.
  const link = [["url", server.href], ["token", token], ["user", user]];
  for (const name of DATA_ITEMS[kind]) {
    const value = values.get(name);
    if (value) link.push([name, value]);
  }
  return {
    state: "ready",
    server: server.label,
    encrypted: server.encrypted,
    appLink: `puls://${APP_HOST[kind]}?${link.map(([name, value]) => `${name}=${encodeURIComponent(value)}`).join("&")}`,
  };
}

/**
 * `/request/#data=…` → `puls://request?data=…`. The page only passes it on: the
 * app checks what is in it, and shows it before anything is read.
 */
export function readRequestLink(hash: string): RequestLink {
  const items = hash.replace(/^#/, "");
  if (!items) return { state: "none" };
  const data = /^data=([A-Za-z0-9_-]+)$/.exec(items)?.[1];
  const appLink = `puls://request?data=${data}`;
  // The app reads no longer link (`DataRequest.maximumLinkBytes`).
  return data && appLink.length <= 2800 ? { state: "ready", appLink } : { state: "broken" };
}

/** One copy has to say what it is a copy of, and its dates have to be dates. */
function isWholeOneTimeLink(values: Map<string, string>): boolean {
  const names = (item: string) => (values.get(item) ?? "").split(",").some((entry) => entry.trim());
  if (!names("types") && !names("daily") && !names("aggregates")) return false;
  const [from, to] = [values.get("from"), values.get("to")];
  if ((from !== undefined && !isDay(from)) || (to !== undefined && !isDay(to))) return false;
  return !from || !to || from <= to;
}

/** `yyyy-mm-dd`, of a day that exists. */
export function isDay(text: string): boolean {
  if (!/^(19|20)\d{2}-\d{2}-\d{2}$/.test(text)) return false;
  const day = new Date(`${text}T00:00:00Z`);
  return !Number.isNaN(day.getTime()) && day.toISOString().startsWith(text);
}

function readServer(text: string): { href: string; label: string; encrypted: boolean } | undefined {
  let url: URL;
  try {
    url = new URL(text);
  } catch {
    return undefined;
  }
  const encrypted = url.protocol === "https:";
  if (!encrypted && !(url.protocol === "http:" && isLocalNetworkHost(url.hostname))) return undefined;
  if (!url.hostname || url.username || url.password) return undefined;
  const label = url.host + url.pathname.replace(/\/+$/, "");
  return { href: `${url.protocol}//${label}`, label, encrypted };
}

/** The hosts iOS lets the app reach over plain http:// (`ServerURLValidation.isLocalNetworkHost`). */
function isLocalNetworkHost(host: string): boolean {
  const name = host.toLowerCase().replace(/^\[|\]$/g, "").replace(/\.+$/, "");
  if (name === "localhost" || name.endsWith(".localhost") || name.endsWith(".local")) return true;
  if (name.includes(":")) return name === "::1" || /^(fe[89ab]|f[cd])/.test(name);
  return /^(10|127)(\.\d+){3}$|^(192\.168|169\.254)(\.\d+){2}$|^172\.(1[6-9]|2\d|3[01])(\.\d+){2}$/.test(name);
}
