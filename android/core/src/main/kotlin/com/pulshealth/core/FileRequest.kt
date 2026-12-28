package com.pulshealth.core

import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.export.ExportFormat
import com.pulshealth.core.export.ExportSelection
import java.net.URI
import java.time.DateTimeException
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.Base64
import java.util.UUID
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject

/**
 * A request for one file, `puls://request?data=…` (`docs/requests.md`), the
 * same as the iPhone app's `DataRequest.swift`. It is only a link: making one
 * sends nothing, and opening one reads nothing.
 */
class FileRequest private constructor(private val json: JsonObject, offered: Collection<RecordType>) {
    enum class Failure { NOT_A_LINK, DAMAGED, NEEDS_UPDATE, EXPIRED, NOTHING_HERE }

    class Invalid(val failure: Failure) : Exception(failure.name)

    val id = json.text("id").orEmpty().lowercase()

    /** Null where its author gave none. Nobody has checked any of the three. */
    val requester = given("requester", Link.NAME_LIMIT)
    val purpose = given("purpose", Link.MESSAGE_LIMIT)
    val contact = given("contact", 120)

    val firstDay: LocalDate = day("startDay")
    val lastDay: LocalDate = day("endDay")
    val format = ExportFormat.entries.find { it.wire == json.text("format") } ?: damaged()

    /** Where the file goes, or null when whoever answers it chooses. */
    val destination: String? = (json["destination"] as? JsonObject)?.let { it.text("url")?.takeIf(::takesFiles) ?: damaged() }

    private val asked = entries("metrics") + entries(ANDROID)

    /** What this phone can answer, by type. */
    val types: Map<RecordType, List<Asked>> = buildMap<RecordType, MutableList<Asked>> {
        for (entry in asked) for (type in offered) {
            val item = entry.item ?: continue
            val has = if (item.function == null) type.holds(item.type) else item.series(type).isNotEmpty()
            if (has) getOrPut(type, ::mutableListOf) += item
        }
    }

    /** How many things it asks for that this phone does not have. */
    val unavailable = asked.count { entry -> types.values.none { entry.item in it } }

    /** Milliseconds, the end excluded, by the calendar of whoever answers. */
    fun period(zone: ZoneId): LongRange {
        fun LocalDate.millis() = atStartOfDay(zone).toInstant().toEpochMilli()
        return firstDay.millis() until lastDay.plusDays(1).millis()
    }

    fun selection(types: Set<RecordType>) = ExportSelection(
        types = types.filter { type -> this.types[type].orEmpty().any { it.function == null } }.mapTo(HashSet()) { it.wire },
        aggregates = types.flatMapTo(LinkedHashSet()) { type -> this.types[type].orEmpty().flatMap { it.series(type) } },
    )

    /** For the file: the request without what was switched off, so that it doesn't say more was asked for. */
    internal fun answered(types: Set<RecordType>): JsonObject {
        val left = types.flatMapTo(HashSet()) { this.types[it].orEmpty() }
        fun kept(key: String) = JsonArray(entries(key).filter { it.item in left }.map { it.json })
        return JsonObject(json + ("metrics" to kept("metrics")) + if (ANDROID in json) mapOf(ANDROID to kept(ANDROID)) else emptyMap())
    }

    /** What the file's manifest says about the request it answers. */
    class Answer(internal val request: FileRequest, internal val types: Set<RecordType>, internal val submissionID: String)

    /** [item] is null for one that this version doesn't know. */
    private class Entry(val json: JsonObject, val item: Asked?)

    private fun entries(key: String): List<Entry> = (json[key] as? JsonArray).orEmpty().map { element ->
        val entry = element as? JsonObject ?: damaged()
        val type = entry.text("type") ?: damaged()
        val function = AggregateFunction.entries.find { it.wire == entry.text("function") }
        val unit = AggregateUnit.entries.find { it.wire == (entry.text("interval") ?: "day") }
        // Android can't tell a watch's part of a total from the phone's.
        val known = ("function" !in entry || function != null) && unit != null && "devices" !in entry
        Entry(entry, if (known) Asked(type, function, unit) else null)
    }

    private fun day(key: String): LocalDate = try {
        LocalDate.parse(json.text(key).orEmpty())
    } catch (_: DateTimeException) {
        damaged()
    }

    private fun given(key: String, limit: Int) = Link.oneLine(json.text(key), limit)?.takeIf { it != NO_NAME && it != NOT_GIVEN }

    private fun check(now: Instant, zone: ZoneId) {
        val version = (json["version"] as? JsonPrimitive)?.longOrNull ?: damaged()
        if (version !in 1..2) throw Invalid(Failure.NEEDS_UPDATE)
        val expires = Instant.ofEpochMilli((json["expiresAt"] as? JsonPrimitive)?.longOrNull ?: damaged())
        if (expires <= now) throw Invalid(Failure.EXPIRED)
        val whole = PairingCode.parseUser(id) != null && firstDay <= lastDay && lastDay <= LocalDate.ofInstant(now, zone) &&
            expires < now.plusSeconds(366 * DAY) && asked.size in 1..2 * MOST &&
            listOf("title" to 80, "requester" to 80, "purpose" to 300, "contact" to 120).all { (key, limit) ->
                val text = json.text(key).orEmpty()
                text.isNotBlank() && text.toByteArray().size <= limit && text.none { it.code < 32 }
            }
        if (!whole) damaged()
        if (types.isEmpty()) throw Invalid(Failure.NOTHING_HERE)
    }

    companion object {
        /** How many things an iPhone takes in one request. */
        const val MOST = 30
        private const val DAY = 86_400L
        private const val LONGEST = 2_800
        private const val OPENING = "puls://request?data="

        /** What not every iPhone has. One refuses a type it doesn't know, and passes over this list. */
        private const val ANDROID = "android"

        /** From iOS 27 on. */
        private val NEW_ON_IPHONE = setOf("HKQuantityTypeIdentifierHeartRateVariabilityRMSSD")

        // Every version refuses an empty text, so this is what "none" looks like.
        private const val NO_NAME = "No name given"
        private const val NOT_GIVEN = "Not given"

        private fun damaged(): Nothing = throw Invalid(Failure.DAMAGED)

        private fun JsonObject.text(key: String) = (this[key] as? JsonPrimitive)?.contentOrNull

        /** An address a file may be sent to: https, and nothing that could name or sign in the person. */
        fun takesFiles(url: String): Boolean {
            val uri = runCatching { URI(url) }.getOrNull() ?: return false
            return uri.scheme.equals("https", ignoreCase = true) && !uri.host.isNullOrEmpty() && uri.rawUserInfo == null &&
                uri.rawQuery == null && uri.rawFragment == null && url.toByteArray().size <= 400
        }

        /** Whether [text] is meant to be one, right or wrong. */
        fun isOne(text: String) = text.trim().startsWith(OPENING.substringBefore('?'), ignoreCase = true)

        /** Throws [Invalid]. [offered] is what this phone can read. */
        fun parse(
            text: String,
            offered: Collection<RecordType> = RecordType.entries,
            now: Instant = Instant.now(),
            zone: ZoneId = ZoneId.systemDefault(),
        ): FileRequest {
            val link = text.trim()
            if (!link.startsWith(OPENING) || link.length > LONGEST) throw Invalid(Failure.NOT_A_LINK)
            val json = runCatching {
                Json.parseToJsonElement(String(Base64.getUrlDecoder().decode(link.removePrefix(OPENING)))) as JsonObject
            }.getOrElse { damaged() }
            return FileRequest(json, offered).also { it.check(now, zone) }
        }

        /** The link, or null when it holds more than a code or an iPhone can take. */
        fun link(
            asked: List<Asked>,
            firstDay: LocalDate,
            lastDay: LocalDate,
            format: ExportFormat,
            /** An address that [takesFiles], or null to let the other person choose. */
            destination: String?,
            name: String,
            message: String,
            now: Instant = Instant.now(),
        ): String? {
            val (android, both) = asked.distinct().partition { it.onlyAndroid || it.type in NEW_ON_IPHONE }
            if (asked.isEmpty() || both.size > MOST || android.size > MOST) return null
            val requester = Link.oneLine(name, Link.NAME_LIMIT)?.let { short(it, 80) } ?: NO_NAME
            val title = if (requester == NO_NAME) "Request for health data" else "Request from $requester"
            val json = buildJsonObject {
                // An app that knows only version 1 would send daily values and not say so.
                val simple = both.none { it.function != null && it.unit != AggregateUnit.DAY } && both.distinctBy { it.type }.size == both.size
                put("version", if (simple) 1 else 2)
                put("id", UUID.randomUUID().toString())
                put("title", if (title.toByteArray().size <= 80) title else requester)
                put("requester", requester)
                put("purpose", Link.oneLine(message, Link.MESSAGE_LIMIT)?.let { short(it, 300) } ?: NOT_GIVEN)
                put("contact", NOT_GIVEN)
                put("startDay", "$firstDay")
                put("endDay", "$lastDay")
                put("expiresAt", now.plusSeconds(30 * DAY).toEpochMilli())
                putJsonArray("metrics") { both.forEach { add(it.json()) } }
                if (android.isNotEmpty()) putJsonArray(ANDROID) { android.forEach { add(it.json()) } }
                put("format", format.wire)
                if (destination != null) putJsonObject("destination") {
                    put("name", short(URI(destination).host, 80))
                    put("url", destination)
                }
            }
            val data = Base64.getUrlEncoder().withoutPadding().encodeToString(json.toString().toByteArray())
            return (OPENING + data).takeIf { it.length <= LONGEST }
        }

        private fun Asked.json(): JsonElement = buildJsonObject {
            put("type", type)
            if (function == null) return@buildJsonObject
            put("function", function.wire)
            if (unit != AggregateUnit.DAY) put("interval", unit.wire)
        }

        /** The limits count bytes, so accents and emoji leave room for less. */
        private fun short(text: String, bytes: Int): String {
            var end = text.length
            while (text.substring(0, end).toByteArray().size > bytes) end = text.offsetByCodePoints(end, -1)
            return text.substring(0, end)
        }
    }
}
