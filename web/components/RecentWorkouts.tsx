import Link from "next/link";
import { Distance } from "@/components/Distance";
import { ChevronRight } from "@/components/Icons";
import { MetricValue } from "@/components/MetricValue";
import { formatActivity } from "@/lib/activity";
import { GROUP_COLOR } from "@/lib/colors";
import { formatDuration, formatFull } from "@/lib/format";
import type { Workout } from "@/lib/types";

export function RecentWorkouts({ workouts, timeZone, base }: { workouts: Workout[]; timeZone: string; base: string }) {
  if (!workouts.length) return null;
  return (
    <>
      <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", margin: "34px 0 14px" }}>
        <h2 className="eyebrow" style={{ margin: 0 }}>Recent workouts</h2>
        <Link href={base} style={{ fontSize: 13, color: "var(--muted)", display: "inline-flex", alignItems: "center", gap: 2 }}>
          All workouts <ChevronRight size={14} />
        </Link>
      </div>
      <div className="dashboard-workouts">
        {workouts.map((w) => (
          <Link key={w.uuid} href={`${base}/${encodeURIComponent(w.uuid)}`} className="card" style={{ padding: 18 }}>
            <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
              <span className="dot" style={{ background: GROUP_COLOR.workouts }} />
              <span style={{ fontWeight: 550 }}>{formatActivity(w.activityType)}</span>
            </div>
            <div className="metric-num" style={{ fontSize: 26, fontWeight: 600, marginTop: 12 }}>{formatDuration(w.durationS)}</div>
            <div style={{ display: "flex", gap: 14, marginTop: 10, color: "var(--muted)", fontSize: 12.5 }} className="mono">
              {w.energyKcal != null && <span><MetricValue identifier="" value={w.energyKcal} unit="kcal" compact /></span>}
              {w.distanceM != null && <span><Distance meters={w.distanceM} /></span>}
            </div>
            <div style={{ fontSize: 11, color: "var(--faint)", marginTop: 8 }}>{formatFull(w.start, timeZone)}</div>
          </Link>
        ))}
      </div>
    </>
  );
}
