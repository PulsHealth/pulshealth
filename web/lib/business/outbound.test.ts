import { describe, expect, it } from "vitest";

import { InvalidInput } from "./definition";
import { isPublicAddress, parseServerUrl, send } from "./outbound";

describe("addresses a business may have this server call", () => {
  it.each(["8.8.8.8", "2606:4700::1111"])("allows %s", (a) => expect(isPublicAddress(a)).toBe(true));
  it.each(["127.0.0.1", "10.1.2.3", "172.20.0.1", "192.168.1.1", "169.254.169.254", "100.64.0.1", "0.0.0.0", "224.0.0.1", "255.255.255.255", "::1", "::ffff:127.0.0.1", "fe80::1", "fd00::1", "64:ff9b::7f00:1", "2002:7f00:1::", "nonsense"])(
    "refuses %s", (a) => expect(isPublicAddress(a)).toBe(false));

  it("tidies a good address", () => expect(parseServerUrl(" https://sync.example.com/puls/ ", false)).toBe("https://sync.example.com/puls"));
  it.each(["http://sync.example.com", "https://localhost", "https://db", "https://10.0.0.1", "https://[::1]", "https://nas.local", "https://a:b@example.com", "ftp://example.com", "sync.example.com"])(
    "refuses %s", (u) => expect(() => parseServerUrl(u, false)).toThrow(InvalidInput));

  // The name is resolved here and checked again, whatever it looked like.
  it("does not connect to a name that resolves to this machine", async () => {
    await expect(send("https://localhost/", { method: "GET", headers: {}, allowPrivate: false })).rejects.toThrow();
  });
});
