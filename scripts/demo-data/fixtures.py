#!/usr/bin/env python3
"""Write the invented person of sample.py into the repository's own demos.

  fixtures.py            # after a change to sample.py or routes.json

  web/lib/sampleYear.json                          the viewer without a database
  web/lib/samplePath.json                          the route in its map settings
  PulsHealth/Sources/Explore/SampleYearData.swift  the app's sample screens (debug builds)

Seeder, in tools/simulator-seeder, puts the last 28 days of sampleYear.json into
a simulator's Health app.

Everything is kept by day, so whoever reads it can let the last day be today.
Python 3.9+, standard library only.
"""

from __future__ import annotations

import json
import statistics
from collections import defaultdict
from pathlib import Path

import sample
from build_pack import C, Q, QUANTITY
from paths import M_LAT, Street

ROOT = Path(__file__).resolve().parents[2]
DAYS = 378  # a year and the days it takes to line up weekdays
RECENT_HOURS = 28  # the last days hour by hour
RECENT_WORKOUTS = 35  # the last days whose workouts keep route and curves
STAGES = {3: "c", 4: "d", 5: "r", 2: "a"}


def number(value, digits):
    value = round(value, digits)
    return int(value) if value == int(value) else value


def bucket(name, values):
    """A sum, or [mean, lowest, highest, readings], as one number where it can be."""
    if QUANTITY[name][1] == "sum":
        return number(sum(values), 1)
    mean = statistics.fmean(values)
    digits = 3 if mean < 2 else 1
    if len(values) == 1:
        return number(mean, digits)
    return [number(mean, digits), number(min(values), digits), number(max(values), digits), len(values)]


def over_time(readings):
    """The mean of [second of the day, value] over time, as Health averages heart
    rate: a workout's many readings count for its minutes, not their number."""
    readings = sorted(readings)
    ends = [t for t, _ in readings[1:]] + [86400]
    held = [min(max(end - t, 1), 1800) for (t, _), end in zip(readings, ends)]
    return sum(v * h for (_, v), h in zip(readings, held)) / sum(held)


def simplify(points, tolerance=3.0):
    """Drop points that lie on the line between their neighbours (Douglas–Peucker, metres)."""
    lon = M_LAT * 0.7387  # at Boston's latitude
    xy = [(p[1] * M_LAT, p[2] * lon) for p in points]
    keep, stack = {0, len(points) - 1}, [(0, len(points) - 1)]
    while stack:
        a, b = stack.pop()
        (ax, ay), (bx, by) = xy[a], xy[b]
        length = ((bx - ax) ** 2 + (by - ay) ** 2) ** 0.5
        worst, at = 0, None
        for i in range(a + 1, b):
            x, y = xy[i]
            off = abs((bx - ax) * (ay - y) - (ax - x) * (by - ay)) / length if length > 1 else ((x - ax) ** 2 + (y - ay) ** 2) ** 0.5
            if off > worst:
                worst, at = off, i
        # Every half minute stays, for the speed and the heights.
        if at is not None and worst <= tolerance and points[b][0] - points[a][0] > 30:
            at = (a + b) // 2
            worst = tolerance + 1
        if worst > tolerance:
            keep.add(at)
            stack += [(a, at), (at, b)]
    return [points[i] for i in sorted(keep)]


def web(pack):
    types, days = pack["types"], pack["days"]
    daily = defaultdict(lambda: defaultdict(list))
    hourly = defaultdict(lambda: defaultdict(list))
    heart = defaultdict(list)
    for t, _source, day, sec, _dur, value, _md in pack["quantity"]:
        daily[types[t]][day].append(value)
        if day >= days - RECENT_HOURS:
            hourly[types[t]][(day - days + RECENT_HOURS) * 24 + int(sec // 3600)].append(value)
        if types[t] == Q + "HeartRate":
            heart[day].append((sec, value))
    nights, stand = defaultdict(list), defaultdict(list)
    for t, _source, day, sec, dur, value, *rest in pack["category"]:
        if types[t] == C + "SleepAnalysis":
            wake = day * 86400 + sec + rest[0]  # the night belongs to the morning
            nights[int(wake // 86400)].append((day * 86400 + sec, dur, value))
        elif value == 0:
            stand[day].append(int(sec // 3600))
    sleep = []
    for day in range(days):
        parts = sorted(nights.get(day, []))
        sleep.append([round(parts[0][0] - day * 86400), "".join(f"{STAGES[v]}{number(d / 30, 0)}" for _, d, v in parts)] if parts else None)

    workouts = []
    for w in pack["workouts"]:
        stats = {k.replace(Q, ""): v for k, v in w["statsDetail"].items()}
        out = {"type": w["activityType"], "day": w["day"], "sec": round(w["sec"]), "span": w["span"], "kcal": number(w["energy"], 0),
               "stats": stats}
        if "distance" in w:
            out["m"] = number(w["distance"], 0)
        if w["day"] >= days - RECENT_WORKOUTS:
            if "route" in w:
                points = simplify(w["route"])
                out["laps"] = [e[2] for e in w["events"]]
                flat, last = [], (0, 0, 0)
                for p in points:
                    now = (round(p[0]), round(p[1] * 1e5), round(p[2] * 1e5))
                    flat += [now[0] - last[0], now[1] - last[1], now[2] - last[2], round(p[3] * 10), round(p[4] * 10)]
                    last = now
                out["route"] = flat
            series = {}
            for name in ("HeartRate", "RunningPower", "RunningSpeed"):
                points = w["series"].get(Q + name)
                if points:
                    every = max(10, w["span"] / 360)
                    thin, due = [], 0
                    for t, v in points:
                        if t >= due:
                            thin += [round(t - (thin and sum(thin[::2]) or 0)), v]
                            due = t + every - 2
                    series[name] = thin
            out["series"] = series
        workouts.append(out)
    by_day = {t: [bucket(t, daily[t][d]) if d in daily[t] else None for d in range(days)] for t in sorted(daily)}
    for day, readings in heart.items():
        by_day[Q + "HeartRate"][day][0] = number(over_time(readings), 1)
    return {
        "about": "An invented person, written by scripts/demo-data/fixtures.py. Routes: © OpenStreetMap contributors, Overture Maps (ODbL).",
        "days": days,
        "daily": by_day,
        "hourly": {t: [bucket(t, hourly[t][h]) if h in hourly[t] else None for h in range(RECENT_HOURS * 24)] for t in sorted(hourly)},
        "stand": ["".join("1" if h in stand[d] else "0" for h in range(24)) for d in range(days)],
        "sleep": sleep,
        "goals": [[r[1], r[2], r[3]] for r in pack["rings"]],
        "workouts": workouts,
    }


def steps(rows, width=12):
    """Rounded rows as the differences between them, a few to a line."""
    out, last = [], None
    for row in rows:
        now = [round(v) for v in row]
        out.append(",".join(str(a - b) for a, b in zip(now, last or [0] * len(now))))
        last = now
    return "\n".join(" ".join(out[i:i + width]) for i in range(0, len(out), width))


def app(pack):
    """Text the app's debug builds read: a line per day, and one per workout."""
    types, days = pack["types"], pack["days"]
    daily = defaultdict(lambda: defaultdict(list))
    heart = defaultdict(list)
    for t, _source, day, sec, _dur, value, _md in pack["quantity"]:
        daily[types[t].replace(Q, "")][day].append(value)
        if types[t] == Q + "HeartRate":
            heart[day].append((sec, value))
    minutes = defaultdict(lambda: defaultdict(float))
    bed, stood = {}, defaultdict(int)
    for t, _source, day, sec, dur, value, *rest in pack["category"]:
        if types[t] == C + "SleepAnalysis":
            wake = int((day * 86400 + sec + rest[0]) // 86400)
            minutes[wake][value] += dur / 60
            bed[wake] = min(bed.get(wake, 9999), round((day - wake) * 1440 + sec / 60))
        elif value == 0:
            stood[day] += 1

    def cell(name, day, digits=0, how=sum):
        values = daily[name].get(day)
        return str(number(how(values), digits)) if values else ""

    rows = [",".join([
        cell("StepCount", d), cell("ActiveEnergyBurned", d), cell("AppleExerciseTime", d), str(stood[d]), cell("DistanceCycling", d),
        str(number(over_time(heart[d]), 1)) if d in heart else "", cell("HeartRate", d, 0, min), cell("HeartRate", d, 0, max),
        cell("RestingHeartRate", d), cell("HeartRateVariabilitySDNN", d, 1, statistics.fmean), cell("BodyMass", d, 1),
        str(bed.get(d, "")), *(str(round(minutes[d][stage])) if d in bed else "" for stage in (3, 4, 5, 2)),
    ]) for d in range(days)]
    workouts = [",".join([w["activityType"], str(w["day"]), str(round(w["sec"] / 60)), str(round(w["span"] / 60)),
                          str(round(w["energy"])), str(round(w.get("distance", 0)) or "")]) for w in pack["workouts"]]

    # One run and one hour of weights with all their curves, for a workout's page.
    run = next(w for w in reversed(pack["workouts"]) if w["activityType"] == "running" and 8400 < w["distance"] < 8600)
    weights = next(w for w in reversed(pack["workouts"]) if w["activityType"] == "functional_strength_training")

    beats = sorted(v for values in daily["HeartRate"].values() for v in values)
    low, high, bins = 38, 190, 38
    counts = [0] * bins
    for v in beats:
        counts[min(bins - 1, max(0, int((v - low) * bins / (high - low))))] += 1
    at = [beats[int(len(beats) * p)] for p in (0.05, 0.5, 0.95)]
    joined = "\n".join
    return f'''#if DEBUG
/// Written by scripts/demo-data/fixtures.py; `SampleYear` reads it. An invented
/// person, nobody's records.
enum SampleYearData {{
    /// One line per day, the first a Monday: steps, active energy, exercise
    /// minutes, stand hours, metres ridden; heart rate mean, lowest, highest;
    /// resting heart rate, HRV, weight; bedtime in minutes from midnight, and
    /// minutes of core, deep, REM and awake.
    static let days = """
{joined(rows)}
"""

    /// Activity, day, start minute, minutes, kilocalories, metres.
    static let workouts = """
{joined(workouts)}
"""

    /// Every heart rate reading of the year, from {low} to {high} in {bins} equal steps.
    static let heartRates = {counts}
    static let heartRateMean = {statistics.fmean(beats):.1f}
    static let heartRateDeviation = {statistics.pstdev(beats):.1f}
    /// The lowest, the 5th, 50th and 95th percentile, and the highest.
    static let heartRateLevels: [Double] = {[beats[0], *at, beats[-1]]}

    /// A run in full; `SampleYear.curves` reads it. Its route is second, latitude
    /// and longitude in 1/100,000 degree and altitude in decimetres, each as the
    /// step from the point before. Route: © OpenStreetMap contributors, Overture
    /// Maps (ODbL).
    static let runRoute = """
{steps([[p[0], p[1] * 1e5, p[2] * 1e5, p[3] * 10] for p in simplify(run["route"])])}
"""
    /// Second and value, steps again. Speed in cm/s, distance in decimetres.
    static let runHeartRate = """
{steps(run["series"][Q + "HeartRate"])}
"""
    static let runDistance = """
{steps([[t, m * 10] for t, m in run["series"][Q + "DistanceWalkingRunning"]])}
"""
    static let runPower = """
{steps(run["series"][Q + "RunningPower"][::2])}
"""
    static let runSpeed = """
{steps([[t, v * 100] for t, v in run["series"][Q + "RunningSpeed"][::2]])}
"""
    static let weightsHeartRate = """
{steps(weights["series"][Q + "HeartRate"])}
"""
}}
#endif
'''


def write(path, text):
    (ROOT / path).write_text(text)
    print(f"{path}: {len(text) / 1000:.0f} KB")


def main():
    pack = sample.sample(DAYS)
    write("web/lib/sampleYear.json", json.dumps(web(pack), separators=(",", ":"), ensure_ascii=False) + "\n")
    write("PulsHealth/Sources/Explore/SampleYearData.swift", app(pack))
    path = Street("river-loop")
    points = simplify([[d / 3, *path.at(d)[:2]] for d in range(0, int(path.length), 5)])
    write("web/lib/samplePath.json", json.dumps([[round(p[1], 5), round(p[2], 5)] for p in points], separators=(",", ":")) + "\n")


if __name__ == "__main__":
    main()
