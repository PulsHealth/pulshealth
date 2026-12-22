import { utcDay } from "@/lib/business/members";
import { needsHelp, STATUS_LABELS, type Status } from "@/lib/business/status";

export function StatusMark({ status }: { status: Status }) {
  return <span className={`biz-status ${needsHelp(status) ? "help" : status === "active" || status === "done" ? "good" : ""}`}><i aria-hidden="true" />{STATUS_LABELS[status]}</span>;
}

export function Stat({ label, value, note }: { label: string; value: React.ReactNode; note?: React.ReactNode }) {
  return (
    <div className="biz-panel biz-stat">
      <div>{label}</div>
      <strong>{value}</strong>
      {note && <span>{note}</span>}
    </div>
  );
}

export function Avatar({ label }: { label: string }) {
  return <div className="biz-avatar" aria-hidden="true">{label.split(/\s+/).slice(0, 2).map((w) => w[0]).join("").toUpperCase()}</div>;
}

export function size(bytes: number): string {
  if (bytes < 1000) return `${bytes} B`;
  if (bytes < 1e6) return `${(bytes / 1000).toFixed(0)} KB`;
  return bytes < 1e9 ? `${(bytes / 1e6).toFixed(1)} MB` : `${(bytes / 1e9).toFixed(1)} GB`;
}

export function Spark({ values, label }: { values: number[]; label: string }) {
  const max = Math.max(...values, 1);
  return (
    <div className="biz-spark" role="img" aria-label={label}>
      {values.map((v, i) => <i key={i} className={v > 0 ? "" : "none"} style={{ height: v > 0 ? `${Math.max(12, (v / max) * 100)}%` : 2 }} />)}
    </div>
  );
}

const dayLabel = (day: string) => new Date(`${day}T00:00:00Z`).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });

const isToday = (day: string) => day === utcDay(Date.now());

/** Bars for each point, with a quiet scale; every bar names its day and value on hover. */
export function BarChart({ points, format, label }: { points: { day: string; value: number }[]; format: (v: number) => string; label: string }) {
  const width = 440;
  const height = 158;
  const left = 52;
  // A round top, so the gridlines carry round numbers.
  const peak = Math.max(...points.map((p) => p.value), 1);
  const step = 10 ** Math.floor(Math.log10(peak));
  const top = Math.max(2, [1, 2, 4, 5, 10].map((m) => m * step).find((m) => m >= peak) ?? 10 * step);
  const band = (width - left) / points.length;
  const y = (v: number) => 8 + height - (v / top) * height;
  const marks = [0, Math.floor(points.length / 2), points.length - 1];
  return (
    <svg viewBox={`0 0 ${width} ${height + 34}`} role="img" aria-label={label} style={{ display: "block", width: "100%", height: "auto" }}>
      {[0, top / 2, top].map((g) => (
        <g key={g}>
          <line x1={left} x2={width} y1={y(g)} y2={y(g)} stroke="#2a394c" />
          <text x={left - 8} y={y(g) + 4} textAnchor="end" fontSize="12" fill="var(--muted)">{g === 0 ? "0" : format(g)}</text>
        </g>
      ))}
      {points.map((p, i) => (
        <rect key={p.day} x={left + i * band + band * 0.14} y={y(p.value)} width={band * 0.72} height={Math.max(0, y(0) - y(p.value))} rx="2" fill="var(--bar)" fillOpacity={isToday(p.day) ? 0.5 : 1}>
          <title>{`${dayLabel(p.day)}: ${format(p.value)}`}</title>
        </rect>
      ))}
      {marks.map((i) => (
        <text key={i} x={i === 0 ? left : i === points.length - 1 ? width : left + (i + 0.5) * band} y={height + 28} textAnchor={i === 0 ? "start" : i === points.length - 1 ? "end" : "middle"} fontSize="12" fill="var(--muted)">
          {isToday(points[i].day) ? "Today" : dayLabel(points[i].day)}
        </text>
      ))}
    </svg>
  );
}
