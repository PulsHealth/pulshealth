package com.pulshealth.core

import java.io.ByteArrayOutputStream
import java.time.LocalDate
import java.util.UUID
import java.util.zip.GZIPOutputStream
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** What every upload says about the phone it comes from. */
data class Sender(
    val deviceID: String,
    val clientVersion: String,
    val timeZoneID: String,
)

/** What the person wrote about themselves. All of it can be empty. */
data class Profile(
    val name: String? = null,
    val email: String? = null,
    val dateOfBirth: LocalDate? = null,
    val sex: Sex? = null,
) {
    enum class Sex(val wire: String) { FEMALE("female"), MALE("male"), OTHER("other") }
}

/** One `POST /v1/records` body, before encoding. */
data class Upload(
    val records: List<HealthRecord> = emptyList(),
    val routes: List<WorkoutRoute> = emptyList(),
    val deletions: List<String> = emptyList(),
    val totals: List<DayTotal> = emptyList(),
    val aggregates: List<AggregateValue> = emptyList(),
    val profile: Profile? = null,
    val uploadID: String = UUID.randomUUID().toString(),
) {
    val isEmpty
        get() = records.isEmpty() && routes.isEmpty() && deletions.isEmpty() && totals.isEmpty() &&
            aggregates.isEmpty() && profile == null
}

/** The limits a server puts on one upload (`docs/protocol/records.md` 2.1). */
data class UploadLimits(
    val records: Int = 10_000,
    val readings: Int = 100_000,
    val routePoints: Int = 100_000,
)

object UploadEncoder {
    /** The body as NDJSON: the header, records, routes, totals, deletions, aggregates, profile. */
    fun encode(upload: Upload, sender: Sender, reason: String): String = buildString {
        line(
            obj(
                "recordsVersion" to JsonPrimitive(1),
                "uploadID" to JsonPrimitive(upload.uploadID),
                "deviceID" to JsonPrimitive(sender.deviceID),
                "clientVersion" to JsonPrimitive(sender.clientVersion),
                "reason" to JsonPrimitive(reason),
                "timeZoneID" to JsonPrimitive(sender.timeZoneID),
                "store" to obj(
                    "platform" to JsonPrimitive("health_connect"),
                    "arrival" to JsonPrimitive("phone"),
                ),
                "recordCount" to JsonPrimitive(upload.records.size),
                "routeCount" to JsonPrimitive(upload.routes.size),
                "totalCount" to JsonPrimitive(upload.totals.size),
                "deletionCount" to JsonPrimitive(upload.deletions.size),
                // Only a server that says so knows these two.
                "aggregateCount" to upload.aggregates.size.takeIf { it > 0 }?.let(::JsonPrimitive),
                "profileCount" to upload.profile?.let { JsonPrimitive(1) },
            ),
        )
        upload.records.forEach { line(obj("record" to encode(it))) }
        upload.routes.forEach { line(obj("route" to encode(it))) }
        upload.totals.forEach { line(obj("total" to encode(it))) }
        upload.deletions.forEach { line(obj("deleted" to obj("id" to JsonPrimitive(it)))) }
        upload.aggregates.forEach { line(obj("aggregate" to encode(it))) }
        upload.profile?.let { line(obj("profile" to encode(it))) }
    }

    fun gzip(text: String): ByteArray {
        val bytes = ByteArrayOutputStream()
        GZIPOutputStream(bytes).use { it.write(text.toByteArray()) }
        return bytes.toByteArray()
    }

    private fun encode(record: HealthRecord) = obj(
        "id" to JsonPrimitive(record.id),
        "type" to JsonPrimitive(record.type),
        "start" to JsonPrimitive(record.start),
        "end" to JsonPrimitive(record.end),
        "startOffset" to record.startOffset?.let(::JsonPrimitive),
        "endOffset" to record.endOffset?.let(::JsonPrimitive),
        "modified" to record.modified?.let(::JsonPrimitive),
        "clientID" to record.clientID?.let(::JsonPrimitive),
        "clientVersion" to record.clientVersion?.let(::JsonPrimitive),
        "app" to record.app?.let(::JsonPrimitive),
        "device" to record.device?.let {
            obj(
                "type" to it.type?.let(::JsonPrimitive),
                "manufacturer" to it.manufacturer?.let(::JsonPrimitive),
                "model" to it.model?.let(::JsonPrimitive),
            )
        }?.takeIf { it.isNotEmpty() },
        "method" to JsonPrimitive(record.method.wire),
        "readings" to record.readings.takeIf { it.isNotEmpty() }?.let { JsonArray(it.map(::encode)) },
        "detail" to record.detail?.takeIf { it.isNotEmpty() },
    )

    private fun encode(reading: Reading) = JsonArray(
        listOf(
            JsonPrimitive(reading.field),
            JsonPrimitive(reading.start),
            JsonPrimitive(reading.end),
            when (val value = reading.value) {
                is ReadingValue.Number -> number(value.value)
                is ReadingValue.State -> JsonPrimitive(value.name)
            },
        ),
    )

    private fun encode(route: WorkoutRoute) = obj(
        "id" to JsonPrimitive(route.recordID),
        "points" to JsonArray(
            route.points.map {
                JsonArray(
                    listOf(
                        JsonPrimitive(it.time),
                        number(it.latitude),
                        number(it.longitude),
                        it.altitude?.let(::number) ?: JsonNull,
                        it.horizontalAccuracy?.let(::number) ?: JsonNull,
                        it.verticalAccuracy?.let(::number) ?: JsonNull,
                    ),
                )
            },
        ),
    )

    private fun encode(total: DayTotal) = obj(
        "type" to JsonPrimitive(total.type),
        "field" to JsonPrimitive(total.field),
        "date" to JsonPrimitive(total.date.toString()),
        "value" to (total.value?.let(::number) ?: JsonNull),
    )

    private fun encode(aggregate: AggregateValue) = obj(
        "type" to JsonPrimitive(aggregate.series.type),
        "field" to JsonPrimitive(aggregate.series.field),
        "func" to JsonPrimitive(aggregate.series.function.wire),
        "intervalValue" to JsonPrimitive(1),
        "intervalUnit" to JsonPrimitive(aggregate.series.unit.wire),
        "start" to JsonPrimitive(aggregate.start),
        "end" to JsonPrimitive(aggregate.end),
        "value" to (aggregate.value?.let(::number) ?: JsonNull),
    )

    private fun encode(profile: Profile) = obj(
        "name" to JsonPrimitive(profile.name),
        "email" to JsonPrimitive(profile.email),
        "dateOfBirth" to JsonPrimitive(profile.dateOfBirth?.toString()),
        "biologicalSex" to JsonPrimitive(profile.sex?.wire),
    )

    /** Whole numbers without a decimal point, as other senders write them. */
    private fun number(value: Double): JsonPrimitive =
        if (value == Math.rint(value) && Math.abs(value) < 1e15) JsonPrimitive(value.toLong())
        else JsonPrimitive(value)

    private fun obj(vararg entries: Pair<String, JsonElement?>): JsonObject =
        JsonObject(entries.mapNotNull { (key, value) -> value?.let { key to it } }.toMap())

    private fun StringBuilder.line(json: JsonObject) {
        append(json).append('\n')
    }
}

/**
 * Cuts one page of changes into uploads a server accepts, in the order they
 * must be sent: a route after its record, and deletions last.
 */
fun splitIntoUploads(
    records: List<HealthRecord>,
    routes: List<WorkoutRoute>,
    deletions: List<String>,
    limits: UploadLimits = UploadLimits(),
): List<Upload> {
    val whole = Upload(records, routes, deletions)
    if (whole.isEmpty) return emptyList()
    if (records.size + deletions.size <= limits.records &&
        records.sumOf { it.readings.size } <= limits.readings &&
        routes.sumOf { it.points.size } <= limits.routePoints
    ) {
        return listOf(whole)
    }
    return records.chunksBy(limits.records, limits.readings) { it.readings.size }.map { Upload(records = it) } +
        routes.chunksBy(limits.records, limits.routePoints) { it.points.size }.map { Upload(routes = it) } +
        deletions.chunked(limits.records).map { Upload(deletions = it) }
}

private fun <T> List<T>.chunksBy(maxCount: Int, maxWeight: Int, weight: (T) -> Int): List<List<T>> {
    val chunks = mutableListOf<MutableList<T>>()
    var total = 0
    for (item in this) {
        val itemWeight = weight(item)
        val current = chunks.lastOrNull()
        if (current == null || current.size >= maxCount || total + itemWeight > maxWeight) {
            chunks += mutableListOf(item)
            total = itemWeight
        } else {
            current += item
            total += itemWeight
        }
    }
    return chunks
}
