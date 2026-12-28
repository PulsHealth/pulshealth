import datetime as dt
import os
import sys
import unittest
from zoneinfo import ZoneInfo

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import extras

USER = "00000000-0000-4000-8000-000000000042"
TZ = ZoneInfo("America/Los_Angeles")
NOW = dt.datetime(2026, 7, 1, tzinfo=TZ).timestamp() * 1000


class ExtrasTests(unittest.TestCase):
    def days(self, n, now=NOW):
        return [s for i in range(n) for s in extras.day(dt.date(2026, 6, 30) - dt.timedelta(days=i), TZ, USER, now)]

    def test_every_kind_is_there_and_a_resend_is_the_same(self):
        first = self.days(120)
        self.assertEqual({s["kind"] for s in first}, {"medicationDose", "stateOfMind", "ecg"})
        self.assertEqual(first, self.days(120))
        self.assertEqual(len(first), len({s["uuid"] for s in first}))

    def test_nothing_from_the_future(self):
        noon = dt.datetime(2026, 6, 30, 12, tzinfo=TZ).timestamp() * 1000
        self.assertTrue(all(s["end"] <= noon for s in self.days(3, noon)))


if __name__ == "__main__":
    unittest.main()
