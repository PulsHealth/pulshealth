import { MetricCard } from "@/components/MetricCard";
import { PageHeader } from "@/components/PageHeader";
import { RecentWorkouts } from "@/components/RecentWorkouts";
import { ChevronRight, GroupIcon } from "@/components/Icons";
import { cardType, metricHref, SLEEP, type AndroidMetric } from "@/lib/android";
import { GROUPS, GROUP_LABELS } from "@/lib/catalog";
import { GROUP_COLOR } from "@/lib/colors";
import { getAndroidDays, getAndroidMetrics, getAndroidSleep, getAndroidWorkouts } from "@/lib/queries";
import { reportingTimeZone } from "@/lib/reportingTimeZone";
import { sleepDateKey } from "@/lib/sleep";
import Link from "next/link";

// The first eight of these that have data.
const HIGHLIGHTS = [
  "steps", "active_energy", "distance", SLEEP, "resting_heart_rate", "hrv_rmssd", "weight", "oxygen_saturation",
  "heart_rate", "vo2_max", "floors_climbed", "body_fat", "blood_pressure_systolic", "blood_glucose", "respiratory_rate", "hydration",
];

/** The dashboard of Android's data: the first page for someone who has only that. */
export async function AndroidToday({ user, title }: { user: string; title: string }) {
  const [timeZone, metrics, workouts] = await Promise.all([reportingTimeZone(user), getAndroidMetrics(user), getAndroidWorkouts(user, 3)]);
  const byKey = new Map(metrics.map((m) => [m.key, m]));
  const shown = HIGHLIGHTS.flatMap((key) => byKey.get(key) ?? []).slice(0, 8);
  const cards = await Promise.all(shown.map((m) => card(user, m, timeZone)));
  const groups = GROUPS.map((g) => ({ g, types: metrics.filter((m) => m.group === g).length })).filter(({ types }) => types > 0);

  return (
    <>
      <PageHeader title={title} />
      {cards.length === 0 && workouts.length === 0 && (
        <div className="panel" style={{ padding: 40, textAlign: "center", color: "var(--muted)" }}>No data from Android yet.</div>
      )}
      {cards.length > 0 && (
        <section className="dashboard-highlights" aria-labelledby="highlights-heading">
          <h2 id="highlights-heading" className="eyebrow">Highlights</h2>
          <div className="dashboard-highlight-grid">
            {cards.map((c, i) => (
              <div key={c.key} className="rise" style={{ animationDelay: `${40 + i * 30}ms` }}>
                <MetricCard type={c.type} value={c.value} unit={c.unit} spark={c.spark} t={c.t} href={metricHref(c.key)} />
              </div>
            ))}
          </div>
        </section>
      )}

      <RecentWorkouts workouts={workouts} timeZone={timeZone} base="/android/workouts" />

      {groups.length > 0 && (
        <>
          <h2 className="eyebrow" style={{ margin: "34px 0 14px" }}>Browse</h2>
          <div className="dashboard-browse">
            {groups.map(({ g, types }) => (
              <Link key={g} href={`/android/data#${g}`} className="card" style={{ padding: 18 }}>
                <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between" }}>
                  <span style={{ width: 38, height: 38, borderRadius: 11, display: "grid", placeItems: "center", background: `${GROUP_COLOR[g]}1a`, color: GROUP_COLOR[g] }}>
                    <GroupIcon group={g} size={20} />
                  </span>
                  <ChevronRight size={16} className="muted" />
                </div>
                <div style={{ fontWeight: 550, marginTop: 14 }}>{GROUP_LABELS[g]}</div>
                <div className="mono" style={{ fontSize: 12, color: "var(--faint)", marginTop: 3 }}>{types} {types === 1 ? "type" : "types"}</div>
              </Link>
            ))}
          </div>
        </>
      )}
    </>
  );
}

async function card(user: string, m: AndroidMetric, timeZone: string) {
  const type = cardType(m);
  if (m.key === SLEEP) {
    // Hours asleep per wake-up day.
    const days = new Map<string, number>();
    for (const s of await getAndroidSleep(user, "30D")) days.set(s.date, (days.get(s.date) ?? 0) + s.sources[0].asleep / 60);
    const spark = [...days.values()].slice(-14);
    return { key: m.key, type, unit: "h", spark, value: spark.at(-1) ?? null, t: null };
  }
  const now = new Date();
  const days = await getAndroidDays(user, m, new Date(now.getTime() - 30 * 86_400_000));
  const spark = days.slice(-14).map((d) => d.value);
  if (m.daily !== "sum") return { key: m.key, type, unit: m.unit, spark, value: m.latest, t: m.last };
  const today = days.find((d) => d.date === sleepDateKey(now.getTime(), timeZone));
  return { key: m.key, type, unit: m.unit, spark, value: today?.value ?? null, t: null };
}
