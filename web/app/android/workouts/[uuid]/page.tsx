import Link from "next/link";
import { notFound } from "next/navigation";
import { ChevronRight } from "@/components/Icons";
import { PageHeader } from "@/components/PageHeader";
import { WorkoutDetailView } from "@/components/WorkoutDetailView";
import { formatActivity } from "@/lib/activity";
import { formatFull, formatTime } from "@/lib/format";
import { getAndroidMetrics, getAndroidWorkout, getProfile } from "@/lib/queries";
import { reportingTimeZone } from "@/lib/reportingTimeZone";
import { viewerUser } from "@/lib/viewer";

export const dynamic = "force-dynamic";

export async function generateMetadata({ params }: { params: Promise<{ uuid: string }> }) {
  const found = await getAndroidWorkout(await viewerUser(), (await params).uuid);
  return { title: `${found ? formatActivity(found.workout.activityType) : "Workout"} — PulsHealth` };
}

export default async function AndroidWorkoutPage({ params }: { params: Promise<{ uuid: string }> }) {
  const { uuid } = await params;
  const user = await viewerUser();
  const [timeZone, found] = await Promise.all([reportingTimeZone(user), getAndroidWorkout(user, uuid)]);
  if (!found) notFound();
  const { workout: w, series, labels } = found;
  // The heart rate zones: a birth date belongs to the person, a resting heart
  // rate to the phone that measured it.
  const [profile, metrics] = await Promise.all([getProfile(user), getAndroidMetrics(user)]);
  const restingHr = metrics.find((m) => m.key === "resting_heart_rate")?.latest ?? null;
  const title = found.title || formatActivity(w.activityType);

  return (
    <>
      <nav style={{ display: "flex", alignItems: "center", gap: 6, fontSize: 13, color: "var(--muted)", marginBottom: 22 }} className="rise">
        <Link href="/android/workouts">Workouts from Android</Link>
        <ChevronRight size={14} />
        <span style={{ color: "var(--fg-soft)" }}>{title}</span>
      </nav>
      <PageHeader
        title={title}
        subtitle={`${found.title ? `${formatActivity(w.activityType)} · ` : ""}${formatFull(w.start, timeZone)} – ${formatTime(w.end, timeZone)}`}
      />
      <WorkoutDetailView w={w} series={series} profile={{ ...profile, restingHr }} labels={labels} />
    </>
  );
}
