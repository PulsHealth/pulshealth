#!/usr/bin/env python3
"""Check the String Catalogs (*.xcstrings) without a Mac.

Fails when a text lacks a translation for a supported language, has a
translation that is not marked as finished, lacks a plural form the language
needs, or has lost or changed a placeholder. Also checks that the permission
texts in the catalogs are the ones in PulsHealth/project.yml, and that the code
looks its texts, dates and numbers up in the language on screen (AppLanguage).

    scripts/check-strings.py            # every catalog, every supported language
    scripts/check-strings.py --missing de   # list what a language still lacks

Add a language to LANGUAGES once its translations are in.
"""

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = "en"
# The languages the apps ship in, besides the source.
LANGUAGES: list[str] = [
    "ar", "de", "es", "fr", "he", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "tr", "uk", "zh-Hans", "zh-Hant",
]

CATALOGS = [
    "PulsHealth/Sources/Resources/Localizable.xcstrings",
    "PulsHealth/Sources/Resources/InfoPlist.xcstrings",
    "PulsHealth/Share/Sources/Localizable.xcstrings",
    "PulsHealth/Share/Sources/InfoPlist.xcstrings",
    "PulsHealthSync/Sources/PulsHealthSync/Resources/Localizable.xcstrings",
    "PulsHealthSync/Sources/PulsHealthSync/Resources/HealthTypes.xcstrings",
]
# Which target of project.yml an InfoPlist catalog belongs to.
PLISTS = {
    "PulsHealth/Sources/Resources/InfoPlist.xcstrings": "PulsHealth",
    "PulsHealth/Share/Sources/InfoPlist.xcstrings": "PulsHealthShare",
}

# CLDR's cardinal plural forms, for whole numbers.
PLURALS = {
    "ar": {"zero", "one", "two", "few", "many", "other"},
    "he": {"one", "two", "other"},
    "pl": {"one", "few", "many", "other"},
    "ru": {"one", "few", "many", "other"},
    "uk": {"one", "few", "many", "other"},
    "ja": {"other"}, "ko": {"other"}, "zh-Hans": {"other"}, "zh-Hant": {"other"},
}
# Spanish, French, Italian and Portuguese also have "many", for a round million
# and up. Foundation falls back to "other" there.
DEFAULT_PLURALS = {"one", "other"}

PARAMETER = re.compile(r"\$\{\w+\}")
PLACEHOLDER = re.compile(r"%(?:(\d+)\$)?(#@\w+@|arg|[-+ 0#]*\d*(?:\.\d+)?(?:hh|h|ll|l|q|z|t|j)?[@diouxXfFeEgGcCsSaA]|%)")


def placeholders(text):
    """{position: type} of a format string; `%arg` stands for the plural's own number.

    `${name}` is a parameter in the summary of a Shortcuts action.
    """
    found, following = {name: "parameter" for name in PARAMETER.findall(text)}, 0
    for match in PLACEHOLDER.finditer(text):
        position, kind = match.groups()
        if kind == "%":
            continue
        if kind == "arg":
            found["arg"] = "arg"
            continue
        if position:
            index = int(position)
        else:
            following += 1
            index = following
        if kind.startswith("#@"):
            found[index] = kind
        else:
            found[index] = re.sub(r"[-+ 0#]*\d*(?:\.\d+)?", "", kind[:-1]) + kind[-1]
    return found


def leaves(localization, path=()):
    """Every (path, unit) under a localization: plural and device variations alike."""
    if "stringUnit" in localization:
        yield path, localization["stringUnit"]
    for dimension, cases in localization.get("variations", {}).items():
        for case, inner in cases.items():
            yield from leaves(inner, path + ((dimension, case),))


def plural_groups(localization):
    if "plural" in localization.get("variations", {}):
        yield set(localization["variations"]["plural"])
    for cases in localization.get("variations", {}).values():
        for inner in cases.values():
            yield from plural_groups(inner)


def has_plurals(localization):
    return any(True for _ in plural_groups(localization)) or bool(localization.get("substitutions"))


def check_text(expected, text, in_plural):
    got = placeholders(text)
    if got == expected:
        return None
    # "One reading" may leave out the number, in a plural form only.
    if in_plural and all(expected.get(key) == kind for key, kind in got.items()):
        if all(kind in ("lld", "d", "ld", "arg") for key, kind in expected.items() if key not in got):
            return None
    return f"placeholders {sorted(map(str, got.items()))} instead of {sorted(map(str, expected.items()))}"


def check_localization(key, entry, language):
    """What is wrong with one text in one language."""
    localizations = entry.get("localizations", {})
    source, target = localizations.get(SOURCE, {}), localizations.get(language)
    if target is None:
        if language == SOURCE:
            return []
        return ["no translation"]
    problems = []
    source_units = [unit["value"] for path, unit in leaves(source)]
    # Every English form has the placeholders of the fullest one.
    expected = max((placeholders(text) for text in source_units or [key]), key=len)
    units = list(leaves(target))
    if not units:
        problems.append("no text")
    for path, unit in units:
        where = "/".join(case for _, case in path)
        where = f" ({where})" if where else ""
        if unit.get("state") != "translated":
            problems.append(f"state is {unit.get('state')}{where}")
        if not unit.get("value", "").strip():
            problems.append(f"empty text{where}")
        problem = check_text(expected, unit.get("value", ""), any(d == "plural" for d, _ in path))
        if problem:
            problems.append(problem + where)
    needed = PLURALS.get(language, DEFAULT_PLURALS)
    groups = list(plural_groups(target))
    for name, substitution in target.get("substitutions", {}).items():
        groups += plural_groups(substitution)
        given = source.get("substitutions", {}).get(name)
        if given is None:
            problems.append(f"substitution {name} is not in English")
        elif (given.get("argNum"), given.get("formatSpecifier")) != (substitution.get("argNum"), substitution.get("formatSpecifier")):
            problems.append(f"substitution {name} stands for another placeholder")
        for path, unit in leaves(substitution):
            if unit.get("state") != "translated":
                problems.append(f"state is {unit.get('state')} ({name})")
            fullest = max((placeholders(inner["value"]) for _, inner in leaves(given or substitution)), key=len)
            if problem := check_text(fullest, unit.get("value", ""), True):
                problems.append(f"{problem} ({name})")
    for name in source.get("substitutions", {}):
        if name not in target.get("substitutions", {}):
            problems.append(f"substitution {name} is missing")
    if language != SOURCE and has_plurals(source) and not groups:
        problems.append("no plural forms")
    for forms in groups:
        if missing := needed - forms:
            problems.append(f"plural forms missing: {', '.join(sorted(missing))}")
    return problems


def check_catalog(catalog, languages):
    """[(key, language, problem)]"""
    problems = []
    for key, entry in catalog["strings"].items():
        if entry.get("extractionState") == "stale":
            problems.append((key, SOURCE, "no longer in the code; run scripts/sync-strings.py"))
            continue
        if entry.get("shouldTranslate") is False:
            continue
        for language in [SOURCE, *languages]:
            problems += [(key, language, problem) for problem in check_localization(key, entry, language)]
    return problems


# The Swift files with texts for the screen; True for the package, whose logs are
# in English and whose texts are in a bundle of its own.
CODE = {"PulsHealth/Sources": False, "PulsHealth/Share/Sources": False, "PulsHealthSync/Sources": True}
# Where the lookup itself is.
LOOKUP = {"AppLanguage.swift", "Localized.swift"}


def calls(code, start):
    """(line, arguments) of every call that begins with `start`, up to its closing parenthesis."""
    at = code.find(start)
    while at >= 0:
        end, depth = at + len(start), 1
        while depth and end < len(code):
            depth += {"(": 1, ")": -1}.get(code[end], 0)
            end += 1
        yield code.count("\n", 0, at) + 1, code[at + len(start):end - 1]
        at = code.find(start, at + 1)


def check_code(code, in_package):
    """[(line, problem)]: what would show in the iPhone's language when the person chose another in the app."""
    problems = []
    for line, arguments in calls(code, "String("):
        if not arguments.startswith("localized:") or arguments.startswith("localized: LocalizedStringResource("):
            continue
        # Interpolations may hold calls of their own.
        labels = re.sub(r'"(?:\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)|\\.|[^"\\])*"', '""', arguments)
        if re.search(r"\b(defaultValue|table|locale|options):", labels):
            problems.append((line, "String(localized:) takes only a comment, and a bundle in the package"))
        elif in_package and labels.startswith('localized: ""') and "bundle: .module" not in labels:
            problems.append((line, "a text in the package needs bundle: .module"))
    for number, text in enumerate(code.splitlines(), 1):
        if "preferredLocalizations" in text:
            problems.append((number, "ask AppLanguage which language is on screen"))
        if re.search(r"static let \w+(: String\??)? = String\(localized", text):
            problems.append((number, "a stored text stays in its language; compute it"))
        if not in_package and re.search(r"\.formatted\(", text) and not re.search(r"locale|priceFormatStyle", text):
            problems.append((number, "formatted() follows the iPhone's language; use shown(), joinedByAnd or joinedByCommas"))
    return problems


def permission_texts(project, target):
    """The *UsageDescription lines of a target in project.yml."""
    block = re.search(rf"^  {target}:\n((?:    .*\n|\s*\n)+)", project, re.M)[1]
    return dict(re.findall(r"^\s+(NS\w+UsageDescription): (.+)$", block, re.M))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--missing", metavar="LANGUAGE", help="check this language, supported or not")
    args = parser.parse_args()
    languages = [args.missing] if args.missing else LANGUAGES
    failed = False
    for folder, in_package in CODE.items():
        for path in sorted((ROOT / folder).rglob("*.swift")):
            if path.name in LOOKUP:
                continue
            for line, problem in check_code(path.read_text(), in_package):
                failed = True
                print(f"{path.relative_to(ROOT)}:{line}: {problem}")
    project = (ROOT / "PulsHealth/project.yml").read_text()
    for name in CATALOGS:
        catalog = json.loads((ROOT / name).read_text())
        problems = check_catalog(catalog, languages)
        if catalog.get("sourceLanguage") != SOURCE:
            problems.append(("", SOURCE, "the source language is not English"))
        if target := PLISTS.get(name):
            english = {key: entry["localizations"][SOURCE]["stringUnit"]["value"]
                       for key, entry in catalog["strings"].items()}
            if english != permission_texts(project, target):
                problems.append(("", SOURCE, "permission texts differ from project.yml"))
        for key, language, problem in problems:
            print(f"{name}: [{language}] {key[:80]!r}: {problem}", file=sys.stderr)
        failed |= bool(problems)
        print(f"{name}: {len(catalog['strings'])} texts, {len(problems)} problems")
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
