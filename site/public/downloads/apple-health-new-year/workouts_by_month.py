#!/usr/bin/env python3
"""Count the workouts of one year, month by month, from Apple's own Health export.

    python3 workouts_by_month.py export.zip 2026

Takes the ZIP that Health creates, or the export.xml inside it. Reads the file on
this computer, sends nothing anywhere, and needs only Python 3.9 or newer.

Distance is left out on purpose: how it is stored differs between years and apps.
Two apps that both saved the same run make two workouts here. Look for that in the
list of apps at the end.
"""
import sys
import zipfile
from collections import Counter, defaultdict
from xml.etree.ElementTree import iterparse

MINUTES = {"min": 1, "s": 1 / 60, "sec": 1 / 60, "hr": 60}


def open_export(path):
    """The XML inside a ZIP, or the file itself."""
    if not zipfile.is_zipfile(path):
        return open(path, "rb")
    archive = zipfile.ZipFile(path)
    # The main file is the largest XML; the clinical one is named export_cda.xml.
    names = [n for n in archive.namelist() if n.endswith(".xml") and not n.endswith("_cda.xml")]
    if not names:
        sys.exit("No Health export found in this ZIP.")
    return archive.open(max(names, key=lambda n: archive.getinfo(n).file_size))


def read(stream, year):
    months, kinds, apps = defaultdict(lambda: [0, 0.0, set()]), Counter(), Counter()
    depth, root = 0, None
    for event, element in iterparse(stream, ("start", "end")):
        if event == "start":
            root = element if root is None else root
            depth += 1
            continue
        depth -= 1
        if element.tag == "Workout" and element.get("startDate", "").startswith(year + "-"):
            day = element.get("startDate")[:10]
            minutes = float(element.get("duration") or 0) * MINUTES.get(element.get("durationUnit", "min"), 1)
            month = months[day[:7]]
            month[0] += 1
            month[1] += minutes
            month[2].add(day)
            kinds[element.get("workoutActivityType", "Unknown").replace("HKWorkoutActivityType", "")] += 1
            apps[element.get("sourceName", "Unknown")] += 1
        if depth == 1:  # a finished record: forget it, so that a huge export fits in memory
            root.clear()
    return months, kinds, apps


def main():
    if len(sys.argv) != 3 or not (sys.argv[2].isdigit() and len(sys.argv[2]) == 4):
        sys.exit(__doc__)
    path, year = sys.argv[1:]
    with open_export(path) as stream:
        months, kinds, apps = read(stream, year)
    if not months:
        sys.exit(f"No workouts found in {year}.")
    print(f"{'Month':<9}{'Workouts':>9}{'Days':>6}{'Hours':>8}")
    for name in (f"{year}-{m:02}" for m in range(1, 13)):
        count, minutes, days = months.get(name, (0, 0, ()))
        print(f"{name:<9}{count:>9}{len(days):>6}{minutes / 60:>8.1f}")
    total = sum(m[0] for m in months.values())
    days = sum(len(m[2]) for m in months.values())
    hours = sum(m[1] for m in months.values()) / 60
    print(f"{'Total':<9}{total:>9}{days:>6}{hours:>8.1f}")
    print("\nBy activity: " + ", ".join(f"{k} {n}" for k, n in kinds.most_common()))
    print("By app or device: " + ", ".join(f"{k} {n}" for k, n in apps.most_common()))


if __name__ == "__main__":
    main()
