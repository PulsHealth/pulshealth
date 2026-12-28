#!/usr/bin/env python3
"""Write the English of HealthTypes.xcstrings: what the health data types,
their groups and their recorded values are called on screen.

    scripts/gen-health-type-strings.py           # rewrite it
    scripts/gen-health-type-strings.py --check   # change nothing; fail when out of date

The English comes from the files that already hold it, so there is no second
copy to edit. A translation stays as long as its English does; when that
changes, the translations are dropped and have to be made again.

Keys: name.<identifier>, title.<identifier> (a shorter name for a page's
title), desc.<identifier>, group.<key>, value.<raw name>, and
valuedesc.<English description>.
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "PulsHealthSync/Sources/PulsHealthSync/Resources/HealthTypes.xcstrings"
APP = ROOT / "PulsHealth/Sources"


def swift_pairs(source):
    """The `"identifier": "text"` pairs of a Swift dictionary or switch."""
    pairs = re.findall(r'"(HK\w+Identifier\w*)"\s*:\s*"((?:[^"\\]|\\.)*)"', source)
    return {key: text.replace('\\"', '"') for key, text in pairs}


def humanize(name):
    """`TypeKnowledge.humanize`, which reads the same names at run time."""
    if name == "hiit":
        return "HIIT"
    if "_" in name:
        return " ".join(word[:1].upper() + word[1:] for word in name.split("_"))
    words, current = [], ""
    for index, character in enumerate(name):
        if character.isupper() and current:
            previous = name[index - 1]
            following = name[index + 1] if index + 1 < len(name) else ""
            if previous.islower() or previous.isnumeric() or following.islower():
                words.append(current)
                current = ""
        current += character
    joined = " ".join(words + [current])
    return joined[:1].upper() + joined[1:]


def english():
    """{key: (text, comment)}"""
    vocabulary = json.loads((ROOT / "docs/protocol/catalog.json").read_text())
    knowledge = json.loads((APP / "Resources/knowledge.json").read_text())
    labels = {group["key"]: group["label"] for group in vocabulary["groups"]}
    names = {kind["identifier"]: kind["displayName"] for kind in vocabulary["types"]}
    texts = {}
    for kind in vocabulary["types"]:
        texts["name." + kind["identifier"]] = (
            kind["displayName"], f"Name of a kind of health data ({labels[kind['group']]}), as in Apple's Health app")
    for identifier, text in swift_pairs((APP / "Design/Formatting.swift").read_text()).items():
        texts["title." + identifier] = (
            text, f"Page title, at most about 22 letters: a shorter name for “{names[identifier]}”")
    for identifier, text in swift_pairs((APP / "Explore/TypeDescriptions.swift").read_text()).items():
        texts["desc." + identifier] = (text, f"What “{names[identifier]}” is, under the title of its page")
    for key, label in labels.items():
        texts["group." + key] = (label, "Group of kinds of health data")

    values = [value for identifier, article in sorted(knowledge.items()) if identifier in names
              for value in article.get("category_values") or []]
    raw = {value["name"]: "Value that Health recorded, such as a sleep stage or how bad a symptom was"
           for value in values if value.get("name")}
    raw |= dict.fromkeys(re.findall(r'\(\d+, "(\w+)"\)', (APP / "Explore/TypeKnowledge.swift").read_text()),
                         "Stage of menopause")
    mapper = (ROOT / "PulsHealthSync/Sources/PulsHealthSync/Serialization/SampleMapper.swift").read_text()
    for kind, comment in {"HKWorkoutActivityType": "Kind of workout", "HKStateOfMind.Kind": "Kind of mood entry",
                          "HKStateOfMind.Label": "A feeling that someone logged"}.items():
        body = mapper.split(f"extension {kind} {{")[1].split("\n}")[0]
        for name in re.findall(r'return "(\w+)"', body):
            raw.setdefault(name, comment)
    raw.setdefault("unknown", "A recorded value that this app does not know")
    for name, comment in raw.items():
        texts["value." + name] = (humanize(name), comment)
    for value in values:
        if value.get("description"):
            texts["valuedesc." + value["description"]] = (
                value["description"], f"Explains the recorded value “{humanize(value['name'])}”")
    return texts


def render(existing):
    strings = {}
    for key, (text, comment) in sorted(english().items()):
        old = existing.get(key, {}).get("localizations", {})
        kept = old if old.get("en", {}).get("stringUnit", {}).get("value") == text else {}
        strings[key] = {
            "comment": comment, "extractionState": "manual",
            "localizations": dict(sorted((kept | {"en": {"stringUnit": {"state": "translated", "value": text}}}).items())),
        }
    catalog = {"sourceLanguage": "en", "strings": strings, "version": "1.0"}
    return json.dumps(catalog, ensure_ascii=False, indent=2, separators=(",", " : "))


def main():
    current = CATALOG.read_text() if CATALOG.exists() else '{"strings": {}}'
    new = render(json.loads(current)["strings"])
    if "--check" in sys.argv:
        # Xcode orders and spaces the file its own way when it saves it.
        if json.loads(new) != json.loads(current):
            print("HealthTypes.xcstrings is out of date; run scripts/gen-health-type-strings.py", file=sys.stderr)
            return 1
        return 0
    CATALOG.write_text(new)
    print(f"{len(json.loads(new)['strings'])} texts")
    return 0


if __name__ == "__main__":
    sys.exit(main())
