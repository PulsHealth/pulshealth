// Who may use the business pages: a signed-in account an administrator gave a
// business to. The database works that out from the session itself
// (business.org_for_session). Server-only.

import { notFound, redirect } from "next/navigation";
import { cache } from "react";

import type { Session } from "../accounts/session";
import { query, type QueryFn } from "../db";
import { currentSession } from "../viewer";
import { type Collection, findCollection, hasEnded, isReady, listCollections, type Org, readOrg } from "./collections";
import { businessConfig } from "./config";
import { inOrg } from "./db";

export async function orgForSession(session: Pick<Session, "id" | "demo">): Promise<{ orgId: string; businessOnly: boolean } | null> {
  if (!businessConfig() || session.demo) return null;
  const [row] = await query<{ org_id: string; business_only: boolean }>("SELECT * FROM business.org_for_session($1)", [session.id]);
  return row ? { orgId: row.org_id, businessOnly: row.business_only } : null;
}

export interface Staff {
  session: Session;
  org: Org;
  businessOnly: boolean;
}

/** The signed-in person's business, or null. */
export const currentStaff = cache(async (): Promise<Staff | null> => {
  const session = await currentSession();
  if (!session) return null;
  const found = await orgForSession(session);
  if (!found) return null;
  const org = await inOrg(found.orgId, readOrg);
  return org && { session, org, businessOnly: found.businessOnly };
});

/** For a console page: sends anyone without a business to the public page. */
export async function requireStaff(): Promise<Staff> {
  const staff = await currentStaff();
  if (!staff) redirect("/business");
  if (hasEnded(staff.org)) redirect("/business/settings/plan");
  return staff;
}

/** For settings a business keeps after its plan ended: the plan, and signing in. */
export async function requireSettings(): Promise<Staff & { collections: Collection[] }> {
  const staff = await currentStaff();
  if (!staff) redirect("/business");
  return { ...staff, collections: hasEnded(staff.org) ? [] : await read(staff, listCollections) };
}

/** For a page about one collection: signed agreement first, and only this business's own. */
export async function requireCollectionPage(publicId: string): Promise<Staff & { collection: Collection; collections: Collection[] }> {
  const staff = await requireStaff();
  if (!isReady(staff.org)) redirect("/business/agreement");
  const [collection, collections] = await inOrg(staff.org.id, async (q) => [await findCollection(q, publicId), await listCollections(q)] as const);
  if (!collection) notFound();
  return { ...staff, collection, collections };
}

export const read = <T>(staff: Staff, fn: (q: QueryFn) => Promise<T>): Promise<T> => inOrg(staff.org.id, fn);
