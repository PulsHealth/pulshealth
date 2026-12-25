// What Android phones sent (server/db/migrations/052_records.sql), kept apart
// from Apple's: nothing here reads an Apple table or is added to one. Several
// apps can hold the same walk or night, so every number comes from one app and
// device, or from Android's own total, through the functions of
// 054_records_reading.sql, which the product API uses too.
//
// The rules of series.ts for accounts mode hold here as well: a metric is
// picked by an id known before the scan, never by a join, and every time bound
// is a timestamptz.

import { cache } from "react";
import { scoped } from "../db";
import { metricName, SLEEP, sourceName, unitIdentifier, workoutStat, type AndroidMetric } from "../android";
import { RANGES, resolvePresetWindow } from "../metrics";
import { reportingTimeZone } from "../reportingTimeZone";
import { sleepSessions, type SleepSession, type SleepStage } from "../sleep";
import { sleepRangeDates } from "../sleepTimeline";
import type { RangeKey, RoutePoint, Series, Workout, WorkoutDetail, WorkoutEvent, WorkoutSeries } from "../types";
import { isUuid } from "../uuid";
import { staleWhileRevalidate } from "./cache";
import { liveRead } from "./source";
import { getStats } from "./stats";

const DAY = 86_400_000;
const WORKOUT = "ExerciseSessionRecord";

export interface Platforms { android: boolean; iphone: boolean }

/**
 * Which phones someone's data came from. The dashboard of someone without
 * Android data never changes: that is settled by one index lookup, and also
 * the answer when nothing can be read.
 */
export async function getPlatforms(userId: string): Promise<Platforms> {
  return loadPlatforms(userId).catch(() => ({ android: false, iphone: true }));
}

const loadPlatforms = staleWhileRevalidate(60_000, (userId): Promise<Platforms> =>
  liveRead("getPlatforms", () => ({ android: false, iphone: true }), async () => {
    const [row] = await scoped(userId, (q) => q<{ android: boolean }>(
      `SELECT EXISTS (SELECT 1 FROM records WHERE user_id = $1::uuid AND deleted_at IS NULL)
           OR EXISTS (SELECT 1 FROM platform_totals WHERE user_id = $1::uuid) AS android`, [userId]));
    if (!row?.android) return { android: false, iphone: true };
    return { android: true, iphone: (await getStats(userId)).size > 0 };
  }));

// "%" is stored as a fraction.
const scale = (unit: string | null) => (unit === "%" ? 100 : 1);
const num = (value: number | null, by = 1) => (value == null ? null : Number(value) * by);

/** The metrics that have readings, with the newest of each. */
export const getAndroidMetrics = cache(async function getAndroidMetrics(userId: string): Promise<AndroidMetric[]> {
  return liveRead("getAndroidMetrics", () => [], async () => {
    const rows = await scoped(userId, (q) => q<Omit<AndroidMetric, "first" | "last"> & { first: string; last: string }>(
      `SELECT m.key, m.name, m.unit, m.group_key AS group, m.daily_rule AS daily, m.states,
              (extract(epoch from a.start_ts) * 1000)::bigint AS first,
              (extract(epoch from z.start_ts) * 1000)::bigint AS last,
              z.value AS latest
         FROM metrics m
        CROSS JOIN LATERAL (SELECT start_ts FROM readings
              WHERE user_id = $1::uuid AND metric_id = m.metric_id ORDER BY start_ts LIMIT 1) a
        CROSS JOIN LATERAL (SELECT start_ts, value FROM readings
              WHERE user_id = $1::uuid AND metric_id = m.metric_id ORDER BY start_ts DESC LIMIT 1) z
        ORDER BY m.metric_id`, [userId]));
    return rows.map((r) => ({ ...r, first: Number(r.first), last: Number(r.last), latest: Number(r.latest) * scale(r.unit) }));
  });
});

/** The unit a day's or an hour's value is in. */
const valueUnit = (m: AndroidMetric) => (m.daily === "duration" ? "min" : m.daily === "none" ? "count" : m.unit);

/** One metric over a preset range: hours for a day, else days or longer. */
export async function getAndroidSeries(userId: string, m: AndroidMetric, range: RangeKey): Promise<Series> {
  const adds = m.daily === "sum" || m.daily === "duration" || m.daily === "none";
  const by = scale(m.unit);
  const series: Series = { identifier: unitIdentifier(m.key), unit: valueUnit(m), agg: adds ? "sum" : "avg", bucketMs: RANGES[range].bucketMs, points: [] };
  const window = resolvePresetWindow(range, new Date(), m.first);
  if (!window) return series;
  return liveRead("getAndroidSeries", () => series, async () => {
    const timeZone = await reportingTimeZone(userId);
    type Row = { t: string; value: number | null; low: number | null; high: number | null; n: string };
    const rows = await scoped(userId, (q) => range === "D"
      ? q<Row>(
        `WITH per_stream AS (
           SELECT time_bucket('1 hour'::interval, r.start_ts, $4::text) AS t, r.stream_id,
                  sum(r.value) AS total, avg(r.value) AS mean, min(r.value) AS low, max(r.value) AS high, count(*) AS n,
                  sum(extract(epoch from r.end_ts - r.start_ts))::float8 / 60 AS minutes
             FROM readings r
            WHERE r.user_id = $1::uuid
              AND r.metric_id = (SELECT metric_id FROM metrics WHERE key = $2)
              AND r.start_ts >= time_bucket('1 hour'::interval, $3::timestamptz, $4::text)
            GROUP BY 1, 2
         )
         SELECT DISTINCT ON (t) (extract(epoch from t) * 1000)::bigint AS t,
                CASE $5 WHEN 'sum' THEN total WHEN 'duration' THEN minutes WHEN 'none' THEN n ELSE mean END::float8 AS value,
                low, high, n
           FROM per_stream
          ORDER BY t, CASE $5 WHEN 'sum' THEN total WHEN 'duration' THEN minutes ELSE n END DESC, stream_id`,
        [userId, m.key, window.start, timeZone, m.daily])
      : q<Row>(
        `SELECT (extract(epoch from b.t) * 1000)::bigint AS t,
                CASE WHEN $6 THEN sum(b.value) ELSE avg(b.value) END AS value,
                min(b.low) AS low, max(b.high) AS high, sum(b.readings) AS n
           FROM (
             SELECT time_bucket($5::interval, d.day::timestamp AT TIME ZONE $4::text, $4::text) AS t, d.*
               FROM record_days($1::uuid, (SELECT metric_id FROM metrics WHERE key = $2),
                      (time_bucket($5::interval, $3::timestamptz, $4::text) AT TIME ZONE $4::text)::date,
                      (now() AT TIME ZONE $4::text)::date, $4::text) d
           ) b
          GROUP BY b.t ORDER BY b.t`,
        [userId, m.key, window.start, timeZone, window.bucket, adds]));
    series.bucketMs = window.bucketMs;
    series.points = rows.filter((r) => r.value != null).map((r) => ({
      t: Number(r.t), value: Number(r.value) * by, min: adds ? null : num(r.low, by), max: adds ? null : num(r.high, by), count: Number(r.n),
    }));
    return series;
  });
}

/** One value per day with data since `from`, in the unit of getAndroidSeries. */
export async function getAndroidDays(userId: string, m: AndroidMetric, from: Date): Promise<{ date: string; value: number }[]> {
  return liveRead("getAndroidDays", () => [], async () => {
    const timeZone = await reportingTimeZone(userId);
    const rows = await scoped(userId, (q) => q<{ date: string; value: number }>(
      `SELECT d.day::text AS date, d.value
         FROM record_days($1::uuid, (SELECT metric_id FROM metrics WHERE key = $2),
                ($3::timestamptz AT TIME ZONE $4::text)::date, (now() AT TIME ZONE $4::text)::date, $4::text) d
        ORDER BY d.day`, [userId, m.key, from, timeZone]));
    return rows.map((r) => ({ date: r.date, value: Number(r.value) * scale(m.unit) }));
  });
}

const STAGES: Record<string, SleepStage> = { awake: "awake", rem: "rem", light: "core", deep: "deep", asleep: "unspecified" };

/** Nights in the shape of the Apple ones: `core` is what Android calls light sleep. */
export async function getAndroidSleep(userId: string, range: RangeKey, now = Date.now()): Promise<SleepSession[]> {
  return liveRead("getAndroidSleep", () => [], async () => {
    const timeZone = await reportingTimeZone(userId);
    const earliest = range === "ALL" ? (await getAndroidMetrics(userId)).find((m) => m.key === SLEEP)?.first : null;
    const { first, last } = sleepRangeDates(range, now, timeZone, earliest);
    const rows = await scoped(userId, (q) => q<{
      start: string; end: string; stage: string; stream_id: number; app_id: string; manufacturer: string | null; model: string | null;
    }>(
      `SELECT (extract(epoch from s.start_ts) * 1000)::bigint AS start, (extract(epoch from s.end_ts) * 1000)::bigint AS end,
              s.stage, s.stream_id, t.app_id, d.manufacturer, d.model
         FROM record_sleep($1::uuid, $2::timestamptz, $3::timestamptz) s
         JOIN data_streams t ON t.stream_id = s.stream_id
         LEFT JOIN data_devices d ON d.device_id = t.device_id
        ORDER BY s.start_ts, s.end_ts`,
      [userId, new Date(Date.parse(first) - 2 * DAY), new Date(now)]));
    return sleepSessions(rows.flatMap((r) => STAGES[r.stage] ? [{
      start: Number(r.start), end: Number(r.end), stage: STAGES[r.stage], source: String(r.stream_id), sourceName: sourceName(r.app_id, r.manufacturer, r.model),
    }] : []), timeZone).filter((s) => s.date >= first && s.date <= last);
  });
}

// Distance, energy and heart rate are records of their own on Android, so they
// are what was measured while the workout lasted.
const WORKOUT_COLUMNS = `r.record_uuid::text AS uuid, r.detail ->> 'exerciseType' AS type,
  (extract(epoch from r.start_ts) * 1000)::bigint AS start, (extract(epoch from r.end_ts) * 1000)::bigint AS end`;
const WORKOUT_FILTER = `r.user_id = $1::uuid AND r.deleted_at IS NULL
  AND r.external_type_id IN (SELECT external_type_id FROM external_types WHERE name = '${WORKOUT}')`;

export async function getAndroidWorkouts(userId: string, limit = 40): Promise<Workout[]> {
  return liveRead("getAndroidWorkouts", () => [], async () => {
    const rows = await scoped(userId, (q) => q<{
      uuid: string; type: string | null; start: string; end: string; distance: number | null; energy: number | null;
    }>(
      `SELECT ${WORKOUT_COLUMNS}, x.distance, x.energy
         FROM (SELECT * FROM records r WHERE ${WORKOUT_FILTER} ORDER BY r.start_ts DESC LIMIT $2) r
         LEFT JOIN LATERAL (
           SELECT max(s.total) FILTER (WHERE m.key = 'distance') AS distance, max(s.total) FILTER (WHERE m.key = 'active_energy') AS energy
             FROM record_span($1::uuid, (SELECT array_agg(metric_id) FROM metrics WHERE key IN ('distance', 'active_energy')), r.start_ts, r.end_ts, r.stream_id) s
             JOIN metrics m ON m.metric_id = s.metric_id
         ) x ON true
        ORDER BY r.start_ts DESC`, [userId, limit]));
    return rows.map((r) => ({
      uuid: r.uuid, activityType: r.type ?? "Workout", start: Number(r.start), end: Number(r.end),
      durationS: (Number(r.end) - Number(r.start)) / 1000, energyKcal: num(r.energy), distanceM: num(r.distance),
    }));
  });
}

export interface AndroidWorkout {
  workout: WorkoutDetail;
  title: string | null;
  series: WorkoutSeries[];
  /** What each metric of the workout is called and counted in. */
  labels: Record<string, { name: string; unit: string | null }>;
}

/** One workout with its path and the curves measured during it. */
export const getAndroidWorkout = cache(async function getAndroidWorkout(userId: string, uuid: string): Promise<AndroidWorkout | null> {
  return liveRead("getAndroidWorkout", () => null, async () => {
    if (!isUuid(uuid)) return null;
    return scoped(userId, async (q) => {
      type Part = { start: number; end: number };
      const [r] = await q<{
        uuid: string; type: string | null; start: string; end: string; title: string | null; notes: string | null;
        parts: Part[] | null; laps: Part[] | null; app_id: string; manufacturer: string | null; model: string | null;
        ts: string[] | null; lat: number[] | null; lon: number[] | null; altitude: (number | null)[] | null;
      }>(
        `SELECT ${WORKOUT_COLUMNS}, r.detail ->> 'title' AS title, r.detail ->> 'notes' AS notes,
                r.detail -> 'segments' AS parts, r.detail -> 'laps' AS laps, t.app_id, d.manufacturer, d.model,
                (SELECT array_agg((extract(epoch from x) * 1000)::bigint ORDER BY i) FROM unnest(p.ts) WITH ORDINALITY u(x, i)) AS ts,
                p.lat, p.lon, p.altitude_m AS altitude
           FROM records r
           JOIN data_streams t ON t.stream_id = r.stream_id
           LEFT JOIN data_devices d ON d.device_id = t.device_id
           LEFT JOIN record_routes p ON p.record_id = r.record_id
          WHERE ${WORKOUT_FILTER} AND r.record_uuid = $2::uuid`, [userId, uuid]);
      if (!r) return null;

      const spans = await q<{
        key: string; name: string; unit: string | null; daily: string; total: number | null; mean: number | null; low: number | null; high: number | null;
        t: string[]; values: number[];
      }>(
        `SELECT m.key, m.name, m.unit, m.daily_rule AS daily, s.total, s.mean, s.low, s.high,
                CASE WHEN m.daily_rule = 'mean' THEN c.t ELSE '{}' END AS t, CASE WHEN m.daily_rule = 'mean' THEN c.values ELSE '{}' END AS values
           FROM records r
          CROSS JOIN LATERAL record_span($1::uuid,
                (SELECT array_agg(metric_id) FROM metrics WHERE group_key IN ('activity', 'heart', 'respiratory')), r.start_ts, r.end_ts, r.stream_id) s
           JOIN metrics m ON m.metric_id = s.metric_id
          CROSS JOIN LATERAL (
            SELECT array_agg((extract(epoch from x.start_ts) * 1000)::bigint ORDER BY x.start_ts) AS t, array_agg(x.value ORDER BY x.start_ts) AS values
              FROM readings x
             WHERE x.user_id = $1::uuid AND x.metric_id = s.metric_id AND x.stream_id = s.stream_id
               AND x.start_ts >= r.start_ts AND x.start_ts <= r.end_ts) c
          WHERE ${WORKOUT_FILTER} AND r.record_uuid = $2::uuid
          ORDER BY m.metric_id`, [userId, uuid]);

      const route: RoutePoint[] = (r.ts ?? []).map((t, i) => ({
        t: Number(t), lat: r.lat![i], lon: r.lon![i], altitude: r.altitude![i] == null ? null : Number(r.altitude![i]), speed: null,
      }));
      const mark = (type: string, parts: Part[] | null): WorkoutEvent[] => (parts ?? []).map((p) => ({ type, start: Number(p.start), end: Number(p.end) }));
      const start = Number(r.start), end = Number(r.end);
      const total = (key: string) => num(spans.find((s) => s.key === key)?.total ?? null);
      return {
        title: r.title,
        labels: Object.fromEntries(spans.map((s) => [unitIdentifier(s.key), { name: metricName(s), unit: s.unit }])),
        series: spans.filter((s) => s.t.length > 1).map((s) => ({
          type: unitIdentifier(s.key), unit: s.unit, points: s.t.map((t, i) => ({ t: Number(t), value: Number(s.values[i]) * scale(s.unit) })),
        })),
        workout: {
          uuid: r.uuid, activityType: r.type ?? "Workout", start, end, durationS: (end - start) / 1000,
          energyKcal: total("active_energy"), distanceM: total("distance"), stats: {},
          statsDetail: Object.fromEntries(spans.map((s) => {
            const by = scale(s.unit);
            return [unitIdentifier(s.key), workoutStat(s.daily, { total: num(s.total, by), mean: num(s.mean, by), low: num(s.low, by), high: num(s.high, by) })];
          })),
          events: [...mark("lap", r.laps), ...mark("segment", r.parts)], activities: [],
          metadata: r.notes ? { Notes: r.notes } : {}, source: sourceName(r.app_id, r.manufacturer, r.model), route,
        },
      };
    });
  });
});
