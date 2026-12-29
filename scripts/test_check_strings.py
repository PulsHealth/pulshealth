"""The checks of check-strings.py, and that the catalogs in the tree pass them."""

import importlib.util
import json
import re
import subprocess
import sys
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("check_strings", SCRIPTS / "check-strings.py")
strings = importlib.util.module_from_spec(spec)
spec.loader.exec_module(strings)


def unit(text, state="translated"):
    return {"stringUnit": {"state": state, "value": text}}


def plural(**forms):
    return {"variations": {"plural": {name: unit(text) for name, text in forms.items()}}}


def problems(key, language, target=None, english=None, **entry):
    localizations = {}
    if english:
        localizations["en"] = english
    if target:
        localizations[language] = target
    catalog = {"strings": {key: {**entry, "localizations": localizations}}}
    return [problem for _, _, problem in strings.check_catalog(catalog, [language])]


class CheckTests(unittest.TestCase):
    def test_finished_translation(self):
        self.assertEqual(problems("Sync %@", "de", unit("%@ synchronisieren")), [])

    def test_missing_translation(self):
        self.assertEqual(problems("Sync", "de"), ["no translation"])
        self.assertEqual(problems("Sync", "de", shouldTranslate=False), [])

    def test_unfinished_or_empty_translation(self):
        self.assertEqual(problems("Sync", "de", unit("Synchronisieren", "needs_review")), ["state is needs_review"])
        self.assertIn("empty text", problems("Sync", "de", unit(" ")))

    def test_placeholders(self):
        self.assertTrue(problems("%@ of %@", "de", unit("%@ von")))
        self.assertTrue(problems("%lld days", "de", unit("%@ Tage")))
        self.assertTrue(problems("%@: %lld", "de", unit("%lld: %@")))
        self.assertEqual(problems("%@: %lld", "de", unit("%2$lld: %1$@")), [])
        self.assertEqual(problems("100%% of %@", "de", unit("100 %% von %@")), [])

    def test_plural_forms(self):
        english = plural(one="%lld day", other="%lld days")
        self.assertEqual(problems("%lld days", "de", plural(one="Ein Tag", other="%lld Tage"), english), [])
        self.assertEqual(problems("%lld days", "ja", plural(other="%lld日"), english), [])
        self.assertEqual(problems("%lld days", "de", unit("%lld Tage"), english), ["no plural forms"])
        self.assertEqual(problems("%lld days", "pl", plural(one="%lld dzień", other="%lld dnia"), english),
                         ["plural forms missing: few, many"])

    def test_two_numbers(self):
        def text(one, other):
            return {"stringUnit": {"state": "translated", "value": "%#@count@"}, "substitutions": {
                "count": {"argNum": 2, "formatSpecifier": "lld", **plural(one=one, other=other)}}}
        english = text("%1$lld of %arg day", "%1$lld of %arg days")
        self.assertEqual(problems("%lld of %lld days", "de", text("%1$lld von %arg Tag", "%1$lld von %arg Tagen"), english), [])
        self.assertTrue(problems("%lld of %lld days", "de", text("%1$@ von %arg Tag", "%1$lld von %arg Tagen"), english))

    def test_unused_text(self):
        self.assertEqual(len(problems("Old", "de", unit("Alt"), extractionState="stale")), 1)


class TreeTests(unittest.TestCase):
    def test_code_follows_the_language_on_screen(self):
        def problems(code, in_package=False):
            return len(strings.check_code(code, in_package))

        self.assertEqual(problems('String(localized: "Hi \\(day.shown(date: .long)) (a)", comment: "A table: x")'), 0)
        self.assertEqual(problems('String(localized: LocalizedStringResource("a.b", defaultValue: "Hi"))'), 0)
        self.assertEqual(problems('String(localized: "a.b", defaultValue: "Hi")'), 1)
        self.assertEqual(problems('String(localized: "Hi", locale: .current)'), 1)
        self.assertEqual(problems('String(localized: "Hi")', True), 1)
        self.assertEqual(problems('String(localized: "Hi", bundle: .module)', True), 0)
        self.assertEqual(problems("Text(date.formatted(date: .long))"), 1)
        self.assertEqual(problems("Text(date.formatted(.dateTime.locale(english)))"), 0)
        self.assertEqual(problems('static let title = String(localized: "Hi")'), 1)
        self.assertEqual(problems("Bundle.main.preferredLocalizations.first"), 1)

    def test_catalogs(self):
        for script in (["check-strings.py"], ["gen-health-type-strings.py", "--check"]):
            with self.subTest(script=script[0]):
                result = subprocess.run([sys.executable, SCRIPTS / script[0], *script[1:]], capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_every_language_is_known_to_the_project(self):
        """Xcode ships a language once it has translations; the list here has to follow."""
        found = set()
        for name in strings.CATALOGS:
            for entry in json.loads((strings.ROOT / name).read_text())["strings"].values():
                found |= entry.get("localizations", {}).keys()
        self.assertEqual(found - {strings.SOURCE}, set(strings.LANGUAGES))


if __name__ == "__main__":
    unittest.main()
