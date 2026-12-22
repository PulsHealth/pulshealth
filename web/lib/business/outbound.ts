// Requests this server makes to an address a business typed: its webhook, and
// the connection test. Only https to a public address, resolved once and then
// connected to at exactly that address (so a name cannot answer differently
// the second time), no redirects, a short timeout and little of the answer
// read. Server-only.

import { lookup as dnsLookup } from "node:dns/promises";
import http from "node:http";
import https from "node:https";
import { BlockList, isIP } from "node:net";

import { InvalidInput } from "./definition";

const blocked = new BlockList();
for (const [net, prefix] of [
  ["0.0.0.0", 8], ["10.0.0.0", 8], ["100.64.0.0", 10], ["127.0.0.0", 8], ["169.254.0.0", 16], ["172.16.0.0", 12],
  ["192.0.0.0", 24], ["192.0.2.0", 24], ["192.88.99.0", 24], ["192.168.0.0", 16], ["198.18.0.0", 15],
  ["198.51.100.0", 24], ["203.0.113.0", 24], ["224.0.0.0", 3],
] as const) blocked.addSubnet(net, prefix, "ipv4");
// Only global unicast (2000::/3) is reachable; of that, the ranges that wrap
// or tunnel an IPv4 address, and documentation, are not.
for (const [net, prefix] of [["2001::", 23], ["2001:db8::", 32], ["2002::", 16], ["3fff::", 20]] as const) blocked.addSubnet(net, prefix, "ipv6");
const globalUnicast = new BlockList();
globalUnicast.addSubnet("2000::", 3, "ipv6");

export function isPublicAddress(address: string): boolean {
  const family = isIP(address);
  if (family === 4) return !blocked.check(address, "ipv4");
  return family === 6 && globalUnicast.check(address, "ipv6") && !blocked.check(address, "ipv6");
}

/** An address a business may name, without a trailing slash; throws InvalidInput with a sentence to show. */
export function parseServerUrl(value: string, allowPrivate: boolean): string {
  let url: URL;
  try {
    url = new URL(value.trim());
  } catch {
    throw new InvalidInput("Enter a full address, such as https://sync.example.com.");
  }
  if (url.protocol !== "https:" && !(allowPrivate && url.protocol === "http:")) throw new InvalidInput("The address must start with https://.");
  if (url.username || url.password || url.hash) throw new InvalidInput("Leave out any user name, password or # part.");
  const host = url.hostname.replace(/^\[|\]$/g, "");
  if (!allowPrivate && ((isIP(host) && !isPublicAddress(host)) || (!isIP(host) && !host.includes(".")) || /\.(local|localhost|internal|lan|home\.arpa)$/.test(host))) {
    throw new InvalidInput("That address is not reachable from the internet.");
  }
  if (url.href.length > 500) throw new InvalidInput("That address is too long.");
  return `${url.origin}${url.pathname}${url.search}`.replace(/\/+$/, "");
}

export interface Outcome {
  status: number;
  body: string;
}

export async function send(
  target: string,
  options: { method: "GET" | "POST"; headers: Record<string, string>; body?: string; allowPrivate: boolean; timeoutMs?: number },
): Promise<Outcome> {
  const url = new URL(parseServerUrl(target, options.allowPrivate));
  const host = url.hostname.replace(/^\[|\]$/g, "");
  const timeoutMs = options.timeoutMs ?? 10_000;
  const addresses = isIP(host) ? [{ address: host, family: isIP(host) }] : await dnsLookup(host, { all: true });
  const usable = options.allowPrivate ? addresses : addresses.filter((a) => isPublicAddress(a.address));
  if (usable.length === 0 || usable.length < addresses.length) throw new InvalidInput("That address is not reachable from the internet.");
  const pinned = usable[0];

  return new Promise((resolve, reject) => {
    const request = (url.protocol === "https:" ? https : http).request(
      url,
      {
        method: options.method,
        headers: { "User-Agent": "PulsHealth", ...options.headers, ...(options.body ? { "Content-Length": String(Buffer.byteLength(options.body)) } : {}) },
        // Node may ask for every address or for one, by its `all` option.
        lookup: (_name, opts, done) => {
          if (typeof opts === "object" && opts.all) (done as unknown as (e: null, a: typeof usable) => void)(null, [pinned]);
          else done(null, pinned.address, pinned.family);
        },
        agent: false,
      },
      (response) => {
        let body = "";
        response.setEncoding("utf8");
        response.on("data", (chunk: string) => {
          body += chunk;
          if (body.length > 4096) response.destroy();
        });
        response.on("close", () => {
          clearTimeout(timer);
          resolve({ status: response.statusCode ?? 0, body: body.slice(0, 4096) });
        });
        response.on("error", () => {});
      },
    );
    // For the whole exchange: a socket timeout alone would let a slow drip hold it open.
    const timer = setTimeout(() => request.destroy(new Error("timed out")), timeoutMs);
    request.on("error", (error) => {
      clearTimeout(timer);
      reject(error);
    });
    request.end(options.body);
  });
}

/** Why a request failed, in words a business can act on. */
export function failureReason(e: unknown): string {
  if (e instanceof InvalidInput) return e.message;
  const code = (e as { code?: string }).code ?? "";
  if (code === "ENOTFOUND" || code === "EAI_AGAIN") return "That name does not exist";
  if (code === "ECONNREFUSED") return "Nothing is listening there";
  if (/CERT|TLS|SSL|ALTNAME|SELF_SIGNED/.test(code)) return "Its security certificate is not valid";
  return e instanceof Error && e.message === "timed out" ? "No answer" : "Could not connect";
}
