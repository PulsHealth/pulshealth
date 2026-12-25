import Link from "next/link";
import { ChevronRight, GroupIcon } from "@/components/Icons";
import { MetricUnit, MetricValue } from "@/components/MetricValue";
import { PageHeader } from "@/components/PageHeader";
import { metricHref, metricName, SLEEP, stateLabel, unitIdentifier } from "@/lib/android";
import { GROUPS, GROUP_LABELS } from "@/lib/catalog";
import { GROUP_COLOR } from "@/lib/colors";
import { formatFull, relativeTime } from "@/lib/format";
import { getAndroidMetrics } from "@/lib/queries";
import { reportingTimeZone } from "@/lib/reportingTimeZone";
import { viewerUser } from "@/lib/viewer";

export const dynamic = "force-dynamic";
export const metadata = { title: "All Data from Android — PulsHealth" };

export default async function AndroidDataPage() {
  const user = await viewerUser();
  const [timeZone, metrics] = await Promise.all([reportingTimeZone(user), getAndroidMetrics(user)]);
  return (
    <>
      <PageHeader title="All Data" subtitle="Everything your Android phone has sent." />
      {metrics.length === 0 && <div className="panel" style={{ padding: 40, textAlign: "center", color: "var(--muted)" }}>No data from Android yet.</div>}
      <div style={{ display: "flex", flexDirection: "column", gap: 30 }}>
        {GROUPS.map((g) => {
          const rows = metrics.filter((m) => m.group === g);
          if (!rows.length) return null;
          const color = GROUP_COLOR[g];
          return (
            <section key={g} id={g} className="rise" style={{ scrollMarginTop: 90 }}>
              <div style={{ display: "flex", alignItems: "center", gap: 10, marginBottom: 12 }}>
                <span style={{ width: 26, height: 26, borderRadius: 8, display: "grid", placeItems: "center", background: `${color}1a`, color }}>
                  <GroupIcon group={g} size={15} />
                </span>
                <h2 style={{ margin: 0, fontSize: 16, fontWeight: 600, letterSpacing: "-0.01em" }}>{GROUP_LABELS[g]}</h2>
                <span className="mono" style={{ fontSize: 12, color: "var(--faint)" }}>{rows.length}</span>
              </div>
              <div className="panel" style={{ overflow: "hidden" }}>
                {rows.map((m, i) => (
                  <Link key={m.key} href={metricHref(m.key)} className="data-row data-list-row" style={{ borderTop: i === 0 ? "none" : "1px solid var(--border)", transition: "background 0.15s ease" }}>
                    <span className="dot" style={{ background: color }} />
                    <div className="data-row-name">
                      {metricName(m)}
                      {m.unit && <span className="mono" style={{ color: "var(--faint)", fontSize: 11, marginLeft: 8 }}><MetricUnit identifier={unitIdentifier(m.key)} unit={m.unit} /></span>}
                    </div>
                    <div className="data-row-meta">
                      <div className="mono tabular data-row-count">
                        {/* One reading of a sum is a few minutes of walking, not a day. */}
                        {m.key === SLEEP || m.daily === "sum" ? "" : m.states ? stateLabel(m, m.latest) : <MetricValue identifier={unitIdentifier(m.key)} value={m.latest} unit={m.unit} bare />}
                      </div>
                      <div className="mono data-row-time" title={formatFull(m.last, timeZone)}>{relativeTime(m.last)}</div>
                    </div>
                    <ChevronRight size={15} style={{ color: "var(--faint)" }} />
                  </Link>
                ))}
              </div>
            </section>
          );
        })}
      </div>
    </>
  );
}
