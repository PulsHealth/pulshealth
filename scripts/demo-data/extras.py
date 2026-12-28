#!/usr/bin/env python3
"""Invented ECG results, medication doses and moods for the reviewer account.

sample.py's person has none, and Anthropic's reviewers try every tool. Lives
beside scripts/demo-data/load.py (or give its folder in DEMO_DATA) and sends
through it. The same day always gives the same readings and UUIDs, so sending
a window again changes nothing.

  extras.py --user <uuid> --token-file token --zone America/Los_Angeles --days 182
"""
import argparse, datetime as dt, json, os, random, sys, uuid
from zoneinfo import ZoneInfo

sys.path.insert(0, os.environ.get("DEMO_DATA", os.path.dirname(os.path.abspath(__file__))))
import load

MOODS = [  # valence, label, associations
    (0.62, "happy", ["family", "friends"]), (0.48, "calm", ["selfCare"]), (0.55, "satisfied", ["work"]),
    (0.71, "proud", ["fitness"]), (0.35, "content", ["hobbies"]), (0.12, "indifferent", []),
    (-0.22, "stressed", ["work"]), (-0.31, "drained", ["work", "health"]), (-0.15, "worried", ["money"]),
    (-0.42, "frustrated", ["tasks"]), (0.41, "relieved", ["work"]), (0.66, "excited", ["travel"]),
]
MEDS = [("Vitamin D3", "1000", "IU", 8, 5), ("Magnesium glycinate", "200", "mg", 21, 40)]


def classify(v):
    for limit, name in ((-0.7, "veryUnpleasant"), (-0.4, "unpleasant"), (-0.1, "slightlyUnpleasant"),
                        (0.1, "neutral"), (0.4, "slightlyPleasant"), (0.7, "pleasant")):
        if v <= limit:
            return name
    return "veryPleasant"


def day(date, tz, user, now):
    rng = random.Random(f"{user}/{date}")
    ident = lambda key: str(uuid.uuid5(uuid.UUID(user), f"extras/{date}/{key}")).upper()

    def at(hour, minute):
        return int(dt.datetime.combine(date, dt.time(hour, minute, rng.randrange(60)), tz).timestamp() * 1000)

    out = []

    def add(key, type_, kind, start, end, source, detail):
        if end <= now:
            out.append({"uuid": ident(key), "type": type_, "kind": kind, "start": start, "end": end,
                        "sourceName": source, kind: detail})

    for name, dose, unit, hour, minute in MEDS:
        due = int(dt.datetime.combine(date, dt.time(hour, minute), tz).timestamp() * 1000)
        roll, late = rng.random(), max(0, int(rng.gauss(14, 18)))
        if roll < 0.06:  # forgotten: nothing was logged
            continue
        start = due + late * 60_000 + rng.randrange(60_000)
        add(name, "HKMedicationDoseEventTypeIdentifierMedicationDoseEvent", "medicationDose", start, start, "iPhone",
            {"medication": name, "medicationID": str(uuid.uuid5(uuid.UUID(user), name)),
             "status": "skipped" if roll < 0.12 else "taken", "scheduledAt": due,
             "doseQuantity": float(dose), "doseUnit": unit})
    if rng.random() < 0.45:
        base, label, about = rng.choice(MOODS)
        v = round(max(-1, min(1, base + rng.gauss(0, 0.08))), 2)
        start = at(rng.randrange(11, 21), rng.randrange(60))
        add("mood", "HKDataTypeIdentifierStateOfMind", "stateOfMind", start, start, "iPhone",
            {"kind": "dailyMood" if rng.random() < 0.3 else "momentaryEmotion", "valence": v,
             "valenceClassification": classify(v), "labels": [label], "associations": about})
    if rng.random() < 0.06:
        start = at(rng.randrange(7, 22), rng.randrange(60))
        poor = rng.random() < 0.15
        add("ecg", "HKDataTypeIdentifierElectrocardiogram", "ecg", start, start + 30_000, "Apple Watch",
            {"classification": "inconclusivePoorReading" if poor else "sinusRhythm",
             "averageHeartRateBpm": None if poor else float(rng.randrange(54, 76)),
             "samplingFrequencyHz": 512.0, "symptomsStatus": "none", "voltagesUV": []})
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--user", required=True)
    ap.add_argument("--url", default="http://127.0.0.1:8080")
    ap.add_argument("--token-file")
    ap.add_argument("--zone", required=True)
    ap.add_argument("--days", type=int, required=True)
    ap.add_argument("--dry-run", metavar="FILE")
    a = ap.parse_args()
    a.user = str(uuid.UUID(a.user))
    tz = ZoneInfo(a.zone)
    now = dt.datetime.now(tz)
    samples = [s for n in range(a.days) for s in
               day(now.date() - dt.timedelta(days=n), tz, a.user, now.timestamp() * 1000)]
    if not samples:
        return
    # One batch, with load.py's header; its closing aggregates batch would be empty.
    bid, body = load.batches(samples, [], [], [], [], None, "backfill" if a.days > 7 else "incremental")[0]
    if a.dry_run:
        open(a.dry_run, "w").write(body)
        return
    token = open(a.token_file).read().strip()
    print(json.dumps(load.post(a.url.rstrip("/") + "/v1/batches", token, a.user, bid, body)), file=sys.stderr)


if __name__ == "__main__":
    main()
