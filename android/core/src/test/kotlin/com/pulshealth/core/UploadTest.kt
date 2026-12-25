package com.pulshealth.core

import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.AggregateUnit
import java.io.ByteArrayInputStream
import java.time.LocalDate
import java.util.zip.GZIPInputStream
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class UploadTest {
    private val sender = Sender("device", "1.0 (1)", "Europe/Rome")

    @Test
    fun `lines are as the protocol describes them`() {
        val upload = Upload(
            records = listOf(
                HealthRecord(
                    id = "a", type = "WeightRecord", start = 1766570400000, end = 1766570400000,
                    startOffset = 3600, endOffset = 3600, modified = 1766570530000,
                    app = "com.example.scale", device = RecordDevice("scale", null, "S1"),
                    method = RecordingMethod.AUTOMATIC,
                    readings = listOf(Reading("weight", 1766570400000, 1766570400000, ReadingValue.Number(72.45))),
                ),
                HealthRecord(
                    id = "b", type = "ExerciseSessionRecord", start = 1, end = 2,
                    detail = JsonObject(mapOf("exerciseType" to JsonPrimitive("running"))),
                ),
            ),
            routes = listOf(WorkoutRoute("b", listOf(RoutePoint(1, 45.4642, 9.0, altitude = 120.5)))),
            deletions = listOf("c"),
            uploadID = "u",
        )
        assertEquals(
            """
            {"recordsVersion":1,"uploadID":"u","deviceID":"device","clientVersion":"1.0 (1)","reason":"manual","timeZoneID":"Europe/Rome","store":{"platform":"health_connect","arrival":"phone"},"recordCount":2,"routeCount":1,"totalCount":0,"deletionCount":1}
            {"record":{"id":"a","type":"WeightRecord","start":1766570400000,"end":1766570400000,"startOffset":3600,"endOffset":3600,"modified":1766570530000,"app":"com.example.scale","device":{"type":"scale","model":"S1"},"method":"automatic","readings":[["weight",1766570400000,1766570400000,72.45]]}}
            {"record":{"id":"b","type":"ExerciseSessionRecord","start":1,"end":2,"method":"unknown","detail":{"exerciseType":"running"}}}
            {"route":{"id":"b","points":[[1,45.4642,9,120.5,null,null]]}}
            {"deleted":{"id":"c"}}

            """.trimIndent(),
            UploadEncoder.encode(upload, sender, "manual"),
        )
    }

    @Test
    fun `aggregates and the profile are as in the protocol's example`() {
        val average = AggregateSeries("HeartRateRecord", "beatsPerMinute", AggregateFunction.AVERAGE, AggregateUnit.HOUR)
        val lowest = AggregateSeries("RestingHeartRateRecord", "beatsPerMinute", AggregateFunction.MIN, AggregateUnit.MONTH)
        val upload = Upload(
            aggregates = listOf(
                AggregateValue(average, 1766570400000, 1766574000000, 62.4),
                AggregateValue(lowest, 1764543600000, 1767222000000, null),
            ),
            profile = Profile("Alex", null, LocalDate.parse("1990-05-17"), Profile.Sex.FEMALE),
            uploadID = "u",
        )
        assertEquals(
            """
            {"recordsVersion":1,"uploadID":"u","deviceID":"device","clientVersion":"1.0 (1)","reason":"manual","timeZoneID":"Europe/Rome","store":{"platform":"health_connect","arrival":"phone"},"recordCount":0,"routeCount":0,"totalCount":0,"deletionCount":0,"aggregateCount":2,"profileCount":1}
            {"aggregate":{"type":"HeartRateRecord","field":"beatsPerMinute","func":"average","intervalValue":1,"intervalUnit":"hour","start":1766570400000,"end":1766574000000,"value":62.4}}
            {"aggregate":{"type":"RestingHeartRateRecord","field":"beatsPerMinute","func":"min","intervalValue":1,"intervalUnit":"month","start":1764543600000,"end":1767222000000,"value":null}}
            {"profile":{"name":"Alex","email":null,"dateOfBirth":"1990-05-17","biologicalSex":"female"}}

            """.trimIndent(),
            UploadEncoder.encode(upload, sender, "manual"),
        )
    }

    @Test
    fun `gzip can be read back`() {
        val text = "{\"a\":\"é\"}\n"
        assertEquals(text, GZIPInputStream(ByteArrayInputStream(UploadEncoder.gzip(text))).reader().readText())
    }

    @Test
    fun `a large page is cut without losing or reordering anything`() {
        val records = List(23) { n ->
            HealthRecord("r$n", "HeartRateRecord", 0, 0, readings = List(n) { Reading("x", 0, 0, ReadingValue.Number(1.0)) })
        }
        val routes = List(3) { WorkoutRoute("r$it", List(4) { RoutePoint(0, 0.0, 0.0) }) }
        val uploads = splitIntoUploads(records, routes, listOf("d"), UploadLimits(records = 5, readings = 30, routePoints = 5))
        assertEquals(records, uploads.flatMap { it.records })
        assertEquals(routes, uploads.flatMap { it.routes })
        assertEquals(listOf("d"), uploads.last().deletions)
        assertTrue(uploads.all { it.records.size <= 5 && it.records.sumOf { r -> r.readings.size } <= 30 })
        assertEquals(uploads.size, uploads.map { it.uploadID }.toSet().size)
    }
}
