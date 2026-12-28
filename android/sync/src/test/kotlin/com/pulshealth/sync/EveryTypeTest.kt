package com.pulshealth.sync

import com.pulshealth.core.RecordType
import com.pulshealth.core.RouteAnswer
import com.pulshealth.core.Sender
import com.pulshealth.core.Upload
import com.pulshealth.core.UploadEncoder
import com.pulshealth.madeup.EveryType
import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

/** What the app makes of a record of each type is what the server's example says. */
class EveryTypeTest {
    private val example = File(System.getProperty("puls.everyType")!!).readLines()
        .filter { it.isNotBlank() }.map { Json.parseToJsonElement(it).jsonObject }

    private val sources = EveryType().records().map { it.toSource() }

    @Test
    fun `every type is read as the example has it`() {
        val upload = UploadEncoder.encode(Upload(sources.map { it.record }), Sender("phone", "1", "Europe/Rome"), "manual")
        val mine = upload.lines().filter { it.isNotBlank() }.drop(1)
            .map { Json.parseToJsonElement(it).jsonObject.getValue("record").jsonObject }
        val expected = example.mapNotNull { it["record"]?.jsonObject }
        assertEquals(RecordType.entries.map { it.wire }.toSet(), expected.map { it.getValue("type").jsonPrimitive.content }.toSet())
        assertEquals(expected.size, mine.size)
        expected.zip(mine).forEach { (theirs, ours) ->
            assertEquals(comparable(theirs), comparable(ours))
        }
    }

    @Test
    fun `a workout brings its path`() {
        val route = (sources.single { it.record.type == RecordType.WORKOUT.wire }.route as RouteAnswer.Available).route
        assertEquals(listOf(120.5, null), route.points.map { it.altitude })
        assertEquals(listOf(45.4642, 45.465), route.points.map { it.latitude })
        assertEquals(4.0, route.points[0].horizontalAccuracy!!, 0.0)
        assertEquals(3.0, route.points[0].verticalAccuracy!!, 0.0)
    }

    /** Without what only Health Connect can fill in: IDs, the app and the time of change. */
    private fun comparable(record: JsonObject): JsonElement {
        val detail = record["detail"]?.jsonObject
            ?.minus(setOf("plannedExerciseSessionId", "completedExerciseSessionId"))?.takeIf { it.isNotEmpty() }
        val rest = record - setOf("id", "app", "modified", "clientID", "clientVersion", "detail")
        return rounded(JsonObject(if (detail == null) rest else rest + ("detail" to JsonObject(detail))))
    }

    /** 1 and 1.0 are one number, and so are two that differ by a conversion's last digits. */
    private fun rounded(value: JsonElement): JsonElement = when (value) {
        is JsonObject -> JsonObject(value.mapValues { rounded(it.value) })
        is JsonArray -> JsonArray(value.map(::rounded))
        is JsonPrimitive -> value.doubleOrNull?.takeIf { !value.isString }
            ?.let { JsonPrimitive(Math.round(it * 1e6) / 1e6) } ?: value
    }
}
