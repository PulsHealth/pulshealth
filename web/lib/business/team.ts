// The accounts that manage a business. Each step runs in the database's own
// function, which works out the business from the session and lets only its
// owner change who is on it (038_business_team.sql). Server-only.

import { newToken, tokenHash } from "../accounts/session";
import { query } from "../db";
import { InvalidInput } from "./definition";

export const TEAMMATE_INVITE_DAYS = 7;

export interface Teammate {
  userId: string;
  email: string;
  owner: boolean;
  you: boolean;
  /** Chose a password. */
  joined: boolean;
  lastSeenAt: number | null;
}
export async function listTeam(session: Buffer): Promise<Teammate[]> {
  const rows = await query<{ user_id: string; email: string; owner: boolean; you: boolean; joined: boolean; last_seen_at: Date | null }>("SELECT * FROM business.team($1)", [session]);
  return rows.map((r) => ({ userId: r.user_id, email: r.email, owner: r.owner, you: r.you, joined: r.joined, lastSeenAt: r.last_seen_at?.getTime() ?? null }));
}

function explain(e: unknown): never {
  const code = (e as { code?: string }).code;
  if (code === "42501") throw new InvalidInput("Only the owner can change the team.");
  // Not why: whether an address has an account here is its holder's business.
  if (code === "23505") throw new InvalidInput("That address cannot be added. Use another one, or contact us.");
  if (code === "54000") throw new InvalidInput("You can have up to 20 people on your team.");
  if (code === "P0002") throw new InvalidInput("They are no longer on your team.");
  throw e;
}

/** Adds a teammate, or renews the link of one who has not used it; the token is for the owner to send. */
export async function inviteTeammate(session: Buffer, email: string): Promise<string> {
  const token = newToken();
  await query("SELECT business.invite_teammate($1, $2, $3, $4)", [session, email, tokenHash(token), TEAMMATE_INVITE_DAYS]).catch(explain);
  return token;
}
export async function removeTeammate(session: Buffer, userId: string): Promise<void> {
  await query("SELECT business.remove_teammate($1, $2::uuid)", [session, userId]).catch(explain);
}
