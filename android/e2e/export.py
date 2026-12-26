#!/usr/bin/env python3
"""Exports from the real app on an emulator and compares the files with what was
put into Health Connect.

    e2e/export.py --sample FILE [--pictures DIR] [--files DIR] [step …]

Needs both debug apps installed and no server. FILE is what
`scripts/demo-data/records.py --out` writes, best for months: `--days 112`.
"""

import argparse
import csv
import datetime
import io
import json
import pathlib
import re
import shutil
import subprocess
import threading
import time
import zoneinfo
from collections import Counter, defaultdict

import run
from run import APP, READ, ROOT, SEEDER, SLOW, adb, clear_app, find, lines, picture, screen, shell, show_screen, tap, wait_for

METRICS = json.loads((ROOT / "docs/protocol/metrics.json").read_text())
METRIC = {m["key"]: m for m in METRICS["metrics"]}
TYPES = METRICS["platforms"]["health_connect"]["types"]
WORKOUT = "ExerciseSessionRecord"
DAY = 86_400_000
FILES = f"/sdcard/Android/data/{SEEDER}/files"
WATCH = "com.pulshealth.seeder"

files = pathlib.Path("/tmp/exports")
sample: pathlib.Path
records: list[dict] = []
routes: set[str] = set()


def fail(what: str) -> None:
    raise SystemExit(what)


def permissions() -> list[str]:
    return sorted({TYPES[t]["permission"] for t in TYPES})


def fill() -> None:
    """Puts the sample into Health Connect, and keeps what must come out again."""
    manifest = (ROOT / "android/seeder/src/main/AndroidManifest.xml").read_text()
    names = re.findall(rf'"{re.escape(READ)}(\w+)"', manifest)
    run.grant(SEEDER, *(name for name in names if name != "WRITE_STEPS"))
    run.allow_in_health_connect()
    shell(f"mkdir -p {FILES}")
    adb("push", str(sample), f"{FILES}/sample.ndjson.gz")
    began = time.time()
    answer = run.seeded("sample", r"(\d+) records, shift (-?\d+), until (\d+)", 2_400)
    print(f"  filled in {time.time() - began:.0f} s")
    shift, until = int(answer.group(2)), int(answer.group(3))
    for line in lines(sample):
        if route := line.get("route"):
            routes.add(route["id"])
        elif (r := line.get("record")) and r["end"] + shift <= until:
            r["start"] += shift
            r["end"] += shift
            r["readings"] = [[f, s + shift, e + shift, v] for f, s, e, v in r["readings"]]
            records.append(r)
    clear_app()


def midnight(days_ago: int) -> int:
    zone = zoneinfo.ZoneInfo(shell("getprop persist.sys.timezone").strip() or "UTC")
    day = datetime.datetime.now(zone).date() - datetime.timedelta(days=days_ago)
    return int(datetime.datetime.combine(day, datetime.time(), zone).timestamp() * 1000)


def since(start: int) -> list[dict]:
    return [r for r in records if r["start"] >= start]


def number(value: float) -> float:
    return float(f"{value:.9g}")


def rows_of(records: list[dict]) -> Counter:
    """The rows samples.csv must have, by the protocol's names, units and states."""
    found = Counter()
    for r in records:
        for field, start, end, value in r["readings"]:
            how = TYPES[r["type"]]["fields"][field]
            metric = METRIC[how["metric"]]
            if metric["kind"] == "state":
                cells = (float(metric["values"][value]), value)
            else:
                cells = (number(value * how.get("scale", 1)), "")
            found[(metric["key"], start, end, *cells)] += 1
    return found


def table(folder: pathlib.Path, name: str) -> list[dict]:
    found = list(folder.glob(f"*-{name}.csv"))
    return list(csv.DictReader(io.StringIO(found[0].read_text()))) if found else []


def compare_samples(folder: pathlib.Path, wanted_records: list[dict]) -> None:
    wanted = rows_of([r for r in wanted_records if r["type"] != WORKOUT])
    got = Counter(
        (r["type"], int(r["start"]), int(r["end"]), number(float(r["value"])), r["label"]) for r in table(folder, "samples")
    )
    if wanted != got:
        fail(f"DIFFERENT samples: missing {list((wanted - got).items())[:5]}, unexpected {list((got - wanted).items())[:5]}")
    print(f"  the same {sum(got.values())} readings in Health Connect and the file")


def compare_workouts(folder: pathlib.Path, wanted: list[dict], maps: bool) -> None:
    rows = {int(r["start"]): r for r in table(folder, "workouts")}
    workouts = {r["start"]: r for r in wanted if r["type"] == WORKOUT}
    if set(rows) != set(workouts):
        fail(f"DIFFERENT workouts: {len(rows)} in the file, {len(workouts)} in Health Connect")
    distances = [r for r in records if r["type"] == "DistanceRecord"]
    for start, workout in workouts.items():
        inside = sum(
            d["readings"][0][3] for d in distances
            if min(d["end"], workout["end"]) - max(d["start"], start) >= 0.9 * (d["end"] - d["start"]) and d["end"] > d["start"]
        )
        got = float(rows[start]["distanceM"] or 0)
        if abs(got - inside) > 0.01 * max(1, inside):
            fail(f"DIFFERENT distance of the workout at {start}: {got} in the file, {inside} in Health Connect")
    if maps:
        points = Counter(r["workoutUUID"] for r in table(folder, "workout_routes"))
        with_map = sum(1 for w in workouts.values() if w["id"] in routes)
        if len(points) != with_map or sum(r["hasRoute"] == "true" for r in rows.values()) != with_map:
            fail(f"DIFFERENT maps: {len(points)} in the file, {with_map} in Health Connect")
        print(f"  {with_map} maps with {sum(points.values())} points")
    print(f"  the same {len(rows)} workouts, with their distances")


def compare_aggregates(folder: pathlib.Path) -> None:
    """Daily totals and averages, worked out again here from the records."""
    rows = table(folder, "aggregates")
    totals, slots = defaultdict(float), defaultdict(lambda: defaultdict(list))
    days = sorted({(int(r["bucketStart"]), int(r["bucketEnd"])) for r in rows if r["intervalUnit"] == "day"})
    day_of = {}
    for first, last in days:
        for hour in range(first // 900_000, last // 900_000):
            day_of[hour] = first
    for r in records:
        if r["type"] == "StepsRecord":
            totals[day_of.get(r["start"] // 900_000)] += r["readings"][0][3]
        elif r["type"] == "HeartRateRecord":
            for _, at, _, value in r["readings"]:
                slots[day_of.get(at // 900_000)][at // 300_000].append(value)
    checked = Counter()
    for r in rows:
        if r["intervalUnit"] != "day" or not r["value"]:
            continue
        day = int(r["bucketStart"])
        if r["type"] == "steps" and r["func"] == "sum":
            wanted = totals[day]
        elif r["type"] == "heart_rate" and r["func"] == "average":
            of_slots = [sum(v) / len(v) for v in slots[day].values()]
            wanted = sum(of_slots) / len(of_slots)
        else:
            continue
        # A quarter of an hour of steps can lie across midnight, and Android splits it.
        if abs(float(r["value"]) - wanted) > max(0.001, 0.02 * wanted if r["type"] == "steps" else 0):
            fail(f"DIFFERENT {r['type']} on {day}: {r['value']} in the file, {wanted} from the records")
        checked[r["type"]] += 1
    if not checked["steps"] or not checked["heart_rate"]:
        fail(f"no daily values to compare: {checked}, {Counter((r['type'], r['func']) for r in rows)}")
    print(f"  the same daily steps ({checked['steps']} days) and heart rate ({checked['heart_rate']} days)")


# The app


def open_export() -> None:
    shell(f"am start -n {APP}/.MainActivity")
    tap("Export", 60)
    wait_for("Range|New Export|Try Again|Cancel Export")


def back() -> None:
    shell("input keyevent BACK")
    time.sleep(1)


def choose(page: str, what: str) -> None:
    tap(page)
    tap("Quick choices")
    tap(what)
    time.sleep(1)
    back()
    wait_for("Range")


def down() -> None:
    shell("input swipe 500 1700 500 700 300")
    time.sleep(1)


def create() -> None:
    for _ in range(3):
        if find("Create Export", screen()):
            break
        down()
    tap("Create Export")


def answer_android(names: list[str] = []) -> None:
    """Says yes to all that Android itself asks, until the export runs."""
    wanted = dict(zip(("sheet", "map"), names))
    for _ in range(12):
        time.sleep(3 * SLOW)
        nodes = screen()
        if find("Cancel Export|Share", nodes):
            return
        show_screen()
        if find("Nothing to export", nodes):
            fail("there was nothing to export")
        if find("Get started", nodes):
            tap("Get started")
        elif route := find("(?i)(allow all .*route.*|always allow.*)", nodes):
            if name := wanted.pop("map", None):
                picture(name)
            tap(re.escape(route["text"] or route["content-desc"]))
        elif find("Allow", nodes):
            if name := wanted.pop("sheet", None):
                picture(name)
            for switch in ("Allow all", "Access past data", "Access data in the background"):
                if find(switch, nodes):
                    tap(switch)
            tap("Allow")
    fail("Android's questions never ended")


def finish(name: str, expects: str = "Export complete", seconds: float = 900) -> pathlib.Path:
    began, most, over = time.time(), 0, threading.Event()

    def watch() -> None:
        nonlocal most
        while not over.wait(2):
            if found := re.search(r"TOTAL PSS:\s+(\d+)", shell(f"dumpsys meminfo {APP}")):
                most = max(most, int(found.group(1)) // 1024)

    watcher = threading.Thread(target=watch)
    watcher.start()
    try:
        wait_for("Share|Create Export", seconds)
    finally:
        over.set()
        watcher.join()
    texts = [n["text"] for n in screen() if n["text"]]
    print(f"  {name}: {texts[1:3]} after {time.time() - began:.0f} s, at most {most} MB of memory")
    if expects not in texts:
        fail(f"expected {expects!r}; the screen has {texts}")
    tap("Save to Downloads")
    wait_for("Saved to Downloads|Couldn’t save to Downloads", 120)
    folder = files / name
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    adb("pull", "/sdcard/Download/PulsHealth", str(folder / "pulled"))
    for file in (folder / "pulled").rglob("*"):
        if file.is_file():
            file.rename(folder / file.name)
    shell("rm -rf /sdcard/Download/PulsHealth")
    print("  files:", {f.name: f.stat().st_size for f in sorted(folder.iterdir()) if f.is_file()})
    return folder


def another() -> None:
    tap("New Export|Try Again")
    wait_for("Start a new export.")
    tap("New Export")
    wait_for("Raw Samples")


# Steps


def step_first() -> None:
    """Someone's first export: choosing, Android's questions, the files."""
    clear_app()
    open_export()
    picture("export-01-empty")
    tap("Raw Samples")
    tap("Quick choices")
    tap("All Types")
    tap("Heart")
    time.sleep(1)
    picture("export-02-raw-samples")
    back()
    tap("Aggregates")
    tap("Quick choices")
    tap("Common Set")
    tap("Activity")
    time.sleep(1)
    tap("Aggregates of Steps")
    wait_for("Hourly total")
    picture("export-03-aggregates")
    back()
    back()
    tap("Workouts")
    tap("Include workouts")
    tap("Route")
    tap("Heart rate, speed and power")
    time.sleep(1)
    picture("export-04-workouts")
    back()
    picture("export-05-chosen")
    down()
    tap("More options")
    time.sleep(1)
    picture("export-06-more-options")
    down()
    picture("export-06-more-options-end")
    back()
    create()
    wait_for("Your Health Data")
    picture("export-07-before-the-sheet")
    tap("Continue")
    answer_android(["export-08-health-connect", "export-09-map-question"])
    folder = finish("first", expects="Export complete")
    picture("export-10-complete")
    tap("Details")
    wait_for("Time taken|Rows")
    picture("export-11-details")
    back()
    tap("Share")
    time.sleep(4 * SLOW)
    show_screen()
    picture("export-12-share")
    back()
    recent = since(midnight(29))
    compare_samples(folder, recent)
    compare_workouts(folder, recent, maps=True)
    compare_aggregates(folder)
    tap("New Export")
    wait_for("Start a new export.")
    picture("export-13-new-export")
    tap("New Export")
    wait_for("Raw Samples")


def step_formats() -> None:
    """The same choice as JSONL, zipped JSON and one combined table."""
    wanted = {f"sample-{r['id']}" for r in since(midnight(29))}
    for name in "JSONL", "JSON":
        open_export()
        choose("Raw Samples", "All Types")
        tap("Workouts")
        tap("Include workouts")
        back()
        tap(name)
        create()
        folder = finish(name.lower())
        file = next(f for f in folder.iterdir() if f.is_file() and "manifest" not in f.name)
        text = file.read_text()
        found = [json.loads(line) for line in text.splitlines()] if name == "JSONL" else json.loads(text)
        # Health Connect gives records IDs of its own; the sample's are the client's.
        got = {line["record"]["clientID"] for line in found if "record" in line}
        if got != wanted:
            fail(f"DIFFERENT {name}: {len(got)} records in the file, {len(wanted)} in Health Connect")
        print(f"  the same {len(got)} records as {name}")
        another()


def step_missing() -> None:
    """What the person did not allow is said, and the rest is exported."""
    shell(f"pm revoke {APP} {READ}READ_HEART_RATE; pm revoke {APP} {READ}READ_HEALTH_DATA_HISTORY")
    open_export()
    choose("Raw Samples", "Common Set")
    tap("All")
    create()
    # Both were asked about before the app was stopped, so it asks again.
    time.sleep(3 * SLOW)
    show_screen()
    if find("Your Health Data", screen()):
        tap("Continue")
        time.sleep(5 * SLOW)
        show_screen()
        back()
    finish("missing", expects="Export incomplete")
    picture("export-14-incomplete")
    another()
    shell(f"pm grant {APP} {READ}READ_HEART_RATE; pm grant {APP} {READ}READ_HEALTH_DATA_HISTORY")


def step_large() -> None:
    """All there is of everything, while the person looks at another app in between."""
    for permission in [*(f"READ_{p}" for p in permissions()), "READ_HEALTH_DATA_HISTORY"]:
        shell(f"pm grant {APP} {READ}{permission}")
    # Without it Android gives an app off screen nothing, which must not look like no data.
    shell(f"pm revoke {APP} {READ}READ_HEALTH_DATA_IN_BACKGROUND")
    shell(f"am force-stop {APP}")
    open_export()
    tap("All")
    choose("Raw Samples", "All Types")
    choose("Aggregates", "Common Set")
    tap("Workouts")
    for row in "Include workouts", "Route", "Heart rate, speed and power":
        tap(row)
    back()
    create()
    answer_android()
    picture("export-15-running")
    for _ in range(3):
        shell("input keyevent HOME")
        time.sleep(6 * SLOW)
        shell(f"am start -n {APP}/.MainActivity")
        time.sleep(3 * SLOW)
    show_screen()
    folder = finish("large", seconds=1_500)
    compare_samples(folder, records)
    compare_workouts(folder, records, maps=True)
    compare_aggregates(folder)
    another()


def step_cancelled() -> None:
    """Cancel leaves nothing on the phone, and says so."""
    for _ in range(3):
        open_export()
        choose("Raw Samples", "All Types")
        tap("All")
        create()
        if wait_for("Cancel Export|Your Health Data", 60)["text"] == "Your Health Data":
            tap("Continue")
            answer_android()
        tap("Cancel Export", 60)
        # An export that ended just before has New Export in the same place.
        if wait_for("Export cancelled.*|Start a new export.*")["text"].startswith("Export cancelled"):
            break
        tap("New Export")
    else:
        fail("each export ended before it could be cancelled")
    picture("export-16-cancelled")
    if left := shell(f"run-as {APP} find cache/exports -type f").strip():
        fail(f"files are left: {left}")
    print("  nothing is left")


STEPS = ["fill", "first", "formats", "missing", "cancelled", "large"]

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--sample", type=pathlib.Path, required=True)
    parser.add_argument("--pictures", type=pathlib.Path)
    parser.add_argument("--files", type=pathlib.Path, default=files)
    parser.add_argument("steps", nargs="*")
    options = parser.parse_args()
    run.pictures, files = options.pictures, options.files
    sample = options.sample
    failed = []
    for name in options.steps or STEPS:
        print(name, flush=True)
        try:
            fill() if name == "fill" else globals()[f"step_{name}"]()
        except (SystemExit, OSError, StopIteration, KeyError, ValueError, subprocess.TimeoutExpired) as problem:
            print(f"  FAILED: {problem!r}", flush=True)
            if options.pictures:
                (options.pictures / f"failed-{name}.png").write_bytes(adb("exec-out", "screencap", "-p", binary=True))
            shell(f"am force-stop {APP}")
            failed.append(name)
            if name == "fill":
                break
    if failed:
        raise SystemExit(f"failed: {', '.join(failed)}")
    print("passed")
