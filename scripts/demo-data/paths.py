"""The streets and trails of routes.json, walked by distance.

© OpenStreetMap contributors, from Overture Maps (ODbL); README.md has the rest.
"""

from __future__ import annotations

import bisect
import json
import math
from pathlib import Path

ROUTES = {r["id"]: r for r in json.loads((Path(__file__).parent / "routes.json").read_text())}
M_LAT = 111_200.0


class Street:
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


def nearest(mode, metres):
    """The route that comes closest to a distance; short ones may be done twice or more."""
    def off(r):
        rounds = max(1, round(metres / r["meters"]))
        return abs(rounds * r["meters"] - metres) + 400 * (rounds - 1)
    # Round trips only: a way to work has another end.
    return min((r for r in ROUTES.values() if r["mode"] == mode and r["points"][0][:2] == r["points"][-1][:2]), key=off)["id"]
