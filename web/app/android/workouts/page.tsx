import { PageHeader } from "@/components/PageHeader";
import { WorkoutList } from "@/components/WorkoutList";
import { getAndroidWorkouts } from "@/lib/queries";
import { reportingTimeZone } from "@/lib/reportingTimeZone";
import { viewerUser } from "@/lib/viewer";

export const dynamic = "force-dynamic";
export const metadata = { title: "Workouts from Android — PulsHealth" };

export default async function AndroidWorkoutsPage() {
  const user = await viewerUser();
  const [timeZone, workouts] = await Promise.all([reportingTimeZone(user), getAndroidWorkouts(user, 120)]);
  return (
    <>
      <PageHeader title="Workouts" subtitle="Your latest 120 workouts from Android. The totals cover this list." />
      <WorkoutList workouts={workouts} timeZone={timeZone} base="/android/workouts" />
    </>
  );
}
