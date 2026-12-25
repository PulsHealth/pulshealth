import { AndroidToday } from "@/components/AndroidToday";
import { viewerUser } from "@/lib/viewer";

// Always render live from the DB — no build-time demo snapshot, no stale cache.
export const dynamic = "force-dynamic";
export const metadata = { title: "Android — PulsHealth" };

export default async function AndroidPage() {
  return <AndroidToday user={await viewerUser()} title="Android" />;
}
