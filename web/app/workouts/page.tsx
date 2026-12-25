import { reportingTimeZone } from "@/lib/reportingTimeZone";
import { PageHeader } from "@/components/PageHeader";
import { WorkoutList } from "@/components/WorkoutList";
import { getWorkouts } from "@/lib/queries";
import { viewerUser } from "@/lib/viewer";

// Always render live from the DB — no build-time demo snapshot, no stale cache.
export const dynamic = "force-dynamic";
export const metadata = { title: "Workouts — PulsHealth" };

export default async function WorkoutsPage() {
  const user = await viewerUser();
  const timeZone = await reportingTimeZone(user);
  const workouts = await getWorkouts(user, 120);

  return (
    <>
      <PageHeader
        title="Workouts"
        subtitle="Your latest 120 workouts. The totals cover this list."
      />

      <WorkoutList workouts={workouts} timeZone={timeZone} base="/workouts" />
    </>
  );
}
