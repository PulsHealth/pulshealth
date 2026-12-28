#!/usr/bin/env python3
"""Bring the String Catalogs up to date with the code, as Xcode does when it
builds. Needs a Mac with Xcode (DEVELOPER_DIR selects one).

    scripts/sync-strings.py           # add new texts, remove unused ones
    scripts/sync-strings.py --check   # change nothing; fail when out of date
"""

import argparse
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
# Scheme, then the targets whose texts it compiles, each with its catalog.
APPS = {
    "PulsHealth": {
        "PulsHealth": "PulsHealth/Sources/Resources/Localizable.xcstrings",
        "PulsHealthSync": "PulsHealthSync/Sources/PulsHealthSync/Resources/Localizable.xcstrings",
    },
    "PulsHealthShare": {"PulsHealthShare": "PulsHealth/Share/Sources/Localizable.xcstrings"},
}


def build(scheme, derived):
    command = ["xcodebuild", "build", "-scheme", scheme, "-destination", "generic/platform=iOS Simulator",
               "-derivedDataPath", str(derived), "ARCHS=" + platform.machine(), "CODE_SIGNING_ALLOWED=NO",
               "SWIFT_EMIT_LOC_STRINGS=YES"]
    result = subprocess.run(command, cwd=ROOT / "PulsHealth", capture_output=True, text=True)
    if result.returncode:
        errors = [line for line in result.stdout.splitlines() if " error: " in line]
        sys.exit("\n".join(dict.fromkeys(errors)) or result.stdout[-3000:] + result.stderr[-1000:])


def texts(derived, target):
    """The .stringsdata files of a target: Debug, one architecture."""
    # <project>.build/<configuration>/<target>.build/…
    intermediates = derived / "Build/Intermediates.noindex"
    found = [path for path in intermediates.glob("*.build/*/*.build/**/*.stringsdata")
             if path.relative_to(intermediates).parts[2].removesuffix(".build").removesuffix("-t") == target]
    if not found:
        sys.exit(f"No extracted texts for {target} under {derived}")
    return found


def sync(catalog, sources):
    # Another table than Localizable is kept by hand (HealthTypes, InfoPlist).
    subprocess.run(["xcrun", "xcstringstool", "sync", str(catalog),
                    *[part for source in sources for part in ("--stringsdata", str(source))]], check=True)
    # Xcode numbers the placeholders of a new English text and leaves it "new".
    # It is the text itself, so there is nothing to translate.
    text = json.loads(catalog.read_text())
    for entry in text["strings"].values():
        unit = entry.get("localizations", {}).get("en", {}).get("stringUnit", {})
        if unit.get("state") == "new":
            unit["state"] = "translated"
    catalog.write_text(json.dumps(text, ensure_ascii=False, indent=2, separators=(",", " : ")) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--derived-data", type=Path, help="keep the build here, to make the next run faster")
    args = parser.parse_args()
    outdated = False
    with tempfile.TemporaryDirectory(prefix="pulshealth-strings-") as temporary:
        subprocess.run(["xcodegen", "generate", "--quiet"], cwd=ROOT / "PulsHealth", check=True)
        for scheme, targets in APPS.items():
            derived = (args.derived_data or Path(temporary)).resolve() / scheme
            build(scheme, derived)
            for target, name in targets.items():
                catalog = ROOT / name
                work = Path(temporary) / f"{target}-Localizable" / "Localizable.xcstrings"
                work.parent.mkdir()
                shutil.copy(catalog, work)
                sync(work, texts(derived, target))
                before, after = json.loads(catalog.read_text())["strings"], json.loads(work.read_text())["strings"]
                added = sorted(after.keys() - before.keys())
                gone = sorted(key for key in before if key not in after or (
                    after[key].get("extractionState") == "stale" != before[key].get("extractionState")))
                print(f"{name}: {len(after)} texts, {len(added)} new, {len(gone)} unused")
                if args.check:
                    for key in added:
                        print(f"  + {key!r}")
                    for key in gone:
                        print(f"  - {key!r}")
                    outdated |= bool(added or gone)
                elif work.read_bytes() != catalog.read_bytes():
                    shutil.copy(work, catalog)
    if outdated:
        print("Run scripts/sync-strings.py", file=sys.stderr)
    return int(outdated)


if __name__ == "__main__":
    os.environ.setdefault("NSUnbufferedIO", "YES")
    sys.exit(main())
