#!/usr/bin/env python3
"""Runs the real app on an emulator against a real server and compares records.

    PULS_TOKEN=… PULS_API_TOKEN=… e2e/run.py [--pictures DIR] [step …]

Needs both debug apps installed, ingest on port 8080 and the product API on 8081
of this computer, and an empty server. Without steps, all of them run in order.
"""

import argparse
import collections
import concurrent.futures
import csv
import datetime
import gzip
import http.server
import io
import json
import math
import os
import pathlib
import re
import subprocess
import threading
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from collections.abc import Callable
from zoneinfo import ZoneInfo

ADB = os.environ.get("ADB", "adb")
APP, SEEDER = "com.pulshealth.app", "com.pulshealth.seeder"
USER = "5ea4d000-0000-4000-8000-000000000001"
READ = "android.permission.health."
SLOW = float(os.environ.get("E2E_PATIENCE", "1"))
ROOT = pathlib.Path(__file__).resolve().parents[2]
pictures: pathlib.Path | None = None
sample: pathlib.Path | None = None


def adb(*arguments: str, binary: bool = False):
    result = subprocess.run([ADB, *arguments], capture_output=True, timeout=300 * SLOW)
    return result.stdout if binary else result.stdout.decode()


def shell(command: str) -> str:
    return adb("shell", command)


def screen(windows: bool = False) -> list[dict]:
    """What is on screen. A menu is a window of its own, seen only with [windows]."""
    shell(f"rm -f /sdcard/ui.xml; uiautomator dump {'--windows ' if windows else ''}/sdcard/ui.xml")
    text = shell("cat /sdcard/ui.xml")
    if "<hierarchy" not in text:
        return []
    return [node.attrib for node in ET.fromstring(text[text.index("<"):]).iter("node")]


def find(pattern: str, nodes: list[dict]) -> dict | None:
    return next((n for n in nodes if re.fullmatch(pattern, n["text"] or n["content-desc"], re.S)), None)


def wait_for(pattern: str, seconds: float = 30) -> dict:
    end = time.time() + seconds * SLOW
    while time.time() < end:
        nodes = screen()
        if node := find(pattern, nodes):
            return node
        time.sleep(1)
    raise SystemExit(f"never saw {pattern!r}; the screen has {[n['text'] for n in nodes if n['text']]}")


def tap(pattern: str, seconds: float = 30) -> None:
    tap_node(wait_for(pattern, seconds))


def open_menu(button: str, item: str) -> dict:
    """Opens a menu and finds one of its lines."""
    for _ in range(2):
        tap(button)
        for _ in range(4):
            time.sleep(SLOW)
            nodes = screen(windows=True)
            if node := find(item, nodes):
                return node
    raise SystemExit(f"{button!r} did not show {item!r}; all windows have {[n['text'] or n['content-desc'] for n in nodes if n['text'] or n['content-desc']]}")


def tap_node(node: dict) -> None:
    left, top, right, bottom = map(int, re.findall(r"\d+", node["bounds"]))
    shell(f"input tap {(left + right) // 2} {(top + bottom) // 2}")


def picture(name: str) -> None:
    if not pictures:
        return
    for look, night in ("dark", "yes"), ("light", "no"):
        shell(f"cmd uimode night {night}")
        time.sleep(3)
        (pictures / f"{name}-{look}.png").write_bytes(adb("exec-out", "screencap", "-p", binary=True))


def start_seeder(action: str) -> None:
    shell("logcat -c")
    shell(f"am start -n {SEEDER}/.SeederActivity --es do {action}")


def seed(action: str, seconds: float = 60) -> None:
    start_seeder(action)
    end = time.time() + seconds * SLOW
    while time.time() < end:
        if found := re.search(rf"Seeder *: {action}: (.*)", shell("logcat -d -s Seeder")):
            print(f"  seeder: {found.group(1).strip()}")
            if found.group(1).startswith("failed"):
                raise SystemExit("the seeder failed")
            return
        time.sleep(1)
    raise SystemExit(f"the seeder did not answer to {action}")


def api(path: str, **query) -> dict:
    url = f"http://localhost:8081/v1/{path}?{urllib.parse.urlencode(query)}"
    request = urllib.request.Request(url, headers={"Authorization": f"Bearer {os.environ['PULS_API_TOKEN']}"})
    with urllib.request.urlopen(request, timeout=30) as answer:
        return json.load(answer)


def read(path: str, days: int, **query) -> list[dict]:
    """Every row of the last six years, in the longest periods the API allows."""
    day = 86_400_000
    end = int(time.time() * 1000) + day
    first, rows = end - 6 * 366 * day, []
    while end > first:
        start, offset = end - days * day, 0
        while offset is not None:
            page = api(path, start=start, end=end, limit=500, offset=offset, **query)
            rows += page[path]
            offset = page.get("nextOffset") if page[path] else None
        end = start
    return rows


def on_server() -> set[tuple]:
    records = {r["uuid"]: r for r in read("records", 366) if r["type"] in ("WeightRecord", "ExerciseSessionRecord")}
    records = list(records.values())
    weights = {r["start"]: r["value"] for r in read("readings", 31, metric="weight")}
    found = set()
    for r in records:
        common = (r["type"], r["start"], r["end"], r["startOffset"])
        if r["type"] == "WeightRecord":
            found.add((*common, round(weights[r["start"]], 6)))
        else:
            points = len(api(f"records/{r['uuid']}")["route"] or [])
            found.add((*common, (r["detail"] or {}).get("title"), len((r["detail"] or {}).get("laps") or []), points))
    if len(found) != len(records):
        raise SystemExit(f"{len(records) - len(found)} records are on the server twice")
    return found


def on_phone(maps: bool) -> set[tuple]:
    seed("dump")
    found = set()
    for line in shell(f"cat /sdcard/Android/data/{SEEDER}/files/records.jsonl").splitlines():
        r = json.loads(line)
        common = (r["type"], r["start"], r["end"], r["offset"])
        if r["type"] == "WeightRecord":
            found.add((*common, round(r["kilograms"], 6)))
        else:
            found.add((*common, r.get("title"), r["laps"], r["points"] if maps else 0))
    return found


def compare(maps: bool = False, waiting: bool = False) -> None:
    """[waiting]: a map of another app may be missing, because it can be read only while ours is on screen and allowed."""
    phone, server = on_phone(maps), on_server()
    if waiting:
        without = {r[:-1] for r in server if r[0] == "ExerciseSessionRecord" and r[-1] == 0}
        missing = {r for r in phone if r[-1] and r[0] == "ExerciseSessionRecord" and r[:-1] in without}
        print(f"  {len(missing)} maps wait")
        phone = phone - missing | {(*r[:-1], 0) for r in missing}
    if phone != server:
        raise SystemExit(
            f"DIFFERENT: only on the phone {sorted(phone - server, key=str)[:5]}, only on the server {sorted(server - phone, key=str)[:5]}"
        )
    print(f"  the same {len(phone)} records on the phone and the server")


def clear_app() -> None:
    """As after installing. A link, even a broken one, passes the introduction; reminders are allowed, or the app would ask."""
    shell(f"pm clear {APP}")
    shell(f"pm grant {APP} android.permission.POST_NOTIFICATIONS")
    shell(f"am start -a android.intent.action.VIEW -d 'puls://pair' {APP}")
    wait_for("Your server")


def open_app() -> None:
    shell(f"am start -n {APP}/.MainActivity")


def open_server() -> None:
    """The server's page, from wherever the app is."""
    open_app()
    end, scrolled = time.time() + 60 * SLOW, 0
    while time.time() < end:
        nodes = screen()
        if find("Sync Now|Allow Health Access", nodes):
            return
        if scrolled < 3:
            # It may be open already, further down.
            shell("input swipe 500 700 500 1900 200")
            scrolled += 1
            time.sleep(1)
            continue
        if find(r"10\.0\.2\.2", nodes):
            tap(r"10\.0\.2\.2", 5)
        elif find("Back", nodes):
            tap("Back", 5)
        elif find("Connections", nodes):
            tap("Connections", 5)
        time.sleep(1)
    raise SystemExit(f"the server's page did not open; the screen has {[n['text'] for n in screen() if n['text']]}")


def sync() -> None:
    open_server()
    wait_for_run("manual", tapping="Sync Now")


def when_not_busy(run: Callable[[], None]) -> None:
    """Android limits how often an app may read, and on 14 the steps before can use that up.
    What was refused has to follow with a later sync."""
    for _ in range(4):
        try:
            return run()
        except SystemExit as problem:
            if "HEALTH_CONNECT_BUSY" not in str(problem):
                raise
        print("  busy; again in 5 minutes")
        time.sleep(300)
        run = sync
    raise SystemExit("Health Connect stayed busy")


def wait_for_run(reason: str, seconds: float = 120, tapping: str | None = None) -> None:
    """Until the app logs the end of a run that went well.

    The button does nothing while the app's own run is going, so it is tapped again."""
    end, tapped = time.time() + seconds * SLOW, 0.0
    while time.time() < end:
        if found := re.search(rf"PulsSync *: ({reason}: .*)", shell("logcat -d -s PulsSync")):
            for run in re.findall(r"PulsSync *: (.*)", shell("logcat -d -s PulsSync")):
                print(f"  app: {run.strip()}")
            shell("logcat -c")
            if not found.group(1).strip().endswith("problem null"):
                raise SystemExit(f"the sync failed: {found.group(1).strip()}")
            return
        if tapping and time.time() - tapped > 8 * SLOW:
            tap(tapping)
            tapped = time.time()
        time.sleep(1)
    raise SystemExit(f"no {reason} run ended; the screen has {[n['text'] for n in screen() if n['text']]}")


def step_connect() -> None:
    link = "puls://pair?" + urllib.parse.urlencode(
        {"url": "http://10.0.2.2:8080", "token": os.environ["PULS_TOKEN"], "user": USER}, quote_via=urllib.parse.quote
    )
    clear_app()
    tap("Connections", 60)
    tap("Add a Connection")
    wait_for("Share with someone")
    picture("1-connections")
    shell(f"am start -a android.intent.action.VIEW -d '{link}' {APP}")
    wait_for(r"http://10\.0\.2\.2:8080")
    picture("2-filled")
    tap("Connect")
    wait_for("Allow Health Access|Sync Now")
    picture("3-connected")


def grant(app: str, *names: str) -> None:
    for name in names:
        shell(f"pm grant {app} {READ}{name}")


def allow_in_health_connect() -> None:
    """Allows the seeder's last permission on Health Connect's own screen.

    Its sums of a day count only apps that someone allowed there to write."""
    for _ in range(3):
        start_seeder("allow")
        end = time.time() + 60 * SLOW
        while time.time() < end:
            time.sleep(3)
            if re.search(r"Seeder *: allow", shell("logcat -d -s Seeder")):
                break
            nodes = screen()
            print("  asked:", [n["text"] for n in nodes if n["text"]][:12])
            for button in ("Get started", "Allow all", "Allow"):
                if node := find(button, nodes):
                    tap_node(node)
                    time.sleep(1)
        # The first question after a start can come back unanswered.
        if "granted=true" in shell(f"dumpsys package {SEEDER} | grep 'health.WRITE_STEPS: granted'"):
            return
    raise SystemExit(f"Health Connect did not allow it; the screen has {[n['text'] for n in screen() if n['text']]}")


def step_seed() -> None:
    manifest = (ROOT / "android/seeder/src/main/AndroidManifest.xml").read_text()
    names = re.findall(rf'"{re.escape(READ)}(\w+)"', manifest)
    grant(SEEDER, *(name for name in names if name != "WRITE_STEPS"))
    allow_in_health_connect()
    seed("weights")
    seed("old")
    seed("runs")


def step_history() -> None:
    """Without the history permission only 30 days arrive; with it, the rest follows."""
    grant(APP, "READ_WEIGHT", "READ_EXERCISE")
    sync()
    recent = on_server()
    print(f"  {len(recent)} records without access to older data")
    if not 20 <= len(recent) <= 40:
        raise SystemExit("expected about 30 days")
    picture("4-synced")
    grant(APP, "READ_HEALTH_DATA_HISTORY")
    sync()
    compare()


def step_changes() -> None:
    seed("edit")
    seed("delete")
    sync()
    compare()


def step_killed() -> None:
    """A reinstalled app reads everything again; killed on the way, it still catches up."""
    step_connect()
    grant(APP, "READ_WEIGHT", "READ_EXERCISE", "READ_HEALTH_DATA_HISTORY")
    shell(f"am force-stop {APP}")
    open_server()
    tap("Sync Now")
    shell(f"am force-stop {APP}")
    shell("logcat -c")
    sync()
    compare()


def seeded(action: str, pattern: str, seconds: float = 60) -> re.Match:
    """What the seeder answered."""
    seed(action, seconds)
    answer = re.search(rf"Seeder *: {action}: (.*)", shell("logcat -d -s Seeder")).group(1)
    if not (found := re.search(pattern, answer)):
        raise SystemExit(f"the seeder said {answer!r}")
    return found


def lines(path: pathlib.Path) -> list[dict]:
    text = gzip.decompress(path.read_bytes()).decode() if path.suffix == ".gz" else path.read_text()
    return [json.loads(line) for line in text.splitlines() if line.strip()]


def in_detail(detail: dict | None, shift: int = 0) -> str:
    """A record's detail as text, its times moved by [shift]."""

    def moved(value: object, key: str = "") -> object:
        if isinstance(value, dict):
            return {k: moved(v, k) for k, v in value.items() if k not in ("plannedExerciseSessionId", "completedExerciseSessionId")}
        if isinstance(value, list):
            return [moved(v) for v in value]
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            return value
        return round(value + (shift if key in ("start", "end") else 0), 4)

    return json.dumps(moved(detail or {}), sort_keys=True).replace(".0,", ",").replace(".0}", "}")


def expected(records: list[dict], shift: int) -> dict[tuple, tuple]:
    """Made-up records as the server should show them: in the metrics' own units."""
    types = json.loads((ROOT / "docs/protocol/metrics.json").read_text())["platforms"]["health_connect"]["types"]
    found = {}
    for r in records:
        readings = []
        for field, start, end, value in r.get("readings", []):
            known = types[r["type"]]["fields"][field]
            readings.append((known["metric"], start + shift, end + shift, value if isinstance(value, str) else value * known.get("scale", 1)))
        found[r["type"], r["start"] + shift, r["end"] + shift] = (sorted(readings, key=str), in_detail(r.get("detail"), shift))
    return found


def stored(first: int, last: int) -> dict[tuple, tuple]:
    """Every record of a time on the server, with its readings."""
    records, offset = [], 0
    while offset is not None:
        page = api("records", start=first, end=last, limit=500, offset=offset)
        records += page["records"]
        offset = page.get("nextOffset") if page["records"] else None
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        full = list(pool.map(lambda r: api(f"records/{r['uuid']}"), records))
    return {
        (r["type"], r["start"], r["end"]): (
            sorted(((x["metric"], x["start"], x["end"], x.get("state") or x["value"]) for x in r["readings"]), key=str),
            in_detail(r["detail"]),
        )
        for r in full
    }


def same_values(a: tuple, b: tuple) -> bool:
    if a[1] != b[1] or len(a[0]) != len(b[0]):
        return False
    return all(
        x[:3] == y[:3] and (x[3] == y[3] if isinstance(x[3], str) or isinstance(y[3], str) else math.isclose(x[3], y[3], rel_tol=1e-6, abs_tol=1e-6))
        for x, y in zip(a[0], b[0])
    )


def compare_values(wanted: dict[tuple, tuple]) -> None:
    found = stored(min(k[1] for k in wanted), max(k[1] for k in wanted) + 1)
    wrong = [k for k in wanted if k not in found or not same_values(wanted[k], found[k])]
    for key in wrong[:8]:
        print(f"  {key}\n    made up {str(wanted[key])[:600]}\n    server  {str(found.get(key))[:600]}")
    if wrong:
        raise SystemExit(f"{len(wrong)} of {len(wanted)} records differ, of {sorted({k[0] for k in wrong})}")
    print(f"  the same {len(wanted)} records of {len({k[0] for k in wanted})} types, value by value")


def compare_totals() -> None:
    """The server has Health Connect's own sum for each day, and no other."""
    seed("totals", 180)
    phone = {
        (r["type"], r["date"]): r["value"]
        for r in map(json.loads, shell(f"cat /sdcard/Android/data/{SEEDER}/files/totals.jsonl").splitlines())
    }
    day = 86_400_000
    now = int(time.time() * 1000)
    rows = api("platform-totals", start=now - 45 * day, end=now + day)
    server = {(r["type"], r["date"]): r["value"] for r in rows if r["value"] is not None}
    differ = [k for k in phone.keys() | server.keys() if not math.isclose(phone.get(k, -1), server.get(k, -1), rel_tol=1e-6)]
    if differ or not phone:
        raise SystemExit(f"{len(differ)} totals differ: {[(k, phone.get(k), server.get(k)) for k in sorted(differ)[:8]]}")
    print(f"  the same {len(phone)} day totals of {len({k[0] for k in phone})} types")


def health_types() -> dict[str, dict]:
    return json.loads((ROOT / "docs/protocol/metrics.json").read_text())["platforms"]["health_connect"]["types"]


def step_types() -> None:
    """One record of every type, chosen in the app's own picker."""
    names = sorted({t["permission"] for t in health_types().values()})
    grant(APP, *(f"READ_{name}" for name in names), "READ_HEALTH_DATA_HISTORY", "READ_HEALTH_DATA_IN_BACKGROUND")
    answer = seeded("types", r"from (\d+), effort (true|false), refused (\S+)")
    refused = set() if answer.group(3) == "none" else set(answer.group(3).split(","))

    open_server()
    tap("Raw Samples")
    wait_for("Search data types")
    picture("20-types")
    tap("Heart")
    time.sleep(2)
    picture("21-types-open")
    # A picture changes between light and dark, which closes a menu.
    tap_node(open_menu("Quick choices", "All Types"))
    time.sleep(1)
    picture("22-types-all")
    tap("Apply")
    wait_for("Continue")
    picture("23-types-access")
    scroll_to("Continue")
    tap("Continue")
    wait_for_run("manual", 240)

    records = [r["record"] for r in lines(ROOT / "docs/protocol/fixtures/records/every-type.ndjson") if "record" in r]
    shift = int(answer.group(1)) - records[0]["start"]
    if answer.group(2) == "false":
        for r in records:
            r.get("detail", {}).pop("rateOfPerceivedExertion", None)
    print(f"  not on this phone: {', '.join(sorted(refused)) or 'nothing'}")
    compare_values(expected([r for r in records if r["type"] not in refused], shift))
    compare_totals()


# How much later the sample lies on the phone than in its file.
sample_shift = 0


def step_sample() -> None:
    """Four weeks of an invented person, as a watch would leave them."""
    if not sample:
        print("  skipped: no --sample")
        return
    adb("push", str(sample), f"/sdcard/Android/data/{SEEDER}/files/sample.ndjson.gz")
    answer = seeded("sample", r"(\d+) records, shift (-?\d+), until (\d+)", 300)
    shift, until = int(answer.group(2)), int(answer.group(3))
    global sample_shift
    sample_shift = shift
    open_server()
    wait_for_run("manual", 600, tapping="Sync Now")
    records = [r["record"] for r in lines(sample) if "record" in r and r["record"]["end"] + shift <= until]
    for r in records:
        if r["type"] == "Vo2MaxRecord":
            r["detail"] = {"measurementMethod": "other"}
    compare_values(expected(records, shift))
    compare_totals()
    seed("steps")
    # Android 14 doesn't tell of it, and the app looks by itself only now and then.
    shell(f"am force-stop {APP}")
    sync()
    compare_totals()


def step_aggregates() -> None:
    """Values worked out on the phone, and the profile."""
    if not sample:
        print("  skipped: no --sample")
        return
    open_server()
    scroll_to("Aggregates")
    tap("Aggregates")
    wait_for("Search data types")
    tap_node(open_menu("Quick choices", "Match Raw Samples"))
    time.sleep(1)
    tap("Heart")
    time.sleep(2)
    picture("24-aggregates")
    shell("logcat -c")
    tap("Apply")
    when_not_busy(lambda: wait_for_run("manual", 300))

    day = 86_400_000
    now = int(time.time() * 1000)
    rows, offset = [], 0
    while page := api("platform-aggregates", start=now - 45 * day, end=now, limit=500, offset=offset)["aggregates"]:
        rows += page
        offset += len(page)
    print(f"  {len(rows)} values of {len({r['type'] for r in rows})} types")

    # Sums are Health Connect's own, which the seeder asks for too.
    seed("totals", 180)
    totals = {
        (r["type"], r["date"]): r["value"]
        for r in map(json.loads, shell(f"cat /sdcard/Android/data/{SEEDER}/files/totals.jsonl").splitlines())
    }
    today = shell("date +%Y-%m-%d").strip()
    wanted = {k: v for k, v in totals.items() if k[1] < today}
    found = {(r["type"], r["date"]): r["value"] for r in rows if r["func"] == "sum" and r["type"] in {k[0] for k in wanted}}
    differ = [k for k in wanted.keys() | found.keys() if not math.isclose(wanted.get(k, -1), found.get(k, -1), rel_tol=1e-6)]
    if differ or not wanted:
        raise SystemExit(f"{len(differ)} sums differ: {[(k, wanted.get(k), found.get(k)) for k in sorted(differ)[:8]]}")
    print(f"  the same {len(wanted)} daily sums")

    # The average of a day by the server's rule, from what was made up: the
    # busiest device, and every five minutes count the same.
    beats = [r["record"] for r in lines(sample) if "record" in r and r["record"]["type"] == "HeartRateRecord"]
    averages = [r for r in rows if r["type"] == "HeartRateRecord" and r["func"] == "average" and r["end"] < now - day]
    for row in averages:
        streams: dict[str, list] = {}
        for record in beats:
            for _, start, _, value in record["readings"]:
                if row["start"] <= start + sample_shift < row["end"]:
                    streams.setdefault(json.dumps(record.get("device")), []).append((start + sample_shift, value))
        if not streams:
            continue
        slots: dict[int, list] = {}
        for start, value in max(streams.values(), key=len):
            slots.setdefault(start // 300_000, []).append(value)
        mean = sum(sum(v) / len(v) for v in slots.values()) / len(slots)
        if not math.isclose(mean, row["value"], rel_tol=1e-6):
            raise SystemExit(f"the average heart rate of {row['date']} is {row['value']}, not {mean}")
    if len(averages) < 20:
        raise SystemExit(f"only {len(averages)} daily averages of the heart rate")
    print(f"  the same {len(averages)} average heart rates")
    before = len(rows)
    when_not_busy(sync)
    if len(api("platform-aggregates", start=now - 45 * day, end=now, limit=500)["aggregates"]) != min(500, before):
        raise SystemExit("a second sync changed the values")

    tap("Settings")
    tap("Profile")
    tap("Name")
    # Keys sent before the field has the focus are lost.
    time.sleep(3)
    shell("input text Alex")
    shell("input keyevent KEYCODE_BACK")
    tap(r"10\.0\.2\.2|Home")
    picture("25-profile")
    shell("logcat -c")
    tap("Save")
    when_not_busy(lambda: wait_for_run("manual", 120))
    if (name := api("profile").get("name")) != "Alex":
        raise SystemExit(f"the server calls the person {name!r}")
    print("  the profile arrived")


def tap_in_row(row: str, button: str) -> None:
    """Taps the button that is level with a text, for a button there are several of."""
    for _ in range(4):
        wait_for(row)
        nodes = screen()
        if text := find(row, nodes):
            _, top, _, bottom = map(int, re.findall(r"\d+", text["bounds"]))
            for node in nodes:
                left, upper, right, lower = map(int, re.findall(r"\d+", node["bounds"]))
                if node["text"] == button and upper < bottom and lower > top:
                    shell(f"input tap {(left + right) // 2} {(upper + lower) // 2}")
                    return
        # Its lower half can be just off the screen, or the page has moved since.
        shell("input swipe 500 1400 500 1100 300")
        time.sleep(1)
    raise SystemExit(f"no {button!r} beside {row!r}")


def show_screen() -> None:
    print("  screen:", [n["text"] or n["content-desc"] for n in screen() if n["text"] or n["content-desc"]])


all_maps = True


def step_maps() -> None:
    """Android itself asks about each map. A newer one also offers to allow all of them."""
    global all_maps
    open_server()
    scroll_to("Workout maps")
    picture("5-access")
    # A picture changes between light and dark, which can move the page.
    scroll_to("Workout maps")
    tap_in_row("Workout maps", "Allow")
    time.sleep(5 * SLOW)
    show_screen()
    picture("6-map-question")
    if find("Allow all routes", screen()):
        tap("Allow all routes")
    else:
        tap("Allow")
    # Android 14 asks about each map, and 15 as it first came may offer all of
    # them and then still hand over only one.
    for _ in range(5):
        time.sleep(5 * SLOW)
        sync()
        try:
            scroll_to("Workout maps")
        except SystemExit:
            break
        all_maps = False
        tap_in_row("Workout maps", "Allow")
        time.sleep(5 * SLOW)
        if question := find(".*this exercise route.*", nodes := screen()) and find("Allow this route|Allow", nodes):
            tap_node(question)
    print("  allowed:", "all at once" if all_maps else "one by one")
    sync()
    compare(maps=True)


class Receiver(http.server.BaseHTTPRequestHandler):
    """A second server, which keeps what it gets by user. The real one stores a
    record once, for whoever sent it first, so it can't show what others get."""

    got: dict[str, dict[str, dict]] = {}

    def answer(self, body: dict) -> None:
        text = json.dumps(body).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(text)))
        self.end_headers()
        self.wfile.write(text)

    def do_GET(self) -> None:
        url = urllib.parse.urlsplit(self.path)
        if url.path != "/v1/records/ids":
            return self.answer({"features": ["records"]})
        asked = dict(urllib.parse.parse_qsl(url.query))
        mine = self.got.get(self.headers["X-User-ID"], {})
        self.answer({"ids": [[i] for i, r in mine.items() if r["type"] == asked["type"] and int(asked["from"]) <= r["start"] < int(asked["to"])]})

    def do_POST(self) -> None:
        lines = gzip.decompress(self.rfile.read(int(self.headers["Content-Length"]))).decode().splitlines()
        mine = self.got.setdefault(self.headers["X-User-ID"], {})
        for line in map(json.loads, lines[1:]):
            if record := line.get("record"):
                mine[record["id"]] = {**record, "points": 0}
            elif route := line.get("route"):
                mine[route["id"]]["points"] = len(route["points"])
        self.answer({})

    def log_message(self, *_: object) -> None:
        pass

    @classmethod
    def of(cls, user: str) -> set[tuple]:
        found = set()
        for r in cls.got.get(user, {}).values():
            common = (r["type"], r["start"], r["end"], r.get("startOffset"))
            if r["type"] == "WeightRecord":
                found.add((*common, round(r["readings"][0][3], 6)))
            else:
                found.add((*common, r["detail"]["title"], len(r["detail"]["laps"]), r["points"]))
        return found


def open_link(kind: str, user: str, **items: str) -> None:
    items = {"url": "http://10.0.2.2:8090", "token": "made-up", "user": user, **items}
    link = f"puls://{kind}?" + urllib.parse.urlencode(items, quote_via=urllib.parse.quote)
    shell(f"am start -a android.intent.action.VIEW -d '{link}' {APP}")
    wait_for("What it asks for")


def trust(certificate: pathlib.Path) -> None:
    """Adds a certificate as a person can in Android's settings, which has no command."""
    name = subprocess.run(["openssl", "x509", "-noout", "-subject_hash_old", "-in", certificate], capture_output=True, check=True, text=True).stdout.strip()
    folder = "/data/misc/user/0/cacerts-added"
    adb("root")
    adb("wait-for-device")
    shell(f"mkdir -p {folder}")
    adb("push", str(certificate), f"{folder}/{name}.0")
    shell(f"chown -R system:system {folder}; chmod 755 {folder}; chmod 644 {folder}/*; restorecon -R {folder}")
    adb("unroot")
    adb("wait-for-device")


def step_signin() -> None:
    """Signs in to a copy of the website in the phone's own browser, and syncs with what comes back."""
    trust(pathlib.Path(os.environ["E2E_WEBSITE"]) / "ca.crt")
    print("  browser:", shell("dumpsys package com.android.chrome | grep versionName").split() or "none")
    shell("echo '_ --disable-fre --no-first-run --no-default-browser-check' > /data/local/tmp/chrome-command-line")
    shell("am set-debug-app --persistent com.android.chrome")
    clear_app()
    grant(APP, "READ_WEIGHT", "READ_EXERCISE", "READ_HEALTH_DATA_HISTORY")

    open_app()
    tap("Connections", 60)
    tap("Add a Connection")
    tap("PulsHealth server")
    tap("Sign In")
    wait_for("Email.*", 120)
    picture("40-website")
    # Changing one's mind leads back to the same page, with nothing connected.
    for _ in range(3):
        shell("input keyevent BACK")
        time.sleep(3)
        if find("Create Account", screen()):
            break
    tap("Sign In")
    in_browser()
    wait_for(r"app\.pulshealth\.com|sync\.pulshealth\.com")
    picture("41-signed-in")
    if on_server():
        raise SystemExit("something was sent before Connect")
    shell("logcat -c")
    tap("Connect")
    wait_for_run("manual", 180)
    picture("42-connected")
    if not find("PulsHealth server", screen()):
        raise SystemExit(f"the connection has another name: {[n['text'] for n in screen() if n['text']]}")
    compare(maps=True, waiting=True)


def in_browser(button: str = "Connect this Android phone", until: tuple[str, ...] = ("Signed in", "Connect")) -> None:
    """Signs in and taps the website's [button], past whatever the browser itself asks."""
    end, seen, filled = time.time() + 240 * SLOW, None, False
    while time.time() < end:
        nodes = screen()
        texts = [n["text"] or n["content-desc"] for n in nodes if n["text"] or n["content-desc"]]
        if texts != seen:
            print(f"  browser: {texts[:14]}")
            seen = texts
        if all(find(text, nodes) for text in until):
            return
        fields = [n for n in nodes if n["class"] == "android.widget.EditText" and "url_bar" not in n["resource-id"]]
        connect = [n for n in nodes if n["text"] == button and n["class"] == "android.widget.Button"]
        if len(fields) >= 2 and not filled:
            tap_node(fields[0])
            time.sleep(2)
            # The keyboard moves the page, so the second field isn't where it was.
            for text, key in ("person@example.com", "TAB"), ("made-up%spassword", "ENTER"):
                shell(f"input text '{text}'")
                time.sleep(1)
                shell(f"input keyevent {key}")
                time.sleep(1)
            filled = True
        elif connect:
            tap_node(connect[-1])
        elif node := next((found for text in ("Use without an account", "No thanks", "Not now", "Never", "Got it", "Continue", "Open") if (found := find(text, nodes))), None):
            tap_node(node)
        time.sleep(3)
    raise SystemExit("the browser never came back")


def day_start(days_ago: int) -> int:
    return (int(shell("date -d \"$(date +%Y-%m-%d) 00:00:00\" +%s")) - days_ago * 86_400) * 1000


def ask_for_weight() -> None:
    """Settings, Request data, with only Weight chosen."""
    open_app()
    tap("Settings", 60)
    tap("Request data")
    tap("Raw Samples")
    tap("Body")
    tap("Weight")
    tap("Back")
    wait_for("Request data")


def make_link(scheme: str) -> str:
    """The link as another app is given it, read from Android's share sheet."""
    wait_for("Your request is ready", 60)
    tap("Share Link")
    end, texts = time.time() + 30 * SLOW, []
    while time.time() < end:
        texts = [n["text"] for n in screen(windows=True) if n["text"]]
        if found := re.search(rf"{scheme}\S+", " ".join(texts)):
            shell("input keyevent BACK")
            wait_for("Your request is ready")
            tap("Done")
            wait_for("Request data")
            return found.group(0)
        time.sleep(1)
    raise SystemExit(f"the share sheet has no link: {texts}")


def open_address(link: str) -> None:
    shell(f"am start -a android.intent.action.VIEW -d '{link}' {APP}")


def query(sql: str) -> list[str]:
    """What the server's own database says, for what the product API doesn't."""
    database = subprocess.run(["docker", "ps", "-qf", "name=db-1"], capture_output=True, check=True, text=True).stdout.strip()
    return subprocess.run(["docker", "exec", database, "psql", "-U", "postgres", "-qAtc", sql], capture_output=True, check=True, text=True).stdout.split()


def wait_for_rows(sql: str, wanted: list[str], what: str, seconds: float = 120) -> None:
    end = time.time() + seconds * SLOW
    while time.time() < end:
        if (found := query(sql)) == wanted:
            return
        time.sleep(3)
    raise SystemExit(f"{what}: the server has {found[:5]} ({len(found)}), not {wanted[:5]} ({len(wanted)}); {[n['text'] for n in screen() if n['text']]}")


def file_for_request() -> bytes | None:
    """The file made for a request, still in the app's own folder, which only root can read."""
    adb("root")
    adb("wait-for-device")
    folder = f"/data/data/{APP}/cache/requests"
    names = shell(f"find {folder} -name '*.zip' 2>/dev/null").split()
    content = adb("exec-out", "cat", names[0], binary=True) if names else None
    adb("unroot")
    adb("wait-for-device")
    return content


def step_requests() -> None:
    """Asks for a file and answers that, then joins a business and leaves it again."""
    clear_app()
    grant(APP, "READ_WEIGHT", "READ_EXERCISE", "READ_HEART_RATE", "READ_STEPS", "READ_HEALTH_DATA_HISTORY")
    phone = on_phone(maps=False)

    ask_for_weight()
    tap("One time")
    wait_for("A file")
    picture("50-request")
    scroll_to("Create Link")
    tap("Create Link")
    wait_for("Your request is ready", 60)
    picture("51-request-ready")
    open_address(make_link("puls://request"))
    wait_for("What it asks for")
    picture("52-file-request")
    scroll_to("Create File")
    tap("Create File")
    wait_for("Your file is ready", 120)
    picture("53-file-ready")
    with zipfile.ZipFile(io.BytesIO(file_for_request() or b"")) as archive:
        name = next(n for n in archive.namelist() if n.endswith("samples.csv"))
        rows = csv.DictReader(io.TextIOWrapper(archive.open(name)))
        found = collections.Counter(round(float(row["value"]), 6) for row in rows)
    wanted = collections.Counter(r[4] for r in phone if r[0] == "WeightRecord" and day_start(30) <= r[1] < day_start(0))
    if not wanted or found != wanted:
        raise SystemExit(f"the file has {found.total()} weights, not {wanted.total()}")
    print(f"  file: the {wanted.total()} weights that were asked for")
    scroll_to("Delete File")
    tap("Delete File")
    wait_for("What it asks for")
    if file_for_request():
        raise SystemExit("the file is still there after Delete File")

    code = (pathlib.Path(os.environ["E2E_WEBSITE"]) / "invitation.txt").read_text().strip()
    open_address(f"puls://join?code={code}&host=app.pulshealth.com")
    wait_for("What they get", 60)
    picture("54-invitation")
    if query("SELECT id FROM business.members"):
        raise SystemExit("something was sent before Continue")
    scroll_to("Continue")
    tap("Continue")
    wait_for("Tell Sample Studio who you are")
    tap_node(next(n for n in screen() if n["class"] == "android.widget.EditText"))
    time.sleep(2)
    shell("input text 'Sam%sExample'")
    picture("55-who-you-are")
    scroll_to("Continue")
    tap("Continue")
    wait_for("Connected", 180)
    picture("56-joined")
    member = "SELECT person_id FROM business.members"
    joined = int(query("SELECT (extract(epoch FROM joined_at) * 1000)::bigint FROM business.members")[0])
    mine = {r for r in phone if r[1] >= joined - 30 * 86_400_000}
    for name in ("WeightRecord", "ExerciseSessionRecord"):
        starts = sorted(str(r[1]) for r in mine if r[0] == name)
        if not starts:
            raise SystemExit(f"nothing of {name} to send")
        wait_for_rows(
            "SELECT round(extract(epoch FROM start_ts) * 1000)::bigint AS at FROM records JOIN external_types USING (external_type_id) "
            f"WHERE deleted_at IS NULL AND name = '{name}' AND user_id IN ({member}) ORDER BY at", starts, name,
        )
        print(f"  business: the {len(starts)} {name} of the last 30 days")
    scroll_to("Leave")
    tap("Leave")
    wait_for("Leave Sample Studio.")
    # The page's own button is behind the question.
    tap_node([n for n in screen() if n["text"] == "Leave"][-1])
    wait_for_rows("SELECT state FROM business.members", ["left"], "leaving")
    # One that was left is off the list at once.
    wait_for("Add a Connection")


def step_collect() -> None:
    """Asks through the PulsHealth server, answers as the same person and stops. Signs in through the browser once."""
    # Nothing from before the request is sent.
    seed("now")
    ask_for_weight()
    tap("Sync")
    tap("Server")
    tap("PulsHealth server")
    scroll_to("Create Link")
    tap("Create Link")
    in_browser("Use this account", until=("Your request is ready",))
    open_address(make_link("https://app\\.pulshealth\\.com/collect/"))
    wait_for("What they get", 60)
    picture("58-collect")
    if query("SELECT id FROM collections.enrollments"):
        raise SystemExit("something was sent before Continue")
    scroll_to("Continue")
    tap("Continue")
    wait_for("Connected", 180)
    since = int(query("SELECT start_ms FROM collections.enrollments")[0])
    starts = sorted(str(r[1]) for r in on_phone(maps=False) if r[0] == "WeightRecord" and r[1] >= since)
    if not starts:
        raise SystemExit("no weight to send")
    open_app()
    wait_for_rows("SELECT payload->>'start' AS first FROM collections.records ORDER BY first", starts, "PulsHealth server")
    print(f"  PulsHealth server: the {len(starts)} weights since the request's first day")
    picture("59-sharing")
    scroll_to("Stop Sharing")
    tap("Stop Sharing")
    wait_for("Stop sharing.")
    tap_node([n for n in screen() if n["text"] == "Stop Sharing"][-1])
    scroll_to("Remove from This List")
    wait_for_rows("SELECT status FROM collections.enrollments", ["stopped"], "stopping")


def step_links() -> None:
    """A setup link adds a second connection, and a one-time link leaves none."""
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 8090), Receiver)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    asks = {"types": "HKQuantityTypeIdentifierBodyMass,HKWorkoutTypeIdentifier", "workouts": "routes"}
    # A map that was allowed once is not allowed for another server.
    phone = on_phone(maps=all_maps)
    midnight = int(shell("date -d \"$(date +%Y-%m-%d) 00:00:00\" +%s")) * 1000
    recent = {r for r in phone if r[1] >= midnight - 30 * 86_400_000}

    friend = "5ea4d000-0000-4000-8000-0000000000aa"
    # The link also asks for a daily value, which needs access of its own.
    grant(APP, "READ_STEPS")
    open_link("pair", friend, **asks, daily="HKQuantityTypeIdentifierStepCount", name="Sam", message="For your training plan")
    if Receiver.got:
        raise SystemExit("something was sent before Continue")
    picture("10-setup-link")
    scroll_to("Continue")
    tap("Continue")
    wait_for_run("manual")
    if (found := Receiver.of(friend)) != recent:
        raise SystemExit(f"the setup link sent {len(found)} records, not the last 30 days' {len(recent)}")
    print(f"  setup link: the {len(recent)} records of the last 30 days")
    # The new connection's page, not the list.
    wait_for("Sync Now")
    open_app()
    picture("11-two-servers")

    once = "5ea4d000-0000-4000-8000-0000000000bb"
    first, last = (time.strftime("%Y-%m-%d", time.gmtime(midnight / 1000 - days * 86_400)) for days in (60, 2))
    open_link("once", once, **asks, **{"from": first, "to": last})
    picture("12-one-time-link")
    scroll_to("Continue")
    tap("Continue")
    wait_for("Sent, and finished", 120)
    picture("13-copy-sent")
    tap("Done")
    wait_for("Connection history")
    picture("14-connections")
    wanted = {r for r in phone if midnight - 60 * 86_400_000 <= r[1] < midnight - 86_400_000}
    if (found := Receiver.of(once)) != wanted:
        raise SystemExit(f"the one-time link sent {len(found)} records, not {len(wanted)}")
    print(f"  one-time link: {len(wanted)} records, and no connection")


def scroll_to(pattern: str) -> None:
    for _ in range(6):
        if find(pattern, nodes := screen()):
            return
        shell("input swipe 500 1700 500 700 300")
        time.sleep(1)
    raise SystemExit(f"no {pattern!r} further down; the screen has {[n['text'] for n in nodes if n['text']]}")


def step_explore() -> None:
    """The charts, from what the phone's own Health Connect answers."""
    open_app()
    tap("Explore")
    tap("Body")
    tap("Weight")
    for text in ("Daily average", "Average", "Range", "Median"):
        wait_for(text, 60)
    if find("Health Connect didn.t answer.*", screen()):
        raise SystemExit("a chart could not be read")
    picture("15-weight")
    tap("1 year")
    wait_for("Weekly average", 60)
    picture("16-weight-year")
    scroll_to("Usually every")
    wait_for("Usually every")
    shell("input keyevent BACK")
    wait_for("Body")
    scroll_to("Workouts")
    tap("Workouts")
    if not find("Time per week", screen()):
        # The category opens in place first when it holds more than workouts.
        scroll_to("Workouts")
        shell("input swipe 500 1700 500 1300 300")
        time.sleep(1)
        row = [node for node in screen() if node["text"] == "Workouts"][-1]
        left, top, right, bottom = map(int, re.findall(r"\d+", row["bounds"]))
        shell(f"input tap {(left + right) // 2} {(top + bottom) // 2}")
    wait_for("By activity", 60)
    scroll_to("Recent workouts")
    wait_for("Recent workouts")
    picture("17-workouts")
    shell("input keyevent BACK")


def step_calories() -> None:
    """Explore shows the calories that were recorded, without what Health Connect adds for a body at rest."""
    now, day = datetime.datetime.now(ZoneInfo(shell("getprop persist.sys.timezone").strip() or "GMT")), datetime.timedelta(days=1)
    first = (now - 45 * day).timestamp() * 1000
    days: dict[datetime.date, dict[str, float]] = {}
    for r in read("readings", 31, metric="total_energy"):
        if r["start"] >= first:
            date = datetime.datetime.fromtimestamp(r["start"] / 1000, now.tzinfo).date()
            sources = days.setdefault(date, {})
            source = json.dumps(r["source"], sort_keys=True)
            sources[source] = sources.get(source, 0) + r["value"]
    shell(f"am force-stop {APP}")
    open_app()
    tap("Explore")
    wait_for("Activity")
    if not find("Steps", screen()):
        tap("Activity")
    scroll_to("Total Calories")
    tap("Total Calories")
    try:
        chart = wait_for("Total Calories, Daily total, from .*", 60)["content-desc"]
    except SystemExit:
        # Android 14 lets an app read less, and the steps before this one used it up.
        if not (first_health_connect() and find("Try Again", screen())):
            raise
        print("  busy; again in 5 minutes")
        time.sleep(300)
        tap("Try Again")
        chart = wait_for("Total Calories, Daily total, from .*", 60)["content-desc"]
    picture("24-calories")
    # The first day of the window depends on the app, and a day there may be a short one.
    wanted = [max(sources.values()) for date, sources in days.items() if date >= now.date() - 30 * day]
    inside = [max(sources.values()) for date, sources in days.items() if date >= now.date() - 28 * day]
    lowest, highest = (float(n.replace(",", "")) for n in re.findall(r"\d[\d,]*(?:\.\d+)?", chart))
    print(f"  {chart!r}; recorded on {len(wanted)} days, from {min(wanted):.1f} to {max(wanted):.1f}")
    if not (min(wanted) - 1 <= lowest <= min(inside) + 1 and max(inside) - 1 <= highest <= max(wanted) + 1):
        raise SystemExit("Explore shows other calories than were recorded")


def step_dense() -> None:
    """How long a page takes with a year of heart rate, one reading a minute."""
    grant(SEEDER, "READ_HEART_RATE", "WRITE_HEART_RATE")
    grant(APP, "READ_HEART_RATE", "READ_HEALTH_DATA_HISTORY")
    seed("dense", 600)
    shell(f"am force-stop {APP}")
    shell("logcat -c")
    open_app()
    tap("Explore")
    tap("Heart")
    tap("Heart Rate")
    end = time.time() + 120 * SLOW
    while not all(card in shell("logcat -d -v raw -s Explore") for card in (" values ", " range ", " recorded ")) and time.time() < end:
        time.sleep(1)
    picture("18-dense")
    log = timed_year("the first visit")
    picture("19-dense-year")
    shell("input keyevent BACK")
    tap("Heart Rate")
    log += timed_year("the second visit")
    shell(f"am force-stop {APP}")
    open_app()
    tap("Explore")
    # The app remembers that Heart is open.
    tap("Heart Rate")
    log += timed_year("after closing the app")
    # A chart draws its newest part first and may take longer to fill in.
    lines = log.splitlines()
    seen = {line.split(": first ")[0] for line in lines if ": first " in line}
    waits = [line for line in lines if re.search(r": (first )?\d+ ms", line) and (": first " in line or line.split(": ")[0] not in seen)]
    for line in waits:
        # The cards below the chart go through every reading of the month.
        most = 8_000 if " values " in line else 15_000
        if int(re.search(r"(\d+) ms", line).group(1)) > most * SLOW:
            raise SystemExit(f"a card was empty for longer than {most / 1_000:.0f} seconds: {line}")


def timed_year(visit: str) -> str:
    """Opens the year on a type's page, and returns what the app logged until it was complete."""
    tap("1 year")
    waited = False
    end = time.time() + 120 * SLOW
    while not re.search(r"values YEAR.*: \d+ ms", log := shell("logcat -d -v raw -s Explore")) and time.time() < end:
        # Two years of readings one after the other can use up what Android 14 allows.
        if first_health_connect() and not waited and (again := find("Try Again", screen())):
            print("  busy; again in 5 minutes")
            time.sleep(300)
            tap_node(again)
            waited, end = True, time.time() + 120 * SLOW
        time.sleep(1)
    shell("logcat -c")
    print(f"  {visit}\n    " + log.strip().replace("\n", "\n    "))
    if not re.search(r"values YEAR.*: \d+ ms", log):
        raise SystemExit(f"the year was not complete after 2 minutes; the screen has {[n['text'] for n in screen() if n['text']]}")
    return log + "\n"


def step_pro() -> None:
    open_app()
    tap("Settings")
    tap("PulsHealth Pro")
    wait_for("Plans")
    picture("7-pro")
    shell("input keyevent BACK")


def step_sheet() -> None:
    """Android's own permission screens, as a person meets them the first time."""
    step_connect()
    tap("Allow Health Access")
    wait_for("Your Health Data")
    picture("8-before-the-sheet")
    tap("Continue")
    for number in range(1, 6):
        time.sleep(5 * SLOW)
        nodes = screen()
        show_screen()
        if find("Sync Now", nodes):
            break
        picture(f"8-sheet-{number}")
        if find("Get started", nodes):
            tap("Get started")
            continue
        if find("Allow all", nodes):
            tap("Allow all")
        # Older data and background reading come as a second question, each with a switch.
        for switch in ("Access past data", "Access data in the background"):
            if find(switch, nodes):
                tap(switch)
        tap("Allow")
    # The first run reads weeks of every type; this waits until it is over.
    wait_for_run("manual", 600, tapping="Sync Now")
    # The server has the maps from before the app was cleared.
    compare(maps=True, waiting=True)
    picture("9-first-sync")


def first_health_connect() -> bool:
    """Android 14's own, before any update: without older data and background access."""
    return shell("getprop ro.build.version.sdk").strip() == "34"


def step_background() -> None:
    """The hourly job, started now, with the app off screen."""
    grant(APP, "READ_HEALTH_DATA_IN_BACKGROUND")
    seed("auto")
    shell("input keyevent HOME")
    jobs = shell("dumpsys jobscheduler")
    job = re.search(rf"JOB (?:(\S+?):|#)u\w+/(\d+): .*{re.escape(APP)}/androidx.work", jobs)
    if not job:
        ours = [line.strip() for line in jobs.splitlines() if "JOB " in line and "puls" in line]
        raise SystemExit(f"no background job is scheduled: {ours[:5]}")
    place = f"-n {job.group(1)}" if job.group(1) else ""
    # Its next run is an hour away, and WorkManager keeps to that even when the
    # job is forced, so the phone's clock goes ahead.
    adb("root")
    adb("wait-for-device")
    shell("settings put global auto_time 0; date @$(($(date +%s) + 7200))")
    print("  the job:", shell(f"cmd jobscheduler run -f {place} {APP} {job.group(2)}").strip())
    try:
        wait_for_run("periodic")
    except SystemExit:
        if not first_health_connect():
            raise
        print("  this Health Connect lets no app read in the background")
        shell("logcat -c")
        sync()
    compare(maps=True, waiting=True)


def step_night() -> None:
    """Hours with the screen off, on battery, and nobody opening the app: a new reading an hour still has to arrive."""
    step_connect()
    # The app looks at its access again when it comes back to the screen.
    seed("now")
    grant(APP, "READ_WEIGHT", "READ_EXERCISE", "READ_HEALTH_DATA_HISTORY", "READ_HEALTH_DATA_IN_BACKGROUND")
    sync()
    compare(maps=True, waiting=True)
    shell("dumpsys battery unplug")
    began, runs = time.time(), []
    for hour in range(5):
        before = len(on_server())
        arrived = None
        if hour < 4:
            # This clears the log.
            seed("now")
        added = time.time()
        shell("input keyevent HOME; input keyevent KEYCODE_SLEEP")
        while time.time() - began < (hour + 1) * 3_500:
            time.sleep(60)
            if hour < 4 and arrived is None and len(on_server()) > before:
                arrived = round((time.time() - added) / 60)
        new = re.findall(r"PulsSync *: (.*)", shell("logcat -d -s PulsSync"))
        if hour == 4:
            new = new[len(runs[-1]):]
        runs.append(new)
        doze = shell("dumpsys deviceidle get light; dumpsys deviceidle get deep").split()
        bucket = shell(f"am get-standby-bucket {APP}").strip()
        print(f"  hour {hour + 1}: arrived after {arrived} minutes, doze {doze}, bucket {bucket}, runs {new}", flush=True)
    if any(not run.startswith("periodic") for new in runs for run in new):
        raise SystemExit("something other than the hourly job synced")
    # The seeder may read only while it is on screen.
    shell("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard")
    compare(maps=True, waiting=True)


def step_autodelete() -> None:
    """Android can delete old data by itself. This finds out whether apps are told; either answer passes."""
    if first_health_connect():
        # Its page looks different, and what it deletes is older than what is compared.
        print("  skipped: this Health Connect tells no app of it")
        return
    before = on_phone(False)
    shell("am start -a android.health.connect.action.HEALTH_HOME_SETTINGS")
    for text in ("Manage data", "Auto-delete", "After 3 months", "Set auto-delete"):
        time.sleep(3)
        show_screen()
        scroll_to(text)
        tap(text)
    time.sleep(3)
    show_screen()
    # What deletes is a job that runs once a day.
    jobs = re.findall(r"JOB (?:(\S+?):|#)(\S+)/(\d+): .*(?i:healthconnect|healthfitness)", shell("dumpsys jobscheduler"))
    print(f"  Health Connect's jobs: {jobs}")
    for namespace, _, number in jobs:
        shell(f"cmd jobscheduler run -f {f'-n {namespace}' if namespace else ''} android {number}")
    end = time.time() + 60 * SLOW
    while len(after := on_phone(False)) == len(before) and time.time() < end:
        time.sleep(5)
    if len(after) == len(before):
        raise SystemExit("Android deleted nothing")
    print(f"  Android deleted {len(before) - len(after)} of {len(before)} records")
    sync()
    print(f"  the server has {len(on_server())} of them; {'apps are not told' if len(on_server()) >= len(before) else 'apps are told'}")


STEPS = ["connect", "seed", "history", "changes", "killed", "maps", "links", "explore", "pro", "types", "sample", "aggregates", "calories", "background", "sheet", "dense", "autodelete"]
# Needs e2e/website.sh, and an emulator that nothing was synced from.
ALONE = ["signin", "requests", "collect", "night"]

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--pictures", type=pathlib.Path)
    parser.add_argument("--sample", type=pathlib.Path, help="what scripts/demo-data/records.py --out wrote")
    parser.add_argument("steps", nargs="*", help=f"{' '.join(STEPS + ALONE)}")
    options = parser.parse_args()
    pictures = options.pictures
    sample = options.sample
    failed = []
    for name in options.steps or STEPS:
        print(name, flush=True)
        try:
            globals()[f"step_{name}"]()
        except (SystemExit, OSError, subprocess.TimeoutExpired) as problem:
            print(f"  FAILED: {problem}", flush=True)
            failed.append(name)
    if failed:
        raise SystemExit(f"failed: {', '.join(failed)}")
    print("passed")
