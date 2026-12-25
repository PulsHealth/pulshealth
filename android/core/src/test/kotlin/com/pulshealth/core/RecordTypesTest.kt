package com.pulshealth.core

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

/** `Vocabulary.kt` is what `scripts/gen-metrics-kotlin.py` makes of today's `metrics.json`. */
class RecordTypesTest {
    private val source = Json.parseToJsonElement(File(System.getProperty("puls.metrics")!!).readText()).jsonObject

    @Test
    fun `types, permissions and fields are the server's`() {
        val types = source.getValue("platforms").jsonObject.getValue("health_connect").jsonObject.getValue("types").jsonObject
        assertEquals(types.keys.toList(), RecordType.entries.map { it.wire })
        for (type in RecordType.entries) {
            val known = types.getValue(type.wire).jsonObject
            assertEquals(known.text("permission"), type.permission)
            assertEquals(known.text("shape"), type.shape.name.lowercase())
            assertEquals(
                known.getValue("fields").jsonObject.map { (name, field) ->
                    listOf(name, field.jsonObject.text("metric"), field.jsonObject.text("unit"), field.jsonObject.text("scale")?.toDouble() ?: 1.0)
                },
                type.fields.map { listOf(it.name, it.metric.key, it.unit, it.scale) },
            )
        }
    }

    @Test
    fun `metrics are the server's`() = assertEquals(
        source.getValue("metrics").jsonArray.map { it.jsonObject }.map { metric ->
            listOf(
                metric.text("id"), metric.text("key"), metric.text("name"), metric.text("daily"), metric.text("group"),
                metric["values"]?.jsonObject?.mapValues { it.value.jsonPrimitive.content.toInt() }.orEmpty(),
            )
        },
        Metric.entries.map {
            listOf(it.id.toString(), it.key, it.label, it.daily.name.lowercase(), it.group.name.lowercase(), it.states)
        },
    )

    @Test
    fun `an Apple name leads to the type that holds the same`() {
        assertEquals(setOf(RecordType.WORKOUT), recordTypesFor("HKWorkoutTypeIdentifier"))
        assertEquals(setOf(RecordType.NUTRITION), recordTypesFor("HKQuantityTypeIdentifierDietaryCaffeine"))
        assertEquals(setOf(RecordType.BLOOD_PRESSURE), recordTypesFor("HKQuantityTypeIdentifierBloodPressureSystolic"))
        assertEquals(setOf(RecordType.SLEEP_SESSION), recordTypesFor("SleepSessionRecord"))
        assertEquals(emptySet<RecordType>(), recordTypesFor("HKQuantityTypeIdentifierUVExposure"))
    }

    private fun JsonObject.text(key: String) = get(key)?.jsonPrimitive?.content
}
