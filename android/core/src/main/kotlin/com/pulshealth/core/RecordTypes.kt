package com.pulshealth.core

/**
 * The types this version reads, and the fields it sends for each, with the
 * names and units of `docs/protocol/metrics.json`. A test compares the two.
 */
enum class RecordType(val wire: String, val permission: String, val fields: Map<String, String>) {
    WEIGHT("WeightRecord", "WEIGHT", mapOf("weight" to "kg")),
    WORKOUT(SyncEngine.WORKOUT, "EXERCISE", emptyMap()),
}
