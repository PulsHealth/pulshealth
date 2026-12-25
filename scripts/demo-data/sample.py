#!/usr/bin/env python3
"""Invent half a year of one person's health data that looks recorded.

  sample.py --out sample.json.gz                 # 26 weeks, about 4 MB
  sample.py --out sample.json.gz --days 28

Writes a pack in build_pack.py's format, so load.py fills an account with it,
preview.py shows it in a local viewer and records.py turns it into Android
records. Nobody's data goes in: every number comes from the rules below and a
seed, so the same command always writes the same person. How much real readings
vary, how fast a heart answers a hill and how a night is divided were measured
on real recordings; none of those recordings is here.

The person lives in Boston and runs, rides, walks and lifts. Workouts follow
routes.json: real streets and trails with real heights (see README.md), and
the heart rate, pace and power of a workout follow from the ground under it.

Python 3.9+, standard library only.
"""

from __future__ import annotations

import argparse
import bisect
import gzip
import json
import math
import random
import uuid
from pathlib import Path

from build_pack import AGGREGATES, C, CATALOG_UNITS, Q

ROUTES = {r["id"]: r for r in json.loads((Path(__file__).parent / "routes.json").read_text())}
WATCH, PHONE = 0, 1
MASS = 74.6  # kg
MAX_HR = 189
M_LAT = 111_200.0
CORE, DEEP, REM, AWAKE = 3, 4, 5, 2  # HKCategoryValueSleepAnalysis


class Drift:
    """Noise with a memory: each value stays near the last one (an AR(1) process)."""

    def __init__(self, rng, sd, memory_s, step_s=1.0):
        self.rng, self.sd, self.keep = rng, sd, math.exp(-step_s / memory_s)
        self.value = rng.gauss(0, sd)

    def next(self):
        self.value = self.value * self.keep + self.rng.gauss(0, self.sd * math.sqrt(1 - self.keep ** 2))
        return self.value


# ── the ground ──────────────────────────────────────────────────────────────


class Path_:
    """A route walked by distance; `at` gives latitude, longitude and height."""

    def __init__(self, route_id, start=0.0, reverse=False):
        pts = ROUTES[route_id]["points"]
        if start:  # a loop can begin anywhere on it
            k = int(start * (len(pts) - 1))
            pts = pts[k:-1] + pts[:k + 1]
        self.pts = pts[::-1] if reverse else pts
        self.m_lon = 111_320 * math.cos(math.radians(pts[0][0]))
        self.cum = [0.0]
        for a, b in zip(self.pts, self.pts[1:]):
            self.cum.append(self.cum[-1] + math.hypot((b[0] - a[0]) * M_LAT, (b[1] - a[1]) * self.m_lon))
        self.length = self.cum[-1]

    def at(self, d):
        d = min(max(d, 0.0), self.length)
        i = min(max(bisect.bisect_right(self.cum, d) - 1, 0), len(self.pts) - 2)
        a, b = self.pts[i], self.pts[i + 1]
        f = (d - self.cum[i]) / max(self.cum[i + 1] - self.cum[i], 1e-9)
        return tuple(x + (y - x) * f for x, y in zip(a, b))

    def grade(self, d):
        a, b = max(d - 20, 0), min(d + 20, self.length)
        return (self.at(b)[2] - self.at(a)[2]) / max(b - a, 1)


# Per activity: speed on the flat (m/s), how much of the heart's range that
# takes, how strongly a climb slows, metres between stops, longest stop (s).
MOVES = {
    "running": dict(speed=2.85, effort=0.70, climb=3.2, stop_m=1900, stop_s=38),
    "cycling": dict(speed=6.4, effort=0.52, climb=9.0, stop_m=1300, stop_s=55),
    "walking": dict(speed=1.38, effort=0.25, climb=2.2, stop_m=650, stop_s=70),
    "hiking": dict(speed=1.16, effort=0.40, climb=3.0, stop_m=900, stop_s=150),
}


def move(rng, activity, path, rest_hr, pace=1.0, repeats=None):
    """One outdoor workout, second by second."""
    m = MOVES[activity]
    slow, quick = Drift(rng, 0.035, 90), Drift(rng, 0.022, 7)
    heart_noise = Drift(rng, 2.2, 28)
    east, north = Drift(rng, 2.4, 45), Drift(rng, 2.4, 45)
    baro = Drift(rng, 0.8, 400)
    d = speed = 0.0
    hr = rest_hr + rng.uniform(16, 34)
    warm = 0.0
    next_stop = rng.expovariate(1 / m["stop_m"]) + 150
    halt = 0
    out = []
    t = 0
    while d < path.length - 1 and t < 6 * 3600:
        grade = max(-0.25, min(0.25, path.grade(d)))
        target = m["speed"] * pace / (1 + m["climb"] * grade) if grade > 0 else \
            m["speed"] * pace * (1 - min(0.16 if activity != "cycling" else 0.45, -grade * m["climb"] * 0.55))**-1
        hard = 1.0
        if repeats:  # warm up, then fast and easy parts by distance
            fast, easy, first, last = repeats
            into = d - first
            if 0 <= into and d < last:
                hard = 1.24 if into % (fast + easy) < fast else 0.80
        target *= hard * (1 - 0.045 * d / path.length) * (1 + slow.next() + quick.next())
        if t < 25:
            target *= 0.75 + 0.012 * t
        if halt:
            halt -= 1
            target = 0.0
        elif d > next_stop:
            halt = int(rng.triangular(4, m["stop_s"], 10))
            next_stop = d + rng.expovariate(1 / m["stop_m"]) + 120
        speed += (target - speed) * (0.55 if target < speed else 0.30)
        d += speed
        cost = speed * (1 + (7.5 if activity == "cycling" else 4.2) * max(grade, -0.05)) / m["speed"]
        if activity == "cycling":
            cost = 0.35 * cost + 0.65 * cost ** 1.6 if cost > 0 else 0
        warm += (min(1.0, cost) - warm) / 420  # the slow part of the climb to a steady rate
        drift = 0.075 * (1 - math.exp(-t / 2400))
        demand = m["effort"] * cost * (0.88 + 0.12 * warm) + drift * (1 if cost > 0.3 else 0.5)
        want = rest_hr + 12 + (MAX_HR - rest_hr - 12) * min(0.97, max(0.0, demand))
        hr += (want - hr) / (34 if want > hr else 48)
        lat, lon, alt = path.at(d)
        watts = None
        if activity == "running":
            watts = MASS * speed * (1.02 + 3.4 * grade) * (1 + rng.gauss(0, 0.018))
        out.append((t, lat + north.next() / M_LAT, lon + east.next() / path.m_lon, alt + baro.next(), speed,
                    min(MAX_HR, hr + heart_noise.next()), d, watts))
        t += 1
    return out


def lift(rng, minutes, rest_hr):
    """Strength training: sets push the heart up, pauses let it fall."""
    hr, out, noise = rest_hr + 22, [], Drift(rng, 2.0, 20)
    left, working, peak = 200, False, 100
    for t in range(int(minutes * 60)):
        left -= 1
        if left <= 0:
            working = not working
            left = rng.randint(28, 65) if working else int(rng.triangular(45, 210, 85))
            peak = rng.triangular(108, 158, 128)
        want = peak if working else rest_hr + 28
        hr += (want - hr) / (24 if want > hr else 55)
        out.append((t, None, None, None, 0.0, hr + noise.next(), 0.0, None))
    return out


def sensor_times(rng, seconds):
    """When a watch reads the heart in a workout: every five seconds or so, with gaps."""
    t, out = rng.uniform(2, 9), []
    while t < seconds:
        out.append(t)
        t += rng.choice((3, 4, 5, 5, 5, 6, 6, 7, 8)) + (rng.uniform(10, 40) if rng.random() < 0.006 else 0)
    return out


# ── a night ─────────────────────────────────────────────────────────────────


def night(rng, minutes, restless):
    """[stage, minutes] from falling asleep to getting up, in the watch's half minutes."""
    out, left, cycle = [], round(minutes * 2) / 2, 0

    def add(stage, length):
        nonlocal left
        length = min(round(length * 2) / 2, left)
        if length >= 0.5:
            if out and out[-1][0] == stage:
                out[-1][1] += length
            else:
                out.append([stage, length])
            left -= length

    add(CORE, rng.uniform(8, 32))
    while left > 4:
        deep = max(0.0, rng.gauss((27, 15, 5, 1, 0, 0)[min(cycle, 5)], 7))
        while deep > 2:
            part = min(deep, rng.uniform(4, 19))
            add(DEEP, part)
            deep -= part
            if rng.random() < 0.12:
                add(AWAKE, rng.uniform(0.5, 4))
            add(CORE, rng.triangular(4, 26, 9))
        add(CORE, max(6, rng.gauss((22, 34, 42, 40, 34, 30)[min(cycle, 5)], 12)))
        if rng.random() < 0.40 + 0.3 * restless:
            add(AWAKE, rng.expovariate(1 / (3.4 + 14 * restless)) + 0.5)
            add(CORE, rng.uniform(3, 16))
        add(REM, max(3, rng.gauss((9, 21, 28, 30, 27, 22)[min(cycle, 5)], 7)))
        if cycle > 1 and rng.random() < 0.55:
            add(AWAKE if rng.random() < 0.6 else CORE, rng.uniform(1, 6))
            add(REM, rng.uniform(3, 11))
        cycle += 1
    if out[-1][0] == AWAKE:
        out.pop()
    return out


# ── half a year ─────────────────────────────────────────────────────────────


def plan(rng, day, weekday, ill, away):
    """What the person does that day: (kind, route, hour, how)."""
    week, todo = day // 7, []
    if ill or rng.random() < 0.10:
        return [("walk", "public-garden", 15.5, {})] if rng.random() < 0.25 else []
    ride_to_work = weekday in (1, 2, 3) and not away and rng.random() < 0.62
    if ride_to_work:
        todo += [("ride", "commute-out", rng.gauss(8.3, 0.2), {}), ("ride", "commute-out", rng.gauss(17.6, 0.35), {"reverse": True})]
    if weekday == 1:
        todo.append(("run", rng.choice(("river-loop", "river-loop", "brookline-hills")), rng.gauss(18.6, 0.3), {}))
    elif weekday == 3 and rng.random() < 0.85:
        fast = week % 4 == 2
        todo.append(("run", "river-long" if fast else "jamaica-pond", rng.gauss(18.7, 0.3), {"repeats": fast}))
    elif weekday == 5 and week % 4 != 3:
        todo.append(("run", ("river-long", "jamaica-pond", "river-far")[week % 4], rng.gauss(9.3, 0.5), {"pace": 0.95}))
    elif weekday == 5:
        todo.append(("hike", "blue-hills", rng.gauss(10.6, 0.5), {}))
    elif weekday == 6:
        todo.append(("ride", rng.choice(("minuteman", "newton-hills")), rng.gauss(10.4, 0.7), {}) if rng.random() < 0.6
                    else ("walk", rng.choice(("arboretum", "public-garden")), rng.gauss(14.2, 0.9), {}))
    if weekday in (0, 4) and rng.random() < 0.7:
        todo.append(("lift", None, rng.gauss(18.1, 0.4), {}))
    if weekday in (2, 4) and rng.random() < 0.35:
        todo.append(("walk", "public-garden", rng.gauss(12.4, 0.2), {}))
    return [t for t in todo if rng.random() > 0.09]


KIND = {"run": "running", "ride": "cycling", "walk": "walking", "hike": "hiking", "lift": "functional_strength_training"}


def sample(days=182, seed=20):
    rng = random.Random(seed)
    quantity, category, workouts, rings = [], [], [], []

    def add(name, day, sec, dur, value, source=WATCH, md=None):
        day, sec = day + int(sec // 86400), sec % 86400
        if 0 <= day < days and value is not None:
            quantity.append([Q + name, source, day, round(sec, 1), round(dur, 1), value, md])

    form, weight = Drift(rng, 1.0, 2.6), Drift(rng, 0.45, 25)
    ill_from = days * 5 // 8
    for day in range(-1, days):
        weekday = day % 7  # the pack starts on a Monday
        weekend = weekday >= 5
        ill = ill_from <= day < ill_from + 4
        strain = form.next() + (2.6 if ill else 0)
        shape = day / 182  # half a year of training
        rest_hr = 55.5 - 3.0 * shape + 2.3 * strain
        exertion = [0.0] * 1440  # the heart's extra beats, minute by minute
        steps, kcal, meters = [0.0] * 1440, [0.0] * 1440, [0.0] * 1440
        busy = [False] * 1440
        fine = []  # (second of day, heart rate) within workouts

        # The night into this day, from the evening before.
        late = rng.gauss(0, 38) + (45 if weekend else 0)
        asleep = (22.9 * 60 + late - 1440) if not ill else (21.6 * 60 - 1440)
        length = min(max(rng.gauss(492, 38) - 0.45 * late + (35 if ill else 0), 330), 620)
        stages = night(rng, length, restless=1.0 if ill or rng.random() < 0.09 else 0.0)
        up = asleep + sum(m for _, m in stages)
        worn = rng.random() > 0.03
        t = asleep * 60 + rng.uniform(0, 59)
        stage_at = []
        end = t + sum(m for _, m in stages) * 60
        for stage, minutes in stages:
            stage_at.append((t, stage))
            if worn:
                d, s = day + int(t // 86400), t % 86400
                if 0 <= d < days:
                    category.append([C + "SleepAnalysis", WATCH, d, round(s, 1), round(minutes * 60, 1), stage, round(end - t, 1)])
            t += minutes * 60
        starts = [a for a, _ in stage_at]

        # Workouts.
        for kind, route, hour, how in sorted(plan(rng, day, weekday, ill, day // 7 % 9 == 8), key=lambda w: w[2]):
            begin = max(hour * 3600, (up + 40) * 60) + rng.uniform(0, 59)
            if day < 0 or begin > 20.5 * 3600:
                continue
            activity = KIND[kind]
            if kind == "lift":
                track = lift(rng, rng.uniform(32, 52), rest_hr)
            else:
                loop = route in ("river-loop", "river-long", "brookline-hills", "jamaica-pond")
                path = Path_(route, 0.0, how.get("reverse", loop and rng.random() < 0.4))
                pace = how.get("pace", 1.0) * rng.gauss(1.0 + 0.05 * shape - 0.012 * strain, 0.02)
                repeats = (800, 400, 1900, 8000) if how.get("repeats") else None
                track = move(rng, activity, path, rest_hr, pace, repeats)
            span = len(track)
            first, last = int(begin // 60), int((begin + span) // 60)
            if last >= 1430 or any(busy[max(0, first - 5):last + 6]):
                continue
            workouts.append(workout(rng, activity, day, begin, track, rest_hr))
            w = workouts[-1]
            for s in w["series"][Q + "HeartRate"]:
                fine.append((begin + s[0], s[1]))
            for m in range(first, last + 1):
                busy[m] = True
                part = track[max(0, int(m * 60 - begin)):max(0, int(m * 60 - begin)) + 60]
                if part:
                    share = len(part) / span
                    kcal[m] += w["energy"] * share
                    if activity in ("running", "walking", "hiking"):
                        run = part[-1][6] - part[0][6]
                        meters[m] += run
                        steps[m] += run / (0.98 if activity == "running" else 0.72) * rng.gauss(1, 0.02)
                    elif activity == "cycling":
                        add("DistanceCycling", day, m * 60, 60, round(part[-1][6] - part[0][6], 2) or None)
            for m in range(last + 1, min(1440, last + 100)):  # hours to come down
                exertion[m] += 24 * math.exp(-(m - last) / 32)
            if activity == "running":
                add("VO2Max", day, begin + span + 60, 0, round(43.6 + 2.6 * shape - 0.3 * strain + rng.gauss(0, 0.25), 1))
                add("HeartRateRecoveryOneMinute", day, begin + span, 60, round(rng.gauss(30 + 3 * shape, 4.5)))
                for name, base, sd, digits in (("RunningStrideLength", 0.98, 0.05, 2), ("RunningGroundContactTime", 262, 7, 0),
                                               ("RunningVerticalOscillation", 8.7, 0.4, 1)):
                    wobble = Drift(rng, sd, 180, 30)
                    for s in range(30, span, 30):
                        if track[s][4] > 1.8:
                            v = base * (track[s][4] / 2.85 if digits == 2 else 1) + wobble.next()
                            add(name, day, begin + s, 0, round(v, digits) if digits else round(v))

        # Everything else on foot: many short errands and a few longer walks.
        m = int(max(up + 3, 0))
        appetite = rng.lognormvariate(0, 0.33) * (0.35 if ill else 1.0) * (1.15 if weekend else 1.0)
        while 0 <= m < min(1435, 1375 + int(late / 2)):
            hour = m / 60
            lively = 1.5 if 7.5 < hour < 9.2 or 12 < hour < 13.3 or 17 < hour < 19 else 0.8 if hour < 21 else 0.35
            m += max(1, int(rng.expovariate(lively * appetite / 21)))
            walk = max(1, int(rng.lognormvariate(0.45, 0.95)))
            cadence = rng.triangular(18, 112, 48) if walk < 5 else rng.gauss(102, 7)
            for k in range(m, min(m + walk, 1439)):
                if busy[k]:
                    continue
                n = max(4, cadence * rng.gauss(1, 0.12))
                steps[k] += n
                meters[k] += n * 0.70
                kcal[k] += n * 0.041
                exertion[k] += 6 + n * 0.21
            if walk >= 6 and not any(busy[m:m + walk]) and day >= 0:
                add("WalkingSpeed", day, m * 60 + 40, 60, round(rng.gauss(1.31, 0.07), 2), PHONE)
                add("WalkingStepLength", day, m * 60 + 40, 60, round(rng.gauss(0.71, 0.025), 2), PHONE)
                add("WalkingAsymmetryPercentage", day, m * 60 + 40, 60, round(min(0.12, rng.expovariate(1 / 0.014)), 3), PHONE)
                add("WalkingDoubleSupportPercentage", day, m * 60 + 40, 60, round(rng.gauss(0.281, 0.009), 3), PHONE)
            m += walk

        # The heart, outside workouts.
        mood, beat = Drift(rng, 4.2, 38, 1), rest_hr
        level = []
        for k in range(1440):
            t = k * 60
            if t < end:
                i = bisect.bisect_right(starts, t) - 1
                stage = stage_at[i][1] if i >= 0 else CORE
                through = max(0.0, min(1.0, (t - starts[0]) / (end - starts[0])))
                want = rest_hr - 3.5 + 5 * (0.62 - through) ** 2 * 4 + {CORE: 0, DEEP: -1.0, REM: 2.6, AWAKE: 9}[stage]
                wobble = {CORE: 0.45, DEEP: 0.2, REM: 0.75, AWAKE: 1}[stage]
            else:
                want = rest_hr + 9 + 3 * math.exp(-((k / 60 - 13.6) / 2.2) ** 2) + exertion[k]
                wobble = 1.0
            beat += (want - beat) / (1.6 if want > beat else 3.2)
            level.append(beat + wobble * mood.next())
        if day >= 0:
            t = rng.uniform(20, 280)
            while t < 86400:
                k = int(t // 60)
                if (worn or t > end) and not busy[k]:
                    moving = steps[k] > 40
                    add("HeartRate", day, t, 0, max(41, round(level[k] + rng.gauss(0, 2.1))), md={"HKMetadataKeyHeartRateMotionContext": 2 if moving else 1})
                t += max(8, rng.gauss(272, 58)) if rng.random() < 0.93 else rng.uniform(300, 1500)
            for s, v in fine:
                add("HeartRate", day, s, 0, v, md={"HKMetadataKeyHeartRateMotionContext": 2})
            daily(rng, add, category, day, days, dict(
                rest=rest_hr, strain=strain, shape=shape, up=up, asleep=asleep, end=end, worn=worn, busy=busy,
                steps=steps, kcal=kcal, meters=meters, weekend=weekend, weight=weight, ill=ill, starts=starts))
            rings.append([day, 520 if day < days // 2 else 560, 30, 12])

    quantity.sort(key=lambda r: (r[2], r[3], r[0]))
    category.sort(key=lambda r: (r[2], r[3], r[0]))
    types = sorted({r[0] for r in quantity} | {r[0] for r in category})
    index = {t: i for i, t in enumerate(types)}
    for r in quantity + category:
        r[0] = index[r[0]]
    return {
        "recordedData": False, "invented": True, "format": "puls-demo-pack", "version": 1,
        "packID": str(uuid.uuid5(uuid.NAMESPACE_URL, f"pulshealth-sample/{seed}/{days}")),
        "days": days, "weekday0": 0,
        "profile": {"name": "Demo", "email": None, "dateOfBirth": 631152000000, "biologicalSex": "male"},
        "types": types, "units": {t: CATALOG_UNITS[t] for t in types if CATALOG_UNITS.get(t)},
        "sources": ["Apple Watch", "iPhone"], "aggregates": AGGREGATES,
        "quantity": quantity, "category": category, "workouts": workouts, "rings": rings,
    }


def daily(rng, add, category, day, days, x):
    """Sums, rings and the readings a watch takes by itself."""
    steps, kcal, meters, busy, up = x["steps"], x["kcal"], x["meters"], x["busy"], x["up"]
    bed = 1440 if day + 1 >= days else 1385
    outside = rng.lognormvariate(0, 0.5) * (1.5 if x["weekend"] else 0.8)
    for k in range(0, 1440, 15):
        n = sum(steps[k:k + 15])
        awake = k > up
        if n >= 1:
            add("StepCount", day, k * 60, 900, round(n), WATCH if x["worn"] or awake else PHONE)
            add("DistanceWalkingRunning", day, k * 60, 900, round(sum(meters[k:k + 15]), 1))
        burned = sum(kcal[k:k + 15]) + (rng.uniform(0.8, 5.0) if awake and k < bed else 0)
        if burned > 0.3:
            add("ActiveEnergyBurned", day, k * 60, 900, round(burned, 2))
        brisk = sum(1 for m in range(k, k + 15) if busy[m] or steps[m] > 108)
        if brisk:
            add("AppleExerciseTime", day, k * 60, 900, brisk)
        stood = sum(1 for m in range(k, k + 15) if steps[m] > 5)
        if stood:
            add("AppleStandTime", day, k * 60, 900, stood)
        light = sum(1 for m in range(k, k + 15) if (busy[m] or steps[m] > 90) and 420 < m < 1080)
        if light and rng.random() < 0.8:
            add("TimeInDaylight", day, k * 60, 900, min(15, round(light * min(1, outside)) or 1))
        if n > 250 and rng.random() < 0.28:
            add("FlightsClimbed", day, k * 60, 900, rng.choice((1, 1, 1, 2, 2, 3, 4)))
        if awake or n:
            add("PhysicalEffort", day, k * 60 + rng.uniform(0, 600), 0, round(1.2 + burned / 15 * 60 / MASS * rng.gauss(1, 0.06), 1))
    for h in range(24):
        add("BasalEnergyBurned", day, h * 3600, 3600, round(rng.gauss(66 if h * 60 < up else 75, 1.6), 2))
        if up < h * 60 + 50 < bed + 50:
            category.append([C + "AppleStandHour", WATCH, day, h * 3600.0, 3600.0,
                             0 if any(s > 12 for s in steps[h * 60:h * 60 + 60]) else 1])
    add("RestingHeartRate", day, max(up, 5) * 60 + 1800, 0, round(x["rest"] + rng.gauss(0, 0.7)))
    add("WalkingHeartRateAverage", day, 21 * 3600.0, 0, round(x["rest"] + 41 + rng.gauss(0, 3)))
    middle = 58 * math.exp(-0.105 * x["strain"] + 0.08 * x["shape"])
    t = max(x["starts"][0], 0) + rng.uniform(300, 5000)
    while t < 23 * 3600:
        resting = t < x["end"]
        if not busy[int(t // 60)] and (x["worn"] or not resting):
            add("HeartRateVariabilitySDNN", day, t, 60, round(middle * (1.12 if resting else 0.86) * rng.lognormvariate(0, 0.27), 1))
        t += rng.uniform(5400, 15000)
    if x["worn"]:
        breath = 14.4 + 0.45 * x["strain"]
        slow = Drift(rng, 0.5, 5400, 700)
        t = max(x["starts"][0] + 500, 0)
        while t < x["end"] - 300:
            add("RespiratoryRate", day, t, 0, round(round((breath + slow.next() + rng.gauss(0, 0.55)) * 2) / 2, 1))
            if rng.random() < 0.55:
                add("OxygenSaturation", day, t + 200, 15, min(1.0, round(rng.gauss(0.966, 0.012), 2)))
            t += rng.uniform(500, 900)
    if rng.random() < (0.72 if day % 40 > 8 else 0.15):  # the scale is forgotten for a while
        kg = MASS + 0.9 - 1.9 * x["shape"] + x["weight"].next() + rng.gauss(0, 0.28)
        add("BodyMass", day, (up + 14) * 60 + rng.uniform(0, 600), 0, round(kg, 1), PHONE)


def workout(rng, activity, day, begin, track, rest_hr):
    span = len(track)
    hr = [[round(t, 1), round(track[int(t)][5])] for t in sensor_times(rng, span)]
    rates = [v for _, v in hr]
    distance = track[-1][6]
    mean = sum(rates) / len(rates)
    per_minute = {"running": distance / span * 60 * MASS * 0.00100, "cycling": 0.082 * max(20, mean - rest_hr) ,
                  "walking": 4.3, "hiking": 6.2}.get(activity, 5.1)
    energy = per_minute * span / 60 * rng.gauss(1, 0.03)
    parts = [r[4] for r in track[::10]]
    detail = {
        Q + "HeartRate": {"min": min(rates), "avg": round(mean, 1), "max": max(rates)},
        Q + "ActiveEnergyBurned": {"sum": round(energy, 1)},
    }
    series = {Q + "HeartRate": hr, Q + "ActiveEnergyBurned": []}
    scale = energy / max(1, sum(max(1, r[5] - rest_hr) for r in track[::30]))
    for s in range(0, span, 30):
        series[Q + "ActiveEnergyBurned"].append([s, round(max(1, track[s][5] - rest_hr) * scale, 2)])
    w = {"activityType": activity, "day": day, "sec": round(begin, 1), "span": span, "duration": span,
         "energy": round(energy, 1), "metadata": {"HKIndoorWorkout": activity == "functional_strength_training"}}
    if distance:
        kind = Q + ("DistanceCycling" if activity == "cycling" else "DistanceWalkingRunning")
        w["distance"] = round(distance, 1)
        detail[kind] = {"sum": round(distance, 1)}
        series[kind] = [[s, round(track[min(s + 10, span - 1)][6] - track[s][6], 2)] for s in range(0, span - 1, 10)]
        # A lap each kilometre (five on a bicycle), as the watch marks them.
        lap, laps, since = 5000 if activity == "cycling" else 1000, [], 0
        for t, *_rest, d, _w in track:
            if d >= lap * (len(laps) + 1):
                laps.append(["segment", since, t])
                since = t
        w["events"] = laps
        w["route"] = route(track)
    if activity == "running":
        series[Q + "RunningSpeed"] = [[s, round(sum(r[4] for r in track[max(0, s - 2):s + 3]) / len(track[max(0, s - 2):s + 3]), 2)] for s in range(4, span, 5)]
        series[Q + "RunningPower"] = [[s, round(sum(r[7] for r in track[max(0, s - 2):s + 3]) / len(track[max(0, s - 2):s + 3]))] for s in range(4, span, 5)]
        watts = [v for _, v in series[Q + "RunningPower"]]
        detail[Q + "RunningPower"] = {"min": min(watts), "avg": round(sum(watts) / len(watts), 1), "max": max(watts)}
        detail[Q + "RunningSpeed"] = {"min": round(min(parts), 2), "avg": round(distance / span, 2), "max": round(max(parts), 2)}
        detail[Q + "StepCount"] = {"sum": round(distance / 0.98)}
    w["statsDetail"], w["series"] = detail, series
    return w


def route(track, step=3):
    out = []
    for i in range(0, len(track), step):
        t, lat, lon, alt, speed = track[i][:5]
        a, b = track[max(0, i - 3)], track[min(len(track) - 1, i + 3)]
        course = math.degrees(math.atan2((b[2] - a[2]) * math.cos(math.radians(lat)), b[1] - a[1])) % 360
        out.append([t, round(lat, 6), round(lon, 6), round(alt, 1), round(speed, 2), round(course, 1) if speed > 0.5 else None])
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", required=True, help="where to write the pack (.json.gz)")
    ap.add_argument("--days", type=int, default=182, help="whole weeks, so that weekdays line up when it loops (default 182)")
    ap.add_argument("--seed", type=int, default=20, help="another number is another half year")
    args = ap.parse_args()
    if args.days < 7 or args.days % 7:
        ap.error("--days must be a multiple of 7")
    pack = sample(args.days, args.seed)
    with open(args.out, "wb") as raw, gzip.GzipFile(fileobj=raw, mode="wb", mtime=0) as f:
        f.write(json.dumps(pack, separators=(",", ":")).encode())
    print(f"sample: {len(pack['quantity'])} readings, {len(pack['category'])} sleep stages and stand hours, "
          f"{len(pack['workouts'])} workouts, {sum('route' in w for w in pack['workouts'])} with a route")


if __name__ == "__main__":
    main()
