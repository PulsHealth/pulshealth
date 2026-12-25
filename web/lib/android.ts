// What the Android pages need to know that the database does not say.
// Names, units, groups and daily rules come from the `metrics` table, which is
// rendered from docs/protocol/metrics.json.

import type { Group, HealthType } from "./catalog";
import type { WorkoutStat } from "./types";

export interface AndroidMetric {
  key: string;
  name: string;
  /** Null for a metric of states, such as menstruation flow. */
  unit: string | null;
  group: Group;
  daily: "sum" | "mean" | "last" | "max" | "duration" | "none";
  states: Record<string, number> | null;
  first: number;
  last: number;
  latest: number;
}

export const SLEEP = "sleep_stage";
export const HEART_RATE = "HKQuantityTypeIdentifierHeartRate";

// lib/units.ts reads from an identifier what a length measures, and the workout
// view finds the heart rate by its Apple name.
const UNIT_IDENTIFIER: Record<string, string> = {
  heart_rate: HEART_RATE,
  distance: "Distance",
  elevation_gained: "Elevation",
  height: "Height",
};
export const unitIdentifier = (key: string): string => UNIT_IDENTIFIER[key] ?? key;

// Where the list has to be exact and a page need not be.
const SHORT_NAME: Record<string, string> = { [SLEEP]: "Sleep", distance: "Distance", speed: "Speed" };
export const metricName = (m: { key: string; name: string }): string => SHORT_NAME[m.key] ?? m.name;
export const metricHref = (key: string): string => `/android/metric/${encodeURIComponent(key)}`;

/** A metric in the shape the cards take. */
export function cardType(m: AndroidMetric): HealthType {
  return {
    identifier: unitIdentifier(m.key), name: metricName(m), unit: m.unit, kind: m.states ? "category" : "quantity", group: m.group,
    perDay: 0, aggregationStyle: null,
  } as HealthType;
}

export function stateLabel(m: Pick<AndroidMetric, "states">, value: number): string {
  const name = Object.entries(m.states ?? {}).find(([, v]) => v === value)?.[0] ?? "unknown";
  return (name[0].toUpperCase() + name.slice(1)).replaceAll("_", " ");
}

/** "Samsung Galaxy Watch6", or the app where the device is unknown. */
export function sourceName(app: string | null, manufacturer: string | null, model: string | null): string {
  const device = [manufacturer, model].filter(Boolean).join(" ");
  return device || app || "Unknown";
}

/** Where a metric's numbers go on the workout page. */
export function workoutStat(daily: string, x: { total: number | null; mean: number | null; low: number | null; high: number | null }): WorkoutStat {
  return daily === "sum" ? { min: null, avg: null, max: null, sum: x.total } : { min: x.low, avg: x.mean, max: x.high, sum: null };
}
