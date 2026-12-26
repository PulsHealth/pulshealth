#!/usr/bin/env python3
"""Renders docs/protocol/metrics.json into the Android app's vocabulary.

    scripts/gen-metrics-kotlin.py            # write it
    scripts/gen-metrics-kotlin.py --check    # fail when it is out of date
"""

import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "docs/protocol/metrics.json"
TARGET = ROOT / "android/core/src/main/kotlin/com/pulshealth/core/Vocabulary.kt"

# People say workout, not exercise session.
NAMES = {"ExerciseSessionRecord": "WORKOUT"}


def constant(name: str) -> str:
    """HeartRateRecord and heart_rate are both HEART_RATE."""
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "_", name.removesuffix("Record")).upper()


def text(value: str | None) -> str:
    return "null" if value is None else json.dumps(value, ensure_ascii=False).replace("$", "\\$")


def metric(m: dict) -> str:
    apple = "".join(f", {text(a['identifier'])}" for a in m.get("apple", []))[2:]
    states = ", ".join(f"{text(k)} to {v}" for k, v in m.get("values", {}).items())
    return (
        f"    {constant(m['key'])}({m['id']}, {text(m['key'])}, {text(m['name'])}, {text(m['unit'])}, "
        f"DailyRule.{m['daily'].upper()}, MetricGroup.{m['group'].upper()}" + (f", mapOf({states})" if states else "")
        + (f", apple = setOf({apple})" if apple else "")
        + (", related = true" if any(a["relation"] == "related" for a in m.get("apple") or []) else "") + "),"
    )


def record_type(name: str, t: dict, metrics: dict) -> str:
    fields = []
    for field, f in t["fields"].items():
        scale = f", {float(f['scale'])}" if "scale" in f else ""
        fields.append(f"            Field({text(field)}, Metric.{constant(metrics[f['metric']]['key'])}, {text(f.get('unit'))}{scale}),")
    head = f"    {NAMES.get(name, constant(name))}({text(name)}, {text(t['permission'])}, RecordShape.{t['shape'].upper()}, "
    return head + ("listOf(\n" + "\n".join(fields) + "\n        )),\n" if fields else "emptyList()),\n").rstrip("\n")


def render() -> str:
    source = json.loads(SOURCE.read_text())
    metrics = {m["key"]: m for m in source["metrics"]}
    types = source["platforms"]["health_connect"]["types"]

    def names(values) -> str:
        return ", ".join(v.upper() for v in dict.fromkeys(values))

    return "\n".join([
        "package com.pulshealth.core",
        "",
        "// Made by scripts/gen-metrics-kotlin.py from docs/protocol/metrics.json. Never edit it by hand.",
        "",
        "/** How many readings of a day become one number. */",
        f"enum class DailyRule {{ {names(m['daily'] for m in source['metrics'])} }}",
        "",
        f"enum class MetricGroup {{ {names(m['group'] for m in source['metrics'])} }}",
        "",
        f"enum class RecordShape {{ {names(t['shape'] for t in types.values())} }}",
        "",
        "/** What PulsHealth calls each measurement, whichever phone it comes from. */",
        "enum class Metric(",
        "    val id: Int,",
        "    val key: String,",
        "    val label: String,",
        "    /** Null for a state, such as a sleep stage. */",
        "    val unit: String?,",
        "    val daily: DailyRule,",
        "    val group: MetricGroup,",
        "    /** The number the server keeps for each state's name. */",
        "    val states: Map<String, Int> = emptyMap(),",
        "    /** Apple Health's names for the same measurement, or for its nearest one. */",
        "    val apple: Set<String> = emptySet(),",
        "    /** Apple's are only the nearest: a value of one is not a value of the other. */",
        "    val related: Boolean = false,",
        ") {",
        *(metric(m) for m in source["metrics"]),
        "}",
        "",
        "/**",
        " * One value a record has. [unit] is what a phone sends; times [scale] it is in",
        " * the unit of [metric].",
        " */",
        "data class Field(val name: String, val metric: Metric, val unit: String?, val scale: Double = 1.0)",
        "",
        "/** The types of Health Connect, with its own names. */",
        "enum class RecordType(",
        "    val wire: String,",
        "    /** The end of Android's permission: `READ_` and this. */",
        "    val permission: String,",
        "    val shape: RecordShape,",
        "    val fields: List<Field>,",
        ") {",
        *(record_type(name, t, metrics) for name, t in types.items()),
        "    ;",
        "",
        "    companion object {",
        "        private val byWire = entries.associateBy { it.wire }",
        "",
        "        fun named(wire: String): RecordType? = byWire[wire]",
        "    }",
        "}",
        "",
    ])


if __name__ == "__main__":
    text_now = render()
    if "--check" in sys.argv:
        if TARGET.read_text() != text_now:
            sys.exit(f"{TARGET.relative_to(ROOT)} is out of date: run scripts/gen-metrics-kotlin.py")
    else:
        TARGET.write_text(text_now)
