import Link from "next/link";
import { notFound } from "next/navigation";
import { ChevronRight } from "@/components/Icons";
import { MetricValue } from "@/components/MetricValue";
import { PageHeader } from "@/components/PageHeader";
import { RangeSelector } from "@/components/RangeSelector";
import { SleepChart } from "@/components/SleepChart";
import { Stat } from "@/components/Stat";
import { TrendChart } from "@/components/TrendChart";
import { metricName, SLEEP, stateLabel, unitIdentifier, type AndroidMetric } from "@/lib/android";
import { GROUP_LABELS } from "@/lib/catalog";
import { GROUP_COLOR } from "@/lib/colors";
import { formatDay, formatFull, relativeTime } from "@/lib/format";
import { parseRange, RANGES, resolvePresetWindow } from "@/lib/metrics";
import { getAndroidDays, getAndroidMetrics, getAndroidSeries, getAndroidSleep } from "@/lib/queries";
import { reportingTimeZone } from "@/lib/reportingTimeZone";
import type { RangeKey, Series } from "@/lib/types";
import { viewerUser } from "@/lib/viewer";

export const dynamic = "force-dynamic";

type Props = { params: Promise<{ key: string }>; searchParams: Promise<{ range?: string }> };

const find = async (key: string) => (await getAndroidMetrics(await viewerUser())).find((m) => m.key === key);

export async function generateMetadata({ params }: Props) {
  const m = await find((await params).key);
  return { title: m ? `${metricName(m)} — PulsHealth` : "PulsHealth" };
}

export default async function AndroidMetricPage({ params, searchParams }: Props) {
  const m = await find((await params).key);
  if (!m) notFound();
  const range = parseRange((await searchParams).range);
  const user = await viewerUser();
  const timeZone = await reportingTimeZone(user);
  return (
    <>
      <nav style={{ display: "flex", alignItems: "center", gap: 6, fontSize: 13, color: "var(--muted)", marginBottom: 22 }} className="rise">
        <Link href={`/android/data#${m.group}`}>{GROUP_LABELS[m.group]} from Android</Link>
        <ChevronRight size={14} />
        <span style={{ color: "var(--fg-soft)" }}>{metricName(m)}</span>
      </nav>
      <PageHeader title={metricName(m)} subtitle={m.key === SLEEP ? "Sleep stages and timing" : undefined} right={<RangeSelector value={range} />} />
      {m.key === SLEEP ? <Sleep user={user} range={range} timeZone={timeZone} /> : <Metric user={user} m={m} range={range} timeZone={timeZone} />}
    </>
  );
}

async function Sleep({ user, range, timeZone }: { user: string; range: RangeKey; timeZone: string }) {
  const through = new Date().getTime();
  return <SleepChart key={range} sessions={await getAndroidSleep(user, range, through)} timeZone={timeZone} through={through} range={range} platform="android" />;
}

async function Metric({ user, m, range, timeZone }: { user: string; m: AndroidMetric; range: RangeKey; timeZone: string }) {
  // A state has no scale to draw, so its days are listed instead.
  const series = m.states != null && m.daily !== "duration" ? null : await getAndroidSeries(user, m, range);
  return (
    <>
      <section className="panel rise" style={{ padding: "26px 28px", marginBottom: 18, animationDelay: "40ms" }}>
        <div style={{ display: "flex", alignItems: "baseline", gap: 14, flexWrap: "wrap" }}>
          <Headline user={user} m={m} asList={!series} />
          <div style={{ marginLeft: "auto", textAlign: "right", color: "var(--muted)", fontSize: 13 }}>
            <div>Last reading {relativeTime(m.last)}</div>
            <div className="mono" style={{ fontSize: 12, color: "var(--faint)", marginTop: 2 }}>{formatFull(m.last, timeZone)}</div>
          </div>
        </div>
        {series && <div style={{ marginTop: 22 }}><TrendChart key={range} series={series} color={GROUP_COLOR[m.group]} name={metricName(m)} /></div>}
      </section>
      {series ? <RangeStats series={series} range={range} /> : <Days user={user} m={m} range={range} />}
    </>
  );
}

async function Headline({ user, m, asList }: { user: string; m: AndroidMetric; asList: boolean }) {
  const adds = m.daily === "sum" || m.daily === "duration";
  const value = adds ? (await getAndroidDays(user, m, new Date())).at(-1)?.value ?? null : m.latest;
  return (
    <div>
      <div className="eyebrow" style={{ marginBottom: 8 }}>{adds ? "Today" : "Latest"}</div>
      <div className="metric-num" style={{ fontSize: "clamp(40px, 8vw, 64px)", fontWeight: 600 }}>
        {asList ? stateLabel(m, m.latest)
          : <MetricValue identifier={unitIdentifier(m.key)} value={value} unit={m.daily === "duration" ? "min" : m.unit} unitStyle={{ fontSize: 20, color: "var(--muted)", fontWeight: 400, marginLeft: 8 }} />}
      </div>
    </div>
  );
}

function RangeStats({ series: { points, unit, identifier, agg }, range }: { series: Series; range: RangeKey }) {
  const total = points.reduce((sum, p) => sum + p.value, 0);
  const stat = (label: string, value: number, compact = false) =>
    <Stat label={label} value={<MetricValue identifier={identifier} value={points.length ? value : null} unit={unit} compact={compact} />} />;
  return (
    <div className="rise" style={{ display: "grid", gridTemplateColumns: "repeat(auto-fit, minmax(150px, 1fr))", gap: 12, animationDelay: "80ms" }}>
      {stat(`Average · ${RANGES[range].label}`, total / points.length)}
      {stat("Minimum", Math.min(...points.map((p) => p.min ?? p.value)))}
      {stat("Maximum", Math.max(...points.map((p) => p.max ?? p.value)))}
      {agg === "sum" && stat(`Total · ${RANGES[range].label}`, total, true)}
    </div>
  );
}

async function Days({ user, m, range }: { user: string; m: AndroidMetric; range: RangeKey }) {
  const from = resolvePresetWindow(range, new Date(), m.first)!.start;
  const days = (await getAndroidDays(user, m, from)).reverse();
  if (!days.length) return <div className="panel" style={{ padding: 40, textAlign: "center", color: "var(--muted)" }}>Nothing recorded in this range.</div>;
  return (
    <div className="panel rise" style={{ overflow: "hidden" }}>
      {days.map((d, i) => (
        <div key={d.date} style={{ display: "flex", justifyContent: "space-between", padding: "13px 18px", borderTop: i === 0 ? "none" : "1px solid var(--border)", fontSize: 14 }}>
          <span style={{ color: "var(--fg-soft)" }}>{formatDay(Date.parse(d.date), "UTC")}</span>
          <span style={{ color: "var(--muted)" }}>{m.daily === "none" ? `${d.value} recorded` : stateLabel(m, d.value)}</span>
        </div>
      ))}
    </div>
  );
}
