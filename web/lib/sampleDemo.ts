// The local demo's data: one invented person whose readings look recorded.
// scripts/demo-data/fixtures.py writes sampleYear.json; this file lays it onto
// the calendar so that its last days end now. Types it doesn't hold get
// readings that wander from day to day, seeded by identifier and date.

import sampleYear from "./sampleYear.json";
import { CATALOG } from "./catalog";
import { configuredTimeZone } from "./config";
import { isCumulative } from "./metrics";
import type { RecordedDemo } from "./recordedDemo";
import type { SleepSample } from "./sleep";
import type { Latest, SeriesPoint, TypeStat, WorkoutDetail, WorkoutSeries, WorkoutStat } from "./types";

const DAY = 86_400_000;
const HOUR = 3_600_000;
const Q = "HKQuantityTypeIdentifier";
const SLEEP = "HKCategoryTypeIdentifierSleepAnalysis";
const STAND = "HKCategoryTypeIdentifierAppleStandHour";
const WORKOUT = "HKWorkoutTypeIdentifier";

/** A day's sum, or [mean, lowest, highest, readings]; one reading is its number. */
type Bucket = number | number[] | null;
interface SampleWorkout {
  type: string; day: number; sec: number; span: number; kcal: number; m?: number;
  stats: Record<string, { min?: number; avg?: number; max?: number; sum?: number }>;
  laps?: number[]; // seconds
  route?: number[]; // seconds, latitude and longitude (1e-5°) as differences; then decimetres, dm/s
  series?: Record<string, number[]>; // seconds as differences, value
}
interface SampleYear {
  days: number;
  daily: Record<string, Bucket[]>;
  hourly: Record<string, Bucket[]>;
  stand: string[]; // a digit per hour
  sleep: ([number, string] | null)[]; // seconds from midnight, then stages in half minutes
  goals: number[][];
  workouts: SampleWorkout[];
}
const YEAR = sampleYear as unknown as SampleYear;

function hash(str: string): number {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < str.length; i++) h = Math.imul(h ^ str.charCodeAt(i), 16777619);
  return h >>> 0;
}

function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** A normally distributed number, from Box and Muller. */
const gauss = (rnd: () => number) => Math.sqrt(-2 * Math.log(1 - rnd())) * Math.cos(2 * Math.PI * rnd());
const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));

// ── the calendar ────────────────────────────────────────────────────────────

/** The offset of `zone` from UTC at `t`, in ms. */
function offsetAt(format: Intl.DateTimeFormat, t: number): number {
  const p = Object.fromEntries(format.formatToParts(t).map((x) => [x.type, Number(x.value)]));
  return Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second) - Math.floor(t / 1000) * 1000;
}

/** Local midnights of the sample's days; the last one that has begun is today. */
function calendar(now: number, zone: string) {
  const format = new Intl.DateTimeFormat("en-US", {
    timeZone: zone, hourCycle: "h23", year: "numeric", month: "numeric", day: "numeric",
    hour: "numeric", minute: "numeric", second: "numeric",
  });
  const today = Math.floor((now + offsetAt(format, now)) / DAY); // a day number, local
  // The sample starts on a Monday, and day 0 of Unix time was a Thursday.
  let index = YEAR.days - 1;
  while ((index - today - 3) % 7 !== 0) index--;
  const midnights = Array.from({ length: index + 1 }, (_, i) => {
    const wall = (today - index + i) * DAY;
    const guess = wall - offsetAt(format, wall);
    return wall - offsetAt(format, guess);
  });
  return { index, midnights };
}

// ── types the sample does not hold ──────────────────────────────────────────

interface Baseline { typical: number; spread: number; floor: number; ceil: number }
const KNOWN: Record<string, Baseline> = {
  BodyMassIndex: { typical: 23.4, spread: 0.01, floor: 22, ceil: 25 },
  BodyFatPercentage: { typical: 18, spread: 0.03, floor: 14, ceil: 24 },
  BloodGlucose: { typical: 95, spread: 0.1, floor: 70, ceil: 160 },
  BodyTemperature: { typical: 36.7, spread: 0.006, floor: 36, ceil: 38 },
  BloodPressureSystolic: { typical: 118, spread: 0.05, floor: 100, ceil: 145 },
  BloodPressureDiastolic: { typical: 76, spread: 0.05, floor: 62, ceil: 95 },
  DietaryEnergyConsumed: { typical: 2180, spread: 0.18, floor: 900, ceil: 3900 },
  DietaryWater: { typical: 1900, spread: 0.3, floor: 300, ceil: 4000 },
  DietaryProtein: { typical: 95, spread: 0.25, floor: 30, ceil: 200 },
  DietaryCaffeine: { typical: 180, spread: 0.45, floor: 0, ceil: 500 },
  EnvironmentalAudioExposure: { typical: 68, spread: 0.07, floor: 45, ceil: 95 },
};

function baselineFor(identifier: string, unit: string | null | undefined): Baseline {
  const known = KNOWN[identifier.replace(Q, "")];
  if (known) return known;
  if (isCumulative(identifier)) {
    const typical = (hash(identifier) % 400) + 20;
    return { typical, spread: 0.35, floor: 0, ceil: typical * 4 };
  }
  if (unit === "%") return { typical: 95, spread: 0.02, floor: 80, ceil: 100 };
  if (unit === "count/min") return { typical: 60, spread: 0.12, floor: 30, ceil: 140 };
  if (unit === "degC") return { typical: 36.6, spread: 0.006, floor: 35, ceil: 38 };
  const typical = (hash(identifier) % 80) + 5;
  return { typical, spread: 0.14, floor: typical * 0.4, ceil: typical * 2.2 };
}

// When people move, eat and drink: little at night, most around meals.
const HOURS = [0, 0, 0, 0, 0, 0.1, 0.5, 1.1, 1.3, 0.8, 0.7, 0.9, 1.6, 1.0, 0.7, 0.7, 0.9, 1.3, 1.6, 1.1, 0.7, 0.5, 0.3, 0.1];

function inventedDaily(identifier: string, b: Baseline, midnights: number[]): SeriesPoint[] {
  const sum = isCumulative(identifier);
  const rnd = mulberry32(hash(identifier));
  let drift = gauss(rnd); // what lasts for days: a cold, a holiday, a resolution
  return midnights.map((t) => {
    drift = 0.86 * drift + 0.51 * gauss(rnd);
    const z = 0.55 * drift + 0.83 * gauss(rnd);
    const value = clamp(sum ? b.typical * Math.exp(b.spread * z - b.spread ** 2 / 2) : b.typical * (1 + b.spread * z), b.floor, b.ceil);
    if (sum) return { t, value, min: null, max: null, count: 6 + Math.floor(rnd() * 9) };
    const below = b.spread * (0.4 + rnd()), above = b.spread * (0.4 + rnd());
    return { t, value, min: clamp(value * (1 - below), b.floor, value), max: clamp(value * (1 + above), value, b.ceil), count: 4 + Math.floor(rnd() * 12) };
  });
}

function inventedHours(identifier: string, b: Baseline, day: SeriesPoint): SeriesPoint[] {
  const sum = isCumulative(identifier);
  const rnd = mulberry32(hash(identifier) ^ Math.floor(day.t / HOUR));
  const weights = HOURS.map((h) => (rnd() < 0.25 + h * 0.6 ? -Math.log(1 - rnd()) * h : 0));
  const total = weights.reduce((a, w) => a + w, 0) || 1;
  return weights.flatMap((weight, h): SeriesPoint[] => {
    if (sum) return weight ? [{ t: day.t + h * HOUR, value: (day.value * weight) / total, min: null, max: null, count: 1 + Math.floor(rnd() * 3) }] : [];
    const value = clamp(day.value * (1 + b.spread * 0.8 * gauss(rnd)), b.floor, b.ceil);
    const reach = b.spread * day.value * rnd() * 0.7;
    return [{ t: day.t + h * HOUR, value, min: clamp(value - reach, b.floor, value), max: clamp(value + reach, value, b.ceil), count: 1 + Math.floor(rnd() * 4) }];
  });
}

// ── laying it out ───────────────────────────────────────────────────────────

const point = (t: number, b: Bucket): SeriesPoint[] =>
  b == null ? [] : Array.isArray(b) ? [{ t, value: b[0], min: b[1], max: b[2], count: b[3] }]
    : [{ t, value: b, min: null, max: null, count: 1 }];

function merge(points: SeriesPoint[], t: number, sum: boolean): SeriesPoint[] {
  if (!points.length) return [];
  const count = points.reduce((n, p) => n + p.count, 0);
  if (sum) return [{ t, value: points.reduce((n, p) => n + p.value, 0), min: null, max: null, count }];
  return [{
    // Each hour counts the same: a workout's has many more readings, not more time.
    t, count, value: points.reduce((n, p) => n + p.value, 0) / points.length,
    min: Math.min(...points.map((p) => p.min ?? p.value)), max: Math.max(...points.map((p) => p.max ?? p.value)),
  }];
}

function sleepSamples(midnights: number[], now: number): SleepSample[] {
  const names = { c: "core", d: "deep", r: "rem", a: "awake" } as const;
  return midnights.flatMap((midnight, day) => {
    const night = YEAR.sleep[day];
    if (!night) return [];
    let start = midnight + night[0] * 1000;
    return [...night[1].matchAll(/([cdra])(\d+)/g)].map(([, stage, halves]) => {
      const end = start + Number(halves) * 30_000;
      const sample: SleepSample = { start, end, stage: names[stage as keyof typeof names], source: "demo", sourceName: "Apple Watch" };
      start = end;
      return sample;
    });
  }).filter((s) => s.end <= now);
}

const full = <T>(record: Record<string, T>) => Object.fromEntries(Object.entries(record).map(([k, v]) => [Q + k, v]));

function workoutsUntil(midnights: number[], now: number) {
  const workouts: WorkoutDetail[] = [];
  const workoutSeries: Record<string, WorkoutSeries[]> = {};
  const detailed = YEAR.workouts.filter((w) => w.series);
  const units: Record<string, string> = { HeartRate: "count/min", RunningPower: "W", RunningSpeed: "m/s" };
  const done = YEAR.workouts.filter((w) => w.day < midnights.length && midnights[w.day] + (w.sec + w.span) * 1000 <= now);
  done.reverse().forEach((w, i) => {
    // Only the last weeks keep their route and curves. An older workout shows
    // those of the most similar recent one, stretched to its own time.
    const like = w.series ? w : detailed.filter((x) => x.type === w.type)
      .sort((a, b) => Math.abs((a.m ?? a.span) - (w.m ?? w.span)) - Math.abs((b.m ?? b.span) - (w.m ?? w.span)))[0];
    const uuid = `demo-${i + 1}`;
    const start = midnights[w.day] + w.sec * 1000;
    const at = (s: number) => start + Math.round((s * w.span * 1000) / like.span);
    const route: WorkoutDetail["route"] = [];
    let [t, lat, lon] = [0, 0, 0];
    for (let k = 0; k < (like?.route?.length ?? 0); k += 5) {
      const r = like.route!;
      t += r[k]; lat += r[k + 1]; lon += r[k + 2];
      route.push({ t: at(t), lat: lat / 1e5, lon: lon / 1e5, altitude: r[k + 3] / 10, speed: r[k + 4] / 10 });
    }
    workoutSeries[uuid] = Object.entries(like?.series ?? {}).map(([name, flat]) => {
      const points: WorkoutSeries["points"] = [];
      let s = 0;
      for (let k = 0; k < flat.length; k += 2) points.push({ t: at(s += flat[k]), value: flat[k + 1] });
      return { type: Q + name, unit: units[name], points };
    });
    const laps = (like?.laps ?? []).map(at);
    workouts.push({
      uuid, activityType: w.type, start, end: start + w.span * 1000, durationS: w.span, energyKcal: w.kcal, distanceM: w.m ?? null,
      stats: full(Object.fromEntries(Object.entries(w.stats).map(([k, v]) => [k, v.sum ?? v.avg ?? 0]))),
      statsDetail: full(Object.fromEntries(Object.entries(w.stats).map(([k, v]): [string, WorkoutStat] =>
        [k, { min: v.min ?? null, avg: v.avg ?? null, max: v.max ?? null, sum: v.sum ?? null }]))),
      events: laps.map((end, k) => ({ type: "segment", start: k ? laps[k - 1] : start, end })),
      activities: [], metadata: { HKIndoorWorkout: !route.length }, source: "Apple Watch", route,
    });
  });
  return { workouts, workoutSeries };
}

function build(now: number, zone: string): RecordedDemo & { sleep: SleepSample[] } {
  const { index, midnights } = calendar(now, zone);
  const today = midnights[index];
  const firstHours = YEAR.days - Math.round(Object.values(YEAR.hourly)[0].length / 24);
  const daily: RecordedDemo["daily"] = {}, hourly: RecordedDemo["hourly"] = {};
  const latest: Record<string, Latest> = {};
  const sleep = sleepSamples(midnights, now);
  const workouts = workoutsUntil(midnights, now);

  for (const { identifier, unit } of CATALOG) {
    const sum = isCumulative(identifier) || identifier.startsWith("HKCategory") || identifier === WORKOUT;
    if (YEAR.daily[identifier]) {
      daily[identifier] = YEAR.daily[identifier].slice(0, index).flatMap((b, day) => point(midnights[day], b));
      hourly[identifier] = YEAR.hourly[identifier]?.flatMap((b, h) => {
        const midnight = midnights[firstHours + Math.floor(h / 24)];
        return midnight === undefined ? [] : point(midnight + (h % 24) * HOUR, b);
      }) ?? [];
    } else if (identifier === SLEEP) {
      const asleep = sleep.filter((s) => s.stage !== "awake").map((s) => ({ t: s.start, value: (s.end - s.start) / HOUR, min: null, max: null, count: 1 }));
      let k = 0;
      daily[identifier] = midnights.slice(0, index).flatMap((t, day) => {
        const night = [];
        for (; k < asleep.length && asleep[k].t < midnights[day + 1] - 6 * HOUR; k++) night.push(asleep[k]);
        return merge(night, t, true);
      });
      const hours = new Map<number, SeriesPoint[]>();
      for (const p of asleep.filter((p) => p.t >= midnights[index - 2])) {
        const h = Math.floor(p.t / HOUR) * HOUR;
        hours.set(h, [...(hours.get(h) ?? []), p]);
      }
      hourly[identifier] = [...hours].flatMap(([t, points]) => merge(points, t, true));
      daily[identifier].push(...merge(asleep.slice(k), today, true));
    } else if (identifier === STAND) {
      const stood = (day: number) => [...YEAR.stand[day]].flatMap((d, h) => (d === "1" ? point(midnights[day] + h * HOUR, 1) : []));
      daily[identifier] = midnights.slice(0, index).flatMap((t, day) => merge(stood(day), t, true));
      hourly[identifier] = [...stood(index - 1), ...stood(index)];
    } else if (identifier === WORKOUT) {
      const oldestFirst = workouts.workouts.map((w) => point(w.start, 1)[0]).reverse();
      daily[identifier] = midnights.slice(0, index).flatMap((t, day) =>
        merge(oldestFirst.filter((p) => p.t >= t && p.t < midnights[day + 1]), t, true));
      hourly[identifier] = oldestFirst.filter((p) => p.t >= midnights[index - 1]);
    } else {
      const b = baselineFor(identifier, unit);
      const days = inventedDaily(identifier, b, midnights);
      daily[identifier] = days.slice(0, index);
      hourly[identifier] = days.slice(-2).flatMap((day) => inventedHours(identifier, b, day));
    }
    // Today is what has happened so far.
    hourly[identifier] = hourly[identifier].filter((p) => p.t + HOUR / 2 <= now);
    if (identifier !== SLEEP) daily[identifier].push(...merge(hourly[identifier].filter((p) => p.t >= today), today, sum));
    const last = hourly[identifier].at(-1) ?? daily[identifier].at(-1);
    if (last) {
      const t = Math.min(last.t + (hash(identifier) % 50) * 60_000, now - 120_000);
      latest[identifier] = { identifier, unit: identifier === SLEEP ? "h" : unit ?? null, t, value: sum ? daily[identifier].at(-1)!.value : last.value };
    }
  }

  const stats: TypeStat[] = CATALOG.flatMap(({ identifier, perDay }) => {
    const points = daily[identifier];
    if (!points.length) return [];
    const counted = points.reduce((n, p) => n + p.count, 0);
    // A day's sum does not say how many readings it had.
    const rows = identifier === WORKOUT || counted > points.length * 1.5 ? counted : Math.round(points.length * Math.max(1, perDay));
    return [{ identifier, rows, earliest: points[0].t, latest: latest[identifier].t }];
  });
  const sofar = (identifier: string) => Math.round(daily[identifier].find((p) => p.t === today)?.value ?? 0);
  const goals = YEAR.goals[index];
  return {
    version: 1, generatedAt: now, today, timeZone: zone, daily, hourly, latest, stats, sleep, ...workouts,
    rings: {
      date: today, moveMode: 0, moveKcal: sofar(`${Q}ActiveEnergyBurned`), moveGoalKcal: goals[0],
      exerciseMin: sofar(`${Q}AppleExerciseTime`), exerciseGoalMin: goals[1],
      standHours: sofar(STAND), standGoalHours: goals[2], moveTimeMin: null, moveTimeGoalMin: null, hasData: true,
    },
  };
}

let cached: { key: string; data: ReturnType<typeof build> } | undefined;

/** The sample, as of now. Rebuilt every five minutes, so today keeps filling. */
export function sampleDemo(now = Date.now(), zone = configuredTimeZone()): ReturnType<typeof build> {
  const key = `${zone} ${Math.floor(now / 300_000)}`;
  if (cached?.key !== key) cached = { key, data: build(now, zone) };
  return cached.data;
}
