#!/usr/bin/env python3
"""Runs the real app on an emulator against a real server and compares records.

    PULS_TOKEN=… PULS_API_TOKEN=… e2e/run.py [--pictures DIR] [step …]

Needs both debug apps installed, ingest on port 8080 and the product API on 8081
of this computer, and an empty server. Without steps, all of them run in order.
"""

import argparse
import json
import os
import pathlib
import re
import subprocess
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

ADB = os.environ.get("ADB", "adb")
APP, SEEDER = "com.pulshealth.app", "com.pulshealth.seeder"
USER = "5ea4d000-0000-4000-8000-000000000001"
READ = "android.permission.health."
SLOW = float(os.environ.get("E2E_PATIENCE", "1"))
pictures: pathlib.Path | None = None


def adb(*arguments: str, binary: bool = False):
    result = subprocess.run([ADB, *arguments], capture_output=True, timeout=300 * SLOW)
    return result.stdout if binary else result.stdout.decode()


def shell(command: str) -> str:
    return adb("shell", command)


def screen() -> list[dict]:
    shell("rm -f /sdcard/ui.xml; uiautomator dump /sdcard/ui.xml")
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
    left, top, right, bottom = map(int, re.findall(r"\d+", wait_for(pattern, seconds)["bounds"]))
    shell(f"input tap {(left + right) // 2} {(top + bottom) // 2}")


def picture(name: str) -> None:
    if not pictures:
        return
    for look, night in ("dark", "yes"), ("light", "no"):
        shell(f"cmd uimode night {night}")
        time.sleep(3)
        (pictures / f"{name}-{look}.png").write_bytes(adb("exec-out", "screencap", "-p", binary=True))


def seed(action: str) -> None:
    shell("logcat -c")
    shell(f"am start -n {SEEDER}/.SeederActivity --es do {action}")
    end = time.time() + 60 * SLOW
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
    records = list({r["uuid"]: r for r in read("records", 366)}.values())
    weights = {r["start"]: r["value"] for r in read("readings", 31, metric="weight")}
    found = set()
    for r in records:
        common = (r["type"], r["start"], r["end"], r["startOffset"])
        if r["type"] == "WeightRecord":
            found.add((*common, round(weights[r["start"]], 6)))
        else:
            points = len(api(f"records/{r['uuid']}")["route"] or [])
            found.add((*common, r["detail"]["title"], len(r["detail"]["laps"]), points))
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
            found.add((*common, r["title"], r["laps"], r["points"] if maps else 0))
    return found


def compare(maps: bool = False) -> None:
    phone, server = on_phone(maps), on_server()
    if phone != server:
        raise SystemExit(
            f"DIFFERENT: only on the phone {sorted(phone - server)[:5]}, only on the server {sorted(server - phone)[:5]}"
        )
    print(f"  the same {len(phone)} records on the phone and the server")


def open_app() -> None:
    shell(f"am start -n {APP}/.MainActivity")


def open_server() -> None:
    """The server's page, from wherever the app is."""
    open_app()
    end = time.time() + 60 * SLOW
    while time.time() < end:
        nodes = screen()
        if find("Sync Now|Allow Health Access", nodes):
            return
        if find(r"10\.0\.2\.2", nodes):
            tap(r"10\.0\.2\.2", 5)
        elif find("Connections", nodes):
            tap("Connections", 5)
        time.sleep(1)
    raise SystemExit(f"the server's page did not open; the screen has {[n['text'] for n in screen() if n['text']]}")


def sync() -> None:
    open_server()
    wait_for_run("manual", tapping="Sync Now")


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
                raise SystemExit("the sync failed")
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
    open_app()
    tap("Connections", 60)
    wait_for("Add a Connection")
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


def step_seed() -> None:
    grant(SEEDER, "READ_WEIGHT", "WRITE_WEIGHT", "READ_EXERCISE", "WRITE_EXERCISE", "WRITE_EXERCISE_ROUTE")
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
    shell(f"pm clear {APP}")
    step_connect()
    grant(APP, "READ_WEIGHT", "READ_EXERCISE", "READ_HEALTH_DATA_HISTORY")
    shell(f"am force-stop {APP}")
    open_server()
    tap("Sync Now")
    shell(f"am force-stop {APP}")
    shell("logcat -c")
    sync()
    compare()


def tap_in_row(row: str, button: str) -> None:
    """Taps the button that is level with a text, for a button there are several of."""
    wait_for(row)
    nodes = screen()
    _, top, _, bottom = map(int, re.findall(r"\d+", find(row, nodes)["bounds"]))
    for node in nodes:
        left, upper, right, lower = map(int, re.findall(r"\d+", node["bounds"]))
        if node["text"] == button and upper < bottom and lower > top:
            shell(f"input tap {(left + right) // 2} {(upper + lower) // 2}")
            return
    raise SystemExit(f"no {button!r} beside {row!r}")


def show_screen() -> None:
    print("  screen:", [n["text"] or n["content-desc"] for n in screen() if n["text"] or n["content-desc"]])


def step_maps() -> None:
    """Android itself asks about each map, and offers to allow all of them."""
    open_server()
    wait_for("Workout maps")
    picture("5-access")
    tap_in_row("Workout maps", "Allow")
    time.sleep(5 * SLOW)
    show_screen()
    picture("6-map-question")
    tap("(?i)(allow all|always allow).*")
    wait_for("Sync Now")
    sync()
    compare(maps=True)


def step_pro() -> None:
    open_app()
    tap("Settings")
    tap("PulsHealth Pro")
    wait_for("Plans")
    picture("7-pro")
    shell("input keyevent BACK")


def step_sheet() -> None:
    """Android's own permission screens, as a person meets them the first time."""
    shell(f"pm clear {APP}")
    step_connect()
    tap("Allow Health Access")
    wait_for("Your Health Data")
    picture("8-before-the-sheet")
    tap("Continue")
    for number in range(1, 4):
        time.sleep(5 * SLOW)
        nodes = screen()
        show_screen()
        if find("Sync Now", nodes):
            break
        picture(f"8-sheet-{number}")
        if find("Allow all", nodes):
            tap("Allow all")
        tap("Allow")
    compare()
    picture("9-first-sync")


def step_background() -> None:
    """The hourly job, started now, with the app off screen."""
    grant(APP, "READ_HEALTH_DATA_IN_BACKGROUND")
    seed("auto")
    shell("input keyevent HOME")
    job = re.search(rf"JOB #\S+?/(\d+): \S+ {re.escape(APP)}/androidx.work", shell(f"dumpsys jobscheduler {APP}"))
    if not job:
        raise SystemExit("no background job is scheduled")
    # Its next run is an hour away, and WorkManager keeps to that even when the
    # job is forced, so the phone's clock goes ahead.
    adb("root")
    adb("wait-for-device")
    shell("settings put global auto_time 0; date @$(($(date +%s) + 7200))")
    print("  the job:", shell(f"cmd jobscheduler run -f {APP} {job.group(1)}").strip())
    wait_for_run("periodic")
    compare(maps=True)


STEPS = ["connect", "seed", "history", "changes", "killed", "maps", "pro", "background", "sheet"]

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--pictures", type=pathlib.Path)
    parser.add_argument("steps", nargs="*")
    options = parser.parse_args()
    pictures = options.pictures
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
