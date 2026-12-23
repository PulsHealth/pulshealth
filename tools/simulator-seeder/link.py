#!/usr/bin/env python3
"""link.py N TYPE[,TYPE...]: a setup link for demo server N with a made-up user N.
Types are HealthKit quantity names without the prefix: BodyMass,StepCount"""
import sys
from urllib.parse import quote

if len(sys.argv) != 3 or sys.argv[1] not in list("123456789"):
    sys.exit(__doc__)
n = int(sys.argv[1])
user = f"{str(n)*8}-{str(n)*4}-4{str(n)*3}-8{str(n)*3}-{str(n)*12}"
types = ",".join("HKQuantityTypeIdentifier" + t for t in sys.argv[2].split(",") if t)
print(f"puls://pair?url={quote(f'http://localhost:410{n}', safe='')}"
      f"&token=demo-token-made-up-0123456789abcdef&user={user}&types={types}")
