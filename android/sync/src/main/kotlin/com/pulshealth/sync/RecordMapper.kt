package com.pulshealth.sync

import androidx.health.connect.client.records.ExerciseRoute
import androidx.health.connect.client.records.ExerciseRouteResult
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import com.pulshealth.core.HealthRecord
import com.pulshealth.core.Reading
import com.pulshealth.core.ReadingValue
import com.pulshealth.core.RecordDevice
import com.pulshealth.core.RecordType
import com.pulshealth.core.RecordingMethod
import com.pulshealth.core.RouteAnswer
import com.pulshealth.core.RoutePoint
import com.pulshealth.core.SourceRecord
import com.pulshealth.core.WorkoutRoute
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

internal fun Record.toSource(): SourceRecord = when (this) {
    is WeightRecord -> SourceRecord(
        record(
            RecordType.WEIGHT, metadata, time, time, zoneOffset, zoneOffset,
            readings = listOf(
                Reading("weight", time.toEpochMilli(), time.toEpochMilli(), ReadingValue.Number(weight.inKilograms)),
            ),
        ),
    )
    is ExerciseSessionRecord -> SourceRecord(
        record(
            RecordType.WORKOUT, metadata, startTime, endTime, startZoneOffset, endZoneOffset, detail = workoutDetail(),
        ),
        routeAnswer(),
    )
    else -> throw IllegalArgumentException("no such type: ${this::class.simpleName}")
}

private fun record(
    type: RecordType,
    metadata: Metadata,
    start: Instant,
    end: Instant,
    startOffset: ZoneOffset?,
    endOffset: ZoneOffset?,
    readings: List<Reading> = emptyList(),
    detail: JsonObject? = null,
) = HealthRecord(
    id = metadata.id,
    type = type.wire,
    start = start.toEpochMilli(),
    end = end.toEpochMilli(),
    startOffset = startOffset?.totalSeconds,
    endOffset = endOffset?.totalSeconds,
    modified = metadata.lastModifiedTime.toEpochMilli(),
    clientID = metadata.clientRecordId,
    // Zero also when the writing app gave none; without an ID it means nothing.
    clientVersion = metadata.clientRecordId?.let { metadata.clientRecordVersion },
    app = metadata.dataOrigin.packageName.takeIf { it.isNotEmpty() },
    device = metadata.device?.let { RecordDevice(deviceType(it.type), it.manufacturer, it.model) },
    method = when (metadata.recordingMethod) {
        Metadata.RECORDING_METHOD_ACTIVELY_RECORDED -> RecordingMethod.ACTIVE
        Metadata.RECORDING_METHOD_AUTOMATICALLY_RECORDED -> RecordingMethod.AUTOMATIC
        Metadata.RECORDING_METHOD_MANUAL_ENTRY -> RecordingMethod.MANUAL
        else -> RecordingMethod.UNKNOWN
    },
    readings = readings,
    detail = detail,
)

private fun deviceType(type: Int): String? = when (type) {
    Device.TYPE_WATCH -> "watch"
    Device.TYPE_PHONE -> "phone"
    Device.TYPE_SCALE -> "scale"
    Device.TYPE_RING -> "ring"
    Device.TYPE_HEAD_MOUNTED -> "head_mounted"
    Device.TYPE_FITNESS_BAND -> "fitness_band"
    Device.TYPE_CHEST_STRAP -> "chest_strap"
    Device.TYPE_SMART_DISPLAY -> "smart_display"
    else -> null
}

private fun ExerciseSessionRecord.workoutDetail(): JsonObject = json(
    "exerciseType" to text(Names.workout(exerciseType)),
    "title" to title?.let(::text),
    "notes" to notes?.let(::text),
    "plannedExerciseSessionId" to plannedExerciseSessionId?.let(::text),
    "segments" to list(segments) {
        json(
            "type" to text(Names.segment(it.segmentType)),
            "start" to JsonPrimitive(it.startTime.toEpochMilli()),
            "end" to JsonPrimitive(it.endTime.toEpochMilli()),
            "repetitions" to it.repetitions.takeIf { count -> count > 0 }?.let(::JsonPrimitive),
        )
    },
    "laps" to list(laps) {
        json(
            "start" to JsonPrimitive(it.startTime.toEpochMilli()),
            "end" to JsonPrimitive(it.endTime.toEpochMilli()),
            "lengthMeters" to it.length?.inMeters?.let(::JsonPrimitive),
        )
    },
)

internal fun ExerciseSessionRecord.routeAnswer(): RouteAnswer = when (val result = exerciseRouteResult) {
    is ExerciseRouteResult.Data -> RouteAnswer.Available(result.exerciseRoute.toRoute(metadata.id))
    is ExerciseRouteResult.ConsentRequired -> RouteAnswer.NeedsConsent
    else -> RouteAnswer.None
}

/** The path the person has just allowed in Android's own screen. */
fun ExerciseRoute.toRoute(recordID: String) = WorkoutRoute(
    recordID,
    route.map {
        RoutePoint(
            it.time.toEpochMilli(), it.latitude, it.longitude,
            it.altitude?.inMeters, it.horizontalAccuracy?.inMeters, it.verticalAccuracy?.inMeters,
        )
    },
)

private fun json(vararg entries: Pair<String, JsonElement?>) =
    JsonObject(entries.mapNotNull { (key, value) -> value?.let { key to it } }.toMap())

private fun <T> list(items: List<T>, encode: (T) -> JsonElement) =
    items.takeIf { it.isNotEmpty() }?.let { JsonArray(it.map(encode)) }

/** Databases refuse a zero byte in text, and an app may have written one. */
private fun text(value: String) = JsonPrimitive(value.replace("\u0000", ""))
