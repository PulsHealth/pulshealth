package com.pulshealth.core

import kotlinx.serialization.json.JsonObject

/**
 * One record as Health Connect has it, ready to upload. The format is
 * `docs/protocol/records.md`; times are epoch milliseconds, and names are the
 * platform's own, so the server can keep everything, known to it or not.
 */
data class HealthRecord(
    val id: String,
    val type: String,
    val start: Long,
    val end: Long,
    /** Seconds east of UTC as the record has them; null when it has none. */
    val startOffset: Int? = null,
    val endOffset: Int? = null,
    val modified: Long? = null,
    val clientID: String? = null,
    val clientVersion: Long? = null,
    val app: String? = null,
    val device: RecordDevice? = null,
    val method: RecordingMethod = RecordingMethod.UNKNOWN,
    val readings: List<Reading> = emptyList(),
    val detail: JsonObject? = null,
)

data class RecordDevice(val type: String?, val manufacturer: String?, val model: String?)

enum class RecordingMethod(val wire: String) {
    UNKNOWN("unknown"),
    ACTIVE("active"),
    AUTOMATIC("automatic"),
    MANUAL("manual"),
}

/** One value of a record: a number in the field's unit, or a state's name. */
data class Reading(val field: String, val start: Long, val end: Long, val value: ReadingValue)

sealed interface ReadingValue {
    data class Number(val value: Double) : ReadingValue
    data class State(val name: String) : ReadingValue
}

/** The whole path of a workout record. */
data class WorkoutRoute(val recordID: String, val points: List<RoutePoint>)

data class RoutePoint(
    val time: Long,
    val latitude: Double,
    val longitude: Double,
    val altitude: Double? = null,
    val horizontalAccuracy: Double? = null,
    val verticalAccuracy: Double? = null,
)
