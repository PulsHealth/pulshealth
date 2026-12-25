#!/usr/bin/env python3
"""Turn a pack into Health Connect records, for the Android side of PulsHealth.

  records.py --pack sample.json.gz --days 28 --out sample-records.ndjson.gz
  records.py --pack sample.json.gz --days 28 --batches DIR
  records.py --pack sample.json.gz --days 28 --url http://127.0.0.1:8080 --token-file token

`--out` writes one file for an app that adds the records to Health Connect. Its
first line is {"sample":{"midnight":…,"zone":…}}; every other line is a record,
route or total as POST /v1/records takes them. `midnight` is the start of the
last day. To make the data end today, add (the phone's own midnight today −
`midnight`) to every time, use the phone's own UTC offset, and skip what has
not ended yet.

`--batches` and `--url` write or send whole uploads that end now.

What no watch measures (weight, blood pressure, meals, water) is invented here
or in sample.py. Cycle tracking, sexual activity, mood, medication and medical
records are never in it.

Python 3.9+, standard library only.
"""

from __future__ import annotations

import argparse
import datetime as dt
import gzip
import json
import os
import random
import sys
import urllib.error
import urllib.request
import uuid
from collections import defaultdict

import load
from build_pack import C, Q

APP = "com.example.watch"
WATCH = {"type": "watch", "manufacturer": "Example", "model": "Watch 1"}
PHONE = {"type": "phone", "manufacturer": "Example", "model": "Phone 1"}
SCALE = {"type": "scale", "manufacturer": "Example", "model": "Scale 1"}
STAGES = {2: "awake", 3: "light", 4: "deep", 5: "rem"}
EXERCISE = {"running": "running", "cycling": "biking", "walking": "walking", "hiking": "hiking",
            "functional_strength_training": "strength_training"}
TITLES = {"running": "Run", "cycling": "Ride", "walking": "Walk", "hiking": "Hike", "functional_strength_training": "Strength"}

# Apple type -> record type, field, factor. One record per reading or interval.
SIMPLE = {
    Q + "StepCount": ("StepsRecord", "count", 1),
    Q + "FlightsClimbed": ("FloorsClimbedRecord", "floors", 1),
    Q + "ActiveEnergyBurned": ("ActiveCaloriesBurnedRecord", "energy", 1),
    Q + "RestingHeartRate": ("RestingHeartRateRecord", "beatsPerMinute", 1),
    Q + "HeartRateVariabilitySDNN": ("HeartRateVariabilityRmssdRecord", "heartRateVariabilityMillis", 0.82),
    Q + "OxygenSaturation": ("OxygenSaturationRecord", "percentage", 100),
    Q + "RespiratoryRate": ("RespiratoryRateRecord", "rate", 1),
    Q + "VO2Max": ("Vo2MaxRecord", "vo2MillilitersPerMinuteKilogram", 1),
    Q + "BodyMass": ("WeightRecord", "weight", 1),
}
INSTANT = {"RestingHeartRateRecord", "HeartRateVariabilityRmssdRecord", "OxygenSaturationRecord",
           "RespiratoryRateRecord", "Vo2MaxRecord", "WeightRecord"}
WHOLE = {"count", "beatsPerMinute"}
TOTALS = {"StepsRecord": "count", "DistanceRecord": "distance", "FloorsClimbedRecord": "floors",
          "ActiveCaloriesBurnedRecord": "energy", "TotalCaloriesBurnedRecord": "energy"}

# kind, hour, what, kcal, carbohydrate, protein, fat, fiber, sugar (g), sodium (mg)
MEALS = [
    ("breakfast", 7.7, ("Oatmeal with berries", "Eggs and toast", "Yogurt and granola"), 430, 58, 18, 14, 8, 17, 380),
    ("lunch", 12.7, ("Chicken salad", "Lentil soup and bread", "Burrito bowl"), 640, 71, 34, 23, 11, 9, 980),
    ("snack", 16.1, ("Banana and almonds", "Apple", "Protein bar"), 210, 27, 7, 9, 4, 15, 90),
    ("dinner", 19.9, ("Salmon, rice and greens", "Pasta with tomato sauce", "Tofu stir-fry"), 790, 86, 41, 29, 10, 12, 1080),
]


def convert(pack: dict, tl: load.Timeline, start_ms: float, now_ms: float):
    """Records, routes and totals for what happened between two instants."""
    samples, routes, series, _, _ = load.build(pack, tl, start_ms, now_ms)
    records, totals = [], defaultdict(float)
    ns = uuid.uuid5(uuid.UUID(pack["packID"]), "health-connect")
    last_ms = max((s["end"] for s in samples), default=now_ms)

    def record(kind, start, end, readings, device=WATCH, method="automatic", detail=None, key=None):
        start, end = round(start), round(end)
        offset = round(dt.datetime.fromtimestamp(start / 1000, tl.tz).utcoffset().total_seconds())
        after = round(dt.datetime.fromtimestamp(end / 1000, tl.tz).utcoffset().total_seconds())
        line = {"id": str(uuid.uuid5(ns, key or f"{kind}/{start}")), "type": kind, "start": start, "end": end,
                "startOffset": offset, "endOffset": after, "modified": end + 60_000, "app": APP, "device": device,
                "method": method, "readings": readings}
        if detail:
            line["detail"] = detail
        records.append({"record": line})
        if kind in TOTALS:
            totals[(kind, dt.datetime.fromtimestamp(start / 1000, tl.tz).date().isoformat())] += readings[0][3]
        return line["id"]

    beats, distance, nights = [], [], []
    for s in samples:
        kind, start, end = s["type"], s["start"], s["end"]
        if kind in SIMPLE:
            name, field, factor = SIMPLE[kind]
            value = s["value"] * factor
            value = round(value) if field in WHOLE else round(value, 2)
            if name in INSTANT:
                end = start
            device = SCALE if name == "WeightRecord" else WATCH if s["sourceName"] == "Apple Watch" else PHONE
            record(name, start, end, [[field, round(start), round(end), value]], device)
        elif kind == Q + "HeartRate":
            beats.append((round(start), s["value"]))
        elif kind in (Q + "DistanceWalkingRunning", Q + "DistanceCycling"):
            distance.append((kind, start, end, s["value"]))
        elif kind == C + "SleepAnalysis":
            if not nights or start - nights[-1][-1][1] > 3 * 3_600_000:
                nights.append([])
            nights[-1].append((round(start), round(end), STAGES[s["category"]]))
        elif s["kind"] == "workout":
            w = s["workout"]
            detail = {"exerciseType": EXERCISE[w["activityType"]], "title": TITLES[w["activityType"]]}
            lap = 5000.0 if w["activityType"] == "cycling" else 1000.0
            if w.get("events"):
                detail["laps"] = [{"start": round(e["start"]), "end": round(e["end"]), "lengthMeters": lap} for e in w["events"]]
            record("ExerciseSessionRecord", start, end, [], method="active", detail=detail, key=s["uuid"])

    for kind, start, end, value in distance:
        record("DistanceRecord", start, end, [["distance", round(start), round(end), value]], key=f"{kind}/{start}")

    beats = sorted(dict(beats).items())
    hours = defaultdict(list)
    for t, v in beats:
        hours[t // 3_600_000].append((t, v))
    for group in hours.values():
        record("HeartRateRecord", group[0][0], group[-1][0] + 1, [["beatsPerMinute", t, t, v] for t, v in group])

    for stages in nights:
        # The hour that clocks skip in spring lands on the one after it, and
        # Health Connect refuses a night with overlapping stages: each ends
        # where the next begins.
        stages.sort()
        ends = [min(a[1], b[0]) for a, b in zip(stages, stages[1:])] + [max(end for _, end, _ in stages)]
        stages = [(a, end, name) for (a, _, name), end in zip(stages, ends) if end > a]
        record("SleepSessionRecord", stages[0][0], stages[-1][1], [["stage", a, b, name] for a, b, name in stages])

    # Speed and power of each run, one record per workout.
    streams = defaultdict(list)
    for line in series:
        body = line["series"]
        name = {Q + "RunningSpeed": ("SpeedRecord", "speed"), Q + "RunningPower": ("PowerRecord", "power")}.get(body["type"])
        if name:
            streams[(body["workoutUUID"], *name)] += [[name[1], round(p["t"]), round(p["t"]), p["value"]] for p in body["points"]]
    for (workout, kind, _field), readings in streams.items():
        record(kind, readings[0][1], readings[-1][1] + 1, readings, key=f"{workout}/{kind}")

    # Once a day, or typed in by hand.
    day = dt.datetime.fromtimestamp(start_ms / 1000, tl.tz).date()
    while tl.midnight_ms(day) <= now_ms:
        rng = random.Random(f"{pack['packID']}/{day}")
        at = lambda hour, spread=0.4: tl.instant_ms(day, max(0, rng.gauss(hour, spread)) * 3600)
        by_hand = []
        t = at(7.4)
        by_hand.append((t, t, "BasalMetabolicRateRecord", [["basalMetabolicRate", 1702]], SCALE, None))
        if rng.random() < 0.5:
            by_hand.append((t, t, "BodyFatRecord", [["percentage", round(rng.gauss(17.6, 0.4), 1)]], SCALE, None))
        if rng.random() < 0.3:
            upper = round(rng.gauss(118, 6))
            by_hand.append((t, t, "BloodPressureRecord", [["systolic", upper], ["diastolic", round(upper * 0.63 + rng.gauss(0, 3))]],
                            None, {"bodyPosition": "sitting_down", "measurementLocation": "left_upper_arm"}))
        for hour in (8.1, 10.4, 13.0, 15.5, 19.8):
            if rng.random() < 0.8:
                t = at(hour)
                by_hand.append((t, t + 60_000, "HydrationRecord", [["volume", rng.choice((250, 250, 330, 500))]], PHONE, None))
        for meal, hour, names, *amounts in MEALS:
            if rng.random() < (0.55 if meal == "snack" else 0.9):
                t, size = at(hour), rng.gauss(1, 0.16)
                fields = ("energy", "totalCarbohydrate", "protein", "totalFat", "dietaryFiber", "sugar", "sodium")
                by_hand.append((t, t + 900_000, "NutritionRecord", [[f, round(a * size * rng.gauss(1, 0.08), 1)] for f, a in zip(fields, amounts)],
                                PHONE, {"mealType": meal, "name": rng.choice(names)}))
        for start, end, kind, values, device, detail in by_hand:
            if start_ms <= start and end <= min(now_ms, last_ms + 86_400_000):
                record(kind, start, end, [[f, round(start), round(end), v] for f, v in values],
                       device or {"type": "unknown"}, "automatic" if device is SCALE else "manual", detail)
        for hour in range(24):
            start, end = tl.instant_ms(day, hour * 3600), tl.instant_ms(day, hour * 3600) + 3_600_000
            if start >= start_ms and end <= now_ms:
                burned = 71 + sum(s["value"] for s in energy_in(samples, start, end))
                record("TotalCaloriesBurnedRecord", start, end, [["energy", round(start), round(end), round(burned, 1)]])
        day += dt.timedelta(days=1)

    paths = defaultdict(list)
    for line in routes:
        body = line["route"]
        paths[body["workoutUUID"]] += [[round(p["t"]), p["lat"], p["lon"], p["alt"], p["hAcc"], p["vAcc"]] for p in body["points"]]
    records.sort(key=lambda r: r["record"]["start"])
    return (records, [{"route": {"id": str(uuid.uuid5(ns, k)), "points": v}} for k, v in paths.items()],
            [{"total": {"type": k, "field": TOTALS[k], "date": d, "value": round(v, 1)}} for (k, d), v in sorted(totals.items())])


def energy_in(samples, start, end, cache={}):
    if cache.get("of") is not samples:
        cache.clear()
        cache["of"] = samples
        cache["hours"] = defaultdict(list)
        for s in samples:
            if s["type"] == Q + "ActiveEnergyBurned":
                cache["hours"][s["start"] // 3_600_000].append(s)
    return [s for s in cache["hours"][start // 3_600_000] if start <= s["start"] < end]


def uploads(records, routes, totals, zone):
    """Whole request bodies within the protocol's limits."""
    groups, size = [([], [])], 0
    for line in records:
        n = 1 + len(line["record"]["readings"])
        if groups[-1][0] and (size + n > 60_000 or len(groups[-1][0]) >= 8_000):
            groups.append(([], []))
            size = 0
        groups[-1][0].append(line)
        size += n
    size = 0
    for line in routes:  # after every record, so that each path finds its workout
        if not groups[-1][1] or size + len(line["route"]["points"]) > 60_000:
            groups.append(([], []))
            size = 0
        groups[-1][1].append(line)
        size += len(line["route"]["points"])
    for i, (rec, paths) in enumerate(groups):
        tot = totals if i == len(groups) - 1 else []
        header = {"recordsVersion": 1, "uploadID": str(uuid.uuid4()), "deviceID": "sample-data", "clientVersion": "sample 1",
                  "reason": "backfill", "timeZoneID": zone, "store": {"platform": "health_connect", "arrival": "phone"},
                  "recordCount": len(rec), "routeCount": len(paths), "totalCount": len(tot), "deletionCount": 0}
        yield text([header, *rec, *paths, *tot])


def text(lines) -> str:
    return "".join(json.dumps(line, separators=(",", ":"), ensure_ascii=False) + "\n" for line in lines)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--pack", required=True)
    ap.add_argument("--days", type=int, default=28, help="how many days, today included (default 28)")
    ap.add_argument("--zone", default="America/New_York")
    ap.add_argument("--now", help="pretend it is this ISO 8601 instant (testing)")
    to = ap.add_mutually_exclusive_group(required=True)
    to.add_argument("--out", help="one .ndjson.gz for an app that fills Health Connect")
    to.add_argument("--batches", metavar="DIR", help="write uploads to DIR")
    to.add_argument("--url", help="send uploads to this ingest address")
    ap.add_argument("--token-file")
    ap.add_argument("--user", help="the user the token belongs to, for the shared token")
    args = ap.parse_args()

    with gzip.open(args.pack, "rt", encoding="utf-8") as f:
        pack = json.load(f)
    if args.out:  # not tied to today's date: the same command writes the same file
        epoch = load.Timeline(pack, args.zone, None).epoch
        day = epoch + dt.timedelta(days=pack["days"] - 1)
        tl = load.Timeline(pack, args.zone, epoch)
        start = tl.midnight_ms(day - dt.timedelta(days=args.days - 1))
        end = tl.midnight_ms(day + dt.timedelta(days=1))
        records, routes, totals = convert(pack, tl, start, end)
        first = {"sample": {"midnight": tl.midnight_ms(day), "zone": args.zone, "days": args.days}}
        with open(args.out, "wb") as raw, gzip.GzipFile(fileobj=raw, mode="wb", mtime=0) as f:
            f.write(text([first, *records, *routes, *totals]).encode())
        print(f"records: {len(records)} records, {len(routes)} routes, {len(totals)} day totals")
        return

    tl = load.Timeline(pack, args.zone, None)
    now = dt.datetime.fromisoformat(args.now) if args.now else dt.datetime.now(dt.timezone.utc)
    start = tl.midnight_ms(now.astimezone(tl.tz).date() - dt.timedelta(days=args.days - 1))
    bodies = list(uploads(*convert(pack, tl, start, now.timestamp() * 1000), args.zone))
    if args.batches:
        os.makedirs(args.batches, exist_ok=True)
        for n, body in enumerate(bodies, 1):
            with open(os.path.join(args.batches, f"records-{n:03d}.ndjson"), "w", encoding="utf-8") as f:
                f.write(body)
        return
    token = os.environ.get("PULS_DEMO_TOKEN", "")
    if args.token_file:
        with open(args.token_file) as f:
            token = f.read().strip()
    for n, body in enumerate(bodies, 1):
        headers = {"Authorization": f"Bearer {token}", "Content-Type": "application/x-ndjson", "Content-Encoding": "gzip"}
        if args.user:
            headers["X-User-ID"] = args.user
        request = urllib.request.Request(args.url.rstrip("/") + "/v1/records", gzip.compress(body.encode()), headers)
        try:
            with urllib.request.urlopen(request, timeout=300) as answer:
                print(f"records: upload {n}/{len(bodies)}: {answer.read().decode().strip()[:300]}", file=sys.stderr)
        except urllib.error.HTTPError as e:
            load.die(f"upload {n}: HTTP {e.code}: {e.read().decode(errors='replace').strip()}")


if __name__ == "__main__":
    main()
