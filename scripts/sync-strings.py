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
import re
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


def comment_after(source, line, column):
    """The comment of the call whose text starts here, or None. Swift hands Xcode
    the comments of Foundation's own String(localized:) only, not of the apps'
    (Localized.swift)."""
    lines = source.split("\n")
    # Columns count bytes.
    at = len("\n".join(lines[:line - 1])) + (line > 1) + len(lines[line - 1].encode()[:column - 1].decode(errors="ignore"))
    literal = re.compile(r'"""(?:\\.|[^\\])*?"""|"(?:\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)|\\.|[^"\\\n])*"', re.S)
    depth, label = 0, None
    while at < len(source):
        if match := literal.match(source, at):
            if label and depth == 0:
                try:
                    return json.loads(match[0])
                except ValueError:
                    return None
            at = match.end()
            continue
        if depth == 0 and (match := re.compile(r"\bcomment:\s*").match(source, at)):
            label, at = True, match.end()
            continue
        depth += {"(": 1, "[": 1, "{": 1, ")": -1, "]": -1, "}": -1}.get(source[at], 0)
        if depth < 0:
            return None
        at += 1
    return None


def with_comments(stringsdata, folder):
    """Copies of the extracted texts with every comment in them."""
    folder.mkdir()
    copies = []
    for number, path in enumerate(stringsdata):
        data = json.loads(path.read_text())
        source = Path(data["source"]).read_text() if Path(data["source"]).exists() else ""
        for rows in data["tables"].values():
            for row in rows:
                if source and not row.get("comment") and (place := row.get("location")):
                    row["comment"] = comment_after(source, place["startingLine"], place["startingColumn"]) or ""
        copies.append(folder / f"{number}-{path.name}")
        copies[-1].write_text(json.dumps(data, ensure_ascii=False))
    return copies


def sync(catalog, sources):
    before = json.loads(catalog.read_text())["strings"]
    # Another table than Localizable is kept by hand (HealthTypes, InfoPlist).
    subprocess.run(["xcrun", "xcstringstool", "sync", str(catalog),
                    *[part for source in sources for part in ("--stringsdata", str(source))]], check=True)
    # Xcode numbers the placeholders of a new English text and leaves it "new".
    # It is the text itself, so there is nothing to translate.
    text = json.loads(catalog.read_text())
    for key, entry in text["strings"].items():
        # The tool also sorts the plural forms; what is the same stays as it was.
        if entry.get("localizations") == (old := before.get(key, {}).get("localizations")) and old:
            entry["localizations"] = old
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
                sync(work, with_comments(texts(derived, target), work.parent / "texts"))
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
