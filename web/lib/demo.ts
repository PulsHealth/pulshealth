// What the viewer shows without a database (never in production): the invented
// person in sampleDemo.ts, or a local preview file (recordedDemo.ts).

import { recordedDemo, recordedSeries, type RecordedDemo } from "./recordedDemo";
import { DEFAULT_USER_ID } from "./config";
import { sampleDemo } from "./sampleDemo";
import type { ActivityRingsData, Latest, Profile, RangeKey, Series, TypeStat, User, Workout, WorkoutDetail, WorkoutSeries } from "./types";

const demo = (): RecordedDemo => recordedDemo() ?? sampleDemo();

export function demoSeries(identifier: string, range: RangeKey): Series {
  return recordedSeries(demo(), identifier, range);
}

export function demoLatest(identifier: string): Latest | null {
  return demo().latest[identifier] ?? null;
}

export function demoTodaySum(identifier: string): number {
  const data = demo();
  return data.daily[identifier]?.find((p) => p.t === data.today)?.value ?? 0;
}

export function demoActivityRings(): ActivityRingsData {
  return demo().rings;
}

export function demoStats(): TypeStat[] {
  return demo().stats;
}

export function demoWorkouts(limit = 40): Workout[] {
  return demo().workouts.slice(0, limit).map(({ uuid, activityType, start, end, durationS, energyKcal, distanceM }) => ({ uuid, activityType, start, end, durationS, energyKcal, distanceM }));
}

export function demoWorkoutDetail(uuid: string): WorkoutDetail | null {
  return demo().workouts.find((w) => w.uuid === uuid) ?? null;
}

export function demoWorkoutSeries(uuid: string): WorkoutSeries[] {
  return demo().workoutSeries[uuid] ?? [];
}

// The one demo user, under the seeded id so it matches the default viewer user.
export function demoUsers(): User[] {
  return [{ id: DEFAULT_USER_ID, name: "Demo", email: null }];
}

export function demoProfile(): Profile {
  const now = new Date();
  const dobMs = Date.UTC(1990, 5, 15);
  let age = now.getFullYear() - 1990;
  if (now.getMonth() < 5 || (now.getMonth() === 5 && now.getDate() < 15)) age--;
  return { dob: dobMs, biologicalSex: "male", age, maxHr: 220 - age, restingHr: Math.round(demo().latest.HKQuantityTypeIdentifierRestingHeartRate?.value ?? 55) };
}
