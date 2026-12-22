/**
 * Reads the address of `/setup/`, the page a setup link is shared as:
 *
 *   https://pulshealth.com/setup/#url=…&token=…&user=…&types=…
 *
 * and turns it into the `puls://pair?…` link the app opens. The format is
 * `docs/setup-links.md`; the rules are the app's (`PairingPayload`,
 * `ServerURLValidation`), so a link this page accepts is one the app accepts.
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

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
/** The optional items that name the data to send, in the order they are written. */
const DATA_ITEMS = ["types", "daily", "workouts"] as const;

export function readSetupLink(hash: string): SetupLink {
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

  // Built from the values read above, never by passing the text along, so the
  // app is sent to the server this page shows.
  const link = [["url", server.href], ["token", token], ["user", user]];
  for (const name of DATA_ITEMS) {
    const value = values.get(name);
    if (value) link.push([name, value]);
  }
  return {
    state: "ready",
    server: server.label,
    encrypted: server.encrypted,
    appLink: `puls://pair?${link.map(([name, value]) => `${name}=${encodeURIComponent(value)}`).join("&")}`,
  };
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
