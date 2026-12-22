// The business pages' own Postgres connection, as business_app: a role that
// can reach schema `business` and nothing else, so neither a health reading
// nor an account is readable from here. Server-only.

import { Pool, type PoolClient } from "pg";

import { type QueryFn } from "../db";
import { isUuid } from "../uuid";
import { requireBusiness } from "./config";

const shared = globalThis as typeof globalThis & { __pulsBusinessPool?: Pool };

function pool(): Pool {
  if (!shared.__pulsBusinessPool) {
    shared.__pulsBusinessPool = new Pool({
      connectionString: requireBusiness().databaseUrl,
      max: 8,
      options: "-c jit=off",
      connectionTimeoutMillis: 4000,
      idleTimeoutMillis: 10_000,
      statement_timeout: 20_000,
      query_timeout: 22_000,
    });
    shared.__pulsBusinessPool.on("error", () => {});
  }
  return shared.__pulsBusinessPool;
}

/** One statement with no organization set: only the find_* and due_* functions return anything. */
export const lookup: QueryFn = async <T = Record<string, unknown>>(text: string, params: unknown[] = []) =>
  (await pool().query(text, params)).rows as T[];

/**
 * Runs `fn` in one transaction that sees `orgId`'s rows only: row-level
 * security filters every table on the setting made here, which ends with the
 * transaction. Issue every statement through `q`.
 */
export async function inOrg<T>(orgId: string, fn: (q: QueryFn) => Promise<T>): Promise<T> {
  if (!isUuid(orgId)) throw new Error("inOrg(): the organization id must be a UUID");
  const client: PoolClient = await pool().connect();
  let discard: Error | undefined;
  try {
    await client.query("BEGIN");
    await client.query("SELECT set_config('business.org_id', $1, true)", [orgId]);
    const result = await fn(async <R = Record<string, unknown>>(text: string, params: unknown[] = []) => (await client.query(text, params)).rows as R[]);
    await client.query("COMMIT");
    return result;
  } catch (e) {
    await client.query("ROLLBACK").catch((error: unknown) => {
      discard = error instanceof Error ? error : new Error(String(error));
    });
    throw e;
  } finally {
    client.release(discard);
  }
}
