"""The invented person: always the same, plausible, and on real ground."""
import datetime as dt
import math
import statistics
import unittest

import load
import records
import sample
from build_pack import C, Q
from paths import M_LAT, ROUTES, Street

PACK = sample.sample(days=28, seed=20)


def by_day(name):
    out = {}
    for t, _s, day, _sec, _dur, value, _md in PACK["quantity"]:
        if PACK["types"][t] == Q + name:
            out.setdefault(day, []).append(value)
    return out


class SampleTests(unittest.TestCase):
    def test_same_seed_same_person(self):
        self.assertEqual(sample.sample(7, 3), sample.sample(7, 3))
        self.assertNotEqual(sample.sample(7, 3)["quantity"], sample.sample(7, 4)["quantity"])

    def test_values_are_plausible(self):
        beats = [v for values in by_day("HeartRate").values() for v in values]
        self.assertGreaterEqual(min(beats), 38)
        self.assertLessEqual(max(beats), sample.MAX_HR)
        self.assertTrue(3000 < statistics.median(sum(v) for v in by_day("StepCount").values()) < 15000)
        self.assertTrue(all(sum(v) <= 24 * 60 for v in by_day("AppleExerciseTime").values()))
        for t, _s, _d, _sec, dur, _v, *_ in PACK["category"]:
            if PACK["types"][t] == C + "SleepAnalysis":
                self.assertEqual(dur % 30, 0)

    def test_routes_stay_on_the_street(self):
        """Within GPS error of the drawn path, and the distance matches the points."""
        routed = [w for w in PACK["workouts"] if "route" in w]
        self.assertGreater(len(routed), 10)
        for w in routed:
            points = w["route"]
            nearest = min(self.off_path(r, points[len(points) // 3]) for r in ROUTES)
            self.assertLess(nearest, 15)
            self.assertTrue(all(0 <= a[0] < b[0] <= w["span"] for a, b in zip(points, points[1:])))

    @staticmethod
    def off_path(route, point):
        path = Street(route)
        return min(math.dist((0, 0), ((path.at(d)[0] - point[1]) * M_LAT, (path.at(d)[1] - point[2]) * path.m_lon))
                   for d in range(0, int(path.length), 5))

    def test_health_connect_accepts_the_records(self):
        tl = load.Timeline(PACK, "America/New_York", None)
        first = tl.epoch + dt.timedelta(days=7)
        lines, routes, totals = records.convert(PACK, tl, tl.midnight_ms(first), tl.midnight_ms(first + dt.timedelta(days=14)))
        by_id = {line["record"]["id"]: line["record"] for line in lines}
        self.assertEqual(len(by_id), len(lines))
        for r in by_id.values():
            self.assertLessEqual(r["start"], r["end"])
            for _field, start, end, _value in r["readings"]:
                self.assertTrue(r["start"] <= start <= end <= r["end"], r["type"])
        self.assertTrue(routes and totals)
        for line in routes:
            workout, points = by_id[line["route"]["id"]], line["route"]["points"]
            self.assertTrue(workout["start"] <= points[0][0] and points[-1][0] < workout["end"])
        nights = [r for r in by_id.values() if r["type"] == "SleepSessionRecord"]
        for r in nights:
            self.assertTrue(all(a[2] <= b[1] for a, b in zip(r["readings"], r["readings"][1:])))

    def test_no_stages_overlap_when_clocks_change(self):
        tl = load.Timeline(PACK, "America/New_York", None)
        spring = tl.midnight_ms(dt.date(2026, 3, 1)), tl.midnight_ms(dt.date(2026, 3, 15))
        lines, _, _ = records.convert(PACK, tl, *spring)
        nights = [line["record"] for line in lines if line["record"]["type"] == "SleepSessionRecord"]
        self.assertGreaterEqual(len(nights), 13)
        for r in nights:
            self.assertTrue(all(a[2] <= b[1] for a, b in zip(r["readings"], r["readings"][1:])), r["start"])


if __name__ == "__main__":
    unittest.main()
