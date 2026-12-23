// Codes, tokens and keys. All but the API key are derived from
// WEB_BUSINESS_SECRET and a row's id, so the database holds only hashes and a
// copy of it opens nothing. Server-only.

import { createHash, createHmac, randomBytes } from "node:crypto";

// No I, L, O or U: read aloud or typed from a poster, none is mistaken.
const ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

export const sha256 = (value: string): Buffer => createHash("sha256").update(value, "utf8").digest();

function derive(secret: string, purpose: string, id: string): Buffer {
  return createHmac("sha256", secret).update(`puls-business:1:${purpose}:${id}`, "utf8").digest();
}

function code(bytes: Buffer, length: number): string {
  // 256 is a multiple of 32, so every character is equally likely.
  return Array.from({ length }, (_, i) => ALPHABET[bytes[i] & 31]).join("");
}

export const newPublicId = (prefix: "col" | "mem"): string => `${prefix}_${code(randomBytes(12), 12)}`;

/** A code as someone may type it, in the form it was made: upper case, no dashes, O as 0, I and L as 1. */
export function normalizeCode(input: string): string {
  return input.toUpperCase().replace(/[^0-9A-Z]/g, "").replace(/O/g, "0").replace(/[IL]/g, "1");
}

/** `long`: a personal link from before their codes could be typed (043_business_inbox.sql). */
export type CodeKind = "group" | "personal" | "long";
const CODE_LENGTH: Record<CodeKind, number> = { group: 8, personal: 12, long: 24 };
/** All are typed as well as tapped, and guessing is throttled (http.ts). */
export function inviteCode(secret: string, inviteId: string, kind: CodeKind): string {
  return code(derive(secret, "invite", inviteId), CODE_LENGTH[kind]);
}
export const fixCode = (secret: string, memberId: string): string => code(derive(secret, "fix", memberId), 16);

/** Groups of four, for a code people see: 7KQ2-M4XY. */
export const displayCode = (value: string): string => value.replace(/(.{4})(?=.)/g, "$1-");

/** What a phone sends as its bearer token here: one per person and phone. */
export const memberToken = (secret: string, memberId: string, installId: string): string =>
  `pmt_${derive(secret, "member", `${memberId}:${installId.toLowerCase()}`).toString("base64url")}`;

/** The key a business puts on its own server, once, to recognise everyone who joins. */
export const collectionKey = (secret: string, collectionId: string, version: number): string =>
  `pck_${derive(secret, "collection", `${collectionId}:${version}`).toString("base64url")}`;

/**
 * The bearer token one person's phone sends to the business's server, beside
 * their X-User-ID. The server computes the same thing from its collection key
 * (server/ingest/collection_keys.go), so it needs no list of people.
 */
export const personToken = (key: string, personId: string): string =>
  `pcm_${createHmac("sha256", key).update(personId.toLowerCase(), "utf8").digest("base64url")}`;

export const webhookSecret = (secret: string, webhookId: string): string =>
  `whsec_${derive(secret, "webhook", webhookId).toString("base64url")}`;

/** `t=<ms>,v1=<hex>`: HMAC-SHA256 of "<ms>.<body>" with the webhook's secret. */
export function signWebhook(secret: string, body: string, now: number): string {
  return `t=${now},v1=${createHmac("sha256", secret).update(`${now}.${body}`, "utf8").digest("hex")}`;
}

export const newApiKey = (): string => `puls_live_${randomBytes(32).toString("base64url")}`;
