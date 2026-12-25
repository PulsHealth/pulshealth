package com.pulshealth.core

/**
 * The types this version reads, and the fields it sends for each, with the
 * names and units of `docs/protocol/metrics.json`. A test compares the two.
 */
enum class RecordType(val wire: String, val permission: String, val fields: Map<String, String>) {
    WEIGHT("WeightRecord", "WEIGHT", mapOf("weight" to "kg")),
    WORKOUT(SyncEngine.WORKOUT, "EXERCISE", emptyMap()),
}

/**
 * The types that hold what an Apple Health type does, for links written for the
 * iPhone, or the type itself by its Health Connect name.
 */
fun recordTypesFor(identifier: String): Set<RecordType> = when (identifier) {
    "HKQuantityTypeIdentifierBodyMass" -> setOf(RecordType.WEIGHT)
    "HKWorkoutTypeIdentifier" -> setOf(RecordType.WORKOUT)
    else -> RecordType.entries.filterTo(LinkedHashSet()) { it.wire == identifier }
}
