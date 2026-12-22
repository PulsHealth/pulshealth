import { redirect } from "next/navigation";

import { isReady, listCollections } from "@/lib/business/collections";
import { read, requireStaff } from "@/lib/business/staff";

// Where signing in leads: the next thing this business has to do.
export const dynamic = "force-dynamic";

export default async function HomePage() {
  const staff = await requireStaff();
  if (!isReady(staff.org)) redirect("/business/agreement");
  const [first] = await read(staff, listCollections);
  redirect(first ? `/business/c/${first.publicId}/people` : "/business/new");
}
