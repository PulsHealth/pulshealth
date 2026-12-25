package com.pulshealth.core.sharing

import com.pulshealth.core.Account
import com.pulshealth.core.FakeExport
import com.pulshealth.core.FakeSource
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.HealthRecord
import com.pulshealth.core.MemoryAggregateStore
import com.pulshealth.core.MemorySyncStore
import com.pulshealth.core.Metric
import com.pulshealth.core.Reading
import com.pulshealth.core.ReadingValue
import com.pulshealth.core.RecordType
import com.pulshealth.core.ServerException
import com.pulshealth.core.SourceRecord
import com.pulshealth.core.SyncReason
import com.pulshealth.core.RouteAnswer
import java.security.MessageDigest
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.export.BucketGrid
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private const val WEIGHT = "HKQuantityTypeIdentifierBodyMass"
private const val HEART = "HKQuantityTypeIdentifierHeartRate"
private const val SLEEP = "HKCategoryTypeIdentifierSleepAnalysis"
private const val FAT = "HKQuantityTypeIdentifierBodyFatPercentage"
private const val DAY = 86_400_000L
private const val NOW = 1_797_857_280_000

/** The PulsHealth server as `web/lib/collections` and migration 050 answer. */
private class FakeCollection(var enrollment: Enrollment) : SharingAccount {
    val rows = sortedMapOf<String, JsonObject>()
    val bodies = mutableListOf<String>()
    var token = "t1"
    var away = false
    var loseAnswer = false
    override var session: String? = "session"
    val told = mutableListOf<String>()

    fun poster(with: String) = SharedPost { body ->
        if (away) throw ServerException(ServerException.Problem.UNREACHABLE)
        if (with != token || enrollment.status != "active") return@SharedPost SharedPost.Reply(403, null, null)
        bodies += body
        val json = Json.parseToJsonElement(body).jsonObject
        assertEquals(setOf("batchID", "records", "deletions"), json.keys)
        for (row in json.getValue("records").jsonArray.map { it.jsonObject }) {
            fun text(name: String) = row[name]?.jsonPrimitive?.content
            assertEquals(setOf("key", "type", "function", "start", "end", "value", "category", "unit"), row.keys - "interval")
            val metric = enrollment.metrics.find { it.type == text("type") && it.function == text("function") && it.interval == text("interval") }
            assertNotNull(metric)
            assertEquals(metric!!.unit, row.getValue("unit").jsonPrimitive.takeIf { it !is JsonNull }?.content)
            val start = row.getValue("start").jsonPrimitive.long
            assertTrue(start >= enrollment.start && start < enrollment.end && row.getValue("end").jsonPrimitive.long in start..enrollment.end)
            if (metric.isValue) {
                assertEquals("${metric.key}:$start", text("key"))
                rows[text("key")!!] = row
                continue
            }
            assertTrue((row["value"] is JsonNull) != (row["category"] is JsonNull))
            // The first one stays.
            rows.putIfAbsent(text("key")!!, row)
        }
        json.getValue("deletions").jsonArray.forEach { rows.remove(it.jsonPrimitive.content) }
        if (loseAnswer) throw ServerException(ServerException.Problem.UNREACHABLE).also { loseAnswer = false }
        val digest = MessageDigest.getInstance("SHA-256").digest(body.toByteArray()).joinToString("") { "%02x".format(it) }
        SharedPost.Reply(200, json.getValue("batchID").jsonPrimitive.content, digest)
    }

    override suspend fun change(session: String, id: String, action: String): SharingAccount.Granted {
        if (away) throw ServerException(ServerException.Problem.UNREACHABLE)
        told += action
        val new = action == "resume" || action == "credential"
        if (new) token = "t${enrollment.generation + 1}"
        enrollment = enrollment.copy(
            status = when (action) { "pause" -> "paused"; "stop" -> "stopped"; "finish" -> "complete"; else -> "active" },
            generation = enrollment.generation + if (new) 1 else 0,
            start = if (action == "resume") NOW + DAY else enrollment.start,
        )
        return SharingAccount.Granted(enrollment, token.takeIf { new })
    }

    override suspend fun requestDeletion(session: String, id: String): Enrollment {
        if (away) throw ServerException(ServerException.Problem.UNREACHABLE)
        told += "request-deletion"
        enrollment = enrollment.copy(status = "stopped", deletionStatus = "requested")
        return enrollment
    }

    fun numbers() = rows.values.mapNotNull { it.getValue("value").jsonPrimitive.doubleOrNull }.sorted()
}

internal class MemorySentRows : SentRows {
    val entries = linkedMapOf<String, SentRows.Entry>()
    override suspend fun get(ids: Collection<String>) = ids.mapNotNull(entries::get).associateBy { it.id }
    override suspend fun put(entries: List<SentRows.Entry>) = entries.forEach { this.entries[it.id] = it }
    override suspend fun remove(ids: Collection<String>) = ids.forEach(entries::remove)
    override suspend fun ids(type: String, from: Long, until: Long) =
        entries.values.filter { it.type == type && it.start >= from && it.start < until }.mapTo(HashSet()) { it.id }
}

internal class MemorySharingStore(private var sharing: Sharing, override var token: String?) : SharingStore {
    override fun read() = sharing
    override fun write(sharing: Sharing) {
        this.sharing = sharing
    }
}

class SharingSyncTest {
    private val source = FakeSource().apply {
        access = HealthAccess(RecordType.entries.mapTo(HashSet()) { it.wire }, background = true, history = true)
    }
    private var time = NOW
    private val sent = MemorySentRows()
    private lateinit var server: FakeCollection
    private lateinit var store: MemorySharingStore
    private lateinit var sync: SharingSync

    private fun metric(type: String, unit: String?) = SharedMetric(type, "raw", required = true, unit = unit)

    private fun join(mode: String = "ongoing", metrics: List<SharedMetric> = listOf(metric(WEIGHT, "kg"))) {
        val request = SharedRequest(
            "11111111-1111-4111-8111-111111111111", "Request from Rosa", "Rosa", "general", "Not given", "Not given", "Yes",
            mode, 30, 90, Account.NO_RETENTION, metrics, 1,
        )
        val enrollment = Enrollment(
            "22222222-2222-4222-8222-222222222222", request, "active", metrics,
            start = NOW - 30 * DAY, end = if (mode == "once") NOW else Account.NO_END, generation = 1,
        )
        server = FakeCollection(enrollment)
        store = MemorySharingStore(Sharing(enrollment), "t1")
        sync = SharingSync(store, server, source, MemorySyncStore(), sent, MemoryAggregateStore(), { time }, { FakeExport(source) }, server::poster)
    }

    private fun put(id: String, type: RecordType, start: Long, end: Long, vararg readings: Reading) {
        source.put(id, 0.0, start, type.wire)
        val record = HealthRecord(id, type.wire, start, end, modified = source.clock++, app = "com.example.watch", readings = readings.toList())
        source.records[id] = SourceRecord(record, RouteAnswer.None)
    }

    @Test
    fun `sends only what was agreed to, and only from the days agreed to`() = runTest {
        join()
        source.put("a", 70.0, NOW - DAY)
        source.put("old", 60.0, NOW - 31 * DAY)
        put("other", RecordType.HEIGHT, NOW - DAY, NOW - DAY, Reading("height", NOW - DAY, NOW - DAY, ReadingValue.Number(1.7)))
        assertNull(sync.sync(SyncReason.MANUAL)!!.failure)
        assertEquals(listOf(70.0), server.numbers())
        // Neither the ID the phone knows it by nor the app that recorded it.
        assertFalse(server.bodies.any { "\"a\"" in it || "com.example" in it })
        assertEquals(NOW, sync.sharing.lastSent)
    }

    @Test
    fun `a corrected record replaces the old one, and a deleted one goes`() = runTest {
        join()
        source.put("a", 70.0, NOW - DAY)
        source.put("b", 71.0, NOW - 2 * DAY)
        sync.sync(SyncReason.MANUAL)
        source.put("a", 72.0, NOW - DAY)
        source.delete("b")
        sync.sync(SyncReason.MANUAL)
        assertEquals(listOf(72.0), server.numbers())
        assertEquals(setOf("a"), sent.entries.keys)
    }

    @Test
    fun `an answer that got lost is made good, also when the record changed meanwhile`() = runTest {
        join()
        source.put("a", 70.0, NOW - DAY)
        server.loseAnswer = true
        assertNotNull(sync.sync(SyncReason.MANUAL)!!.failure)
        assertEquals("UNREACHABLE", sync.sharing.problem)
        assertNull(sync.sharing.lastSent)
        source.put("a", 72.0, NOW - DAY)
        assertNull(sync.sync(SyncReason.MANUAL)!!.failure)
        assertEquals(listOf(72.0), server.numbers())
        assertNull(sync.sharing.problem)
    }

    @Test
    fun `every reading of a long record is a row, and all go with it`() = runTest {
        join(metrics = listOf(metric(HEART, "count/min")))
        val readings = List(12_000) { Reading("beatsPerMinute", NOW - DAY + it * 1000, NOW - DAY + it * 1000, ReadingValue.Number(60.0 + it % 40)) }
        put("run", RecordType.HEART_RATE, NOW - DAY, NOW - DAY + 12_000_000, *readings.toTypedArray())
        sync.sync(SyncReason.MANUAL)
        assertEquals(12_000, server.rows.size)
        assertEquals(3, server.bodies.size)
        source.delete("run")
        sync.sync(SyncReason.MANUAL)
        assertEquals(0, server.rows.size)
    }

    @Test
    fun `sleep stages become Apple's, and a night without any is sleep`() = runTest {
        join(metrics = listOf(metric(SLEEP, null)))
        val start = NOW - DAY
        fun stage(index: Int, name: String) = Reading("stage", start + index * 1000, start + (index + 1) * 1000, ReadingValue.State(name))
        put("night", RecordType.SLEEP_SESSION, start, start + 5000, stage(0, "awake"), stage(1, "light"), stage(2, "deep"), stage(3, "rem"), stage(4, "out_of_bed"))
        put("plain", RecordType.SLEEP_SESSION, start - DAY, start - DAY + 5000)
        sync.sync(SyncReason.MANUAL)
        assertEquals(listOf(1, 2, 3, 4, 5), server.rows.values.map { it.getValue("category").jsonPrimitive.int }.sorted())
        assertTrue(server.rows.values.all { it.getValue("value") is JsonNull })
    }

    @Test
    fun `a share is a fraction, as Apple counts it`() = runTest {
        join(metrics = listOf(metric(FAT, "%")))
        put("fat", RecordType.BODY_FAT, NOW - DAY, NOW - DAY, Reading("percentage", NOW - DAY, NOW - DAY, ReadingValue.Number(21.0)))
        sync.sync(SyncReason.MANUAL)
        assertEquals(0.21, server.numbers().single(), 1e-9)
    }

    @Test
    fun `what Android only has something near is not sent under Apple's name`() {
        fun source(type: String, unit: String?, function: String = "raw", devices: String? = null) =
            SharedMetric("HKQuantityTypeIdentifier$type", function, true, unit, devices = devices).source(RecordType.entries)
        assertNull(source("DistanceWalkingRunning", "m"))
        assertNull(source("BasalEnergyBurned", "kcal"))
        assertNull(source("AppleExerciseTime", "min"))
        assertNull(source("StepCount", "count", devices = "watch"))
        assertNull(source("BodyMass", "lb"))
        assertEquals(RecordType.STEPS, source("StepCount", "count"))
        assertEquals(RecordType.BLOOD_PRESSURE, source("BloodPressureSystolic", "mmHg"))
        // Whatever Apple calls the same has a number here for at least one of its states.
        for (metric in Metric.entries.filter { it.states.isNotEmpty() && !it.related }) {
            assertTrue(metric.key, metric.states.keys.any { SharedServer.category(metric, it) != null })
        }
    }

    @Test
    fun `one copy is finished once all of it was sent`() = runTest {
        join(mode = "once")
        source.put("a", 70.0, NOW - DAY)
        source.access = source.access.copy(history = false)
        time = NOW + 1000
        sync.sync(SyncReason.MANUAL)
        assertEquals(emptyList<String>(), server.told)
        source.access = source.access.copy(history = true)
        sync.sync(SyncReason.MANUAL)
        assertEquals(listOf("finish"), server.told)
        assertTrue(sync.sharing.isOver)
        assertNull(sync.sync(SyncReason.MANUAL))
    }

    @Test
    fun `a pause counts at once, and is told when the server is back`() = runTest {
        join()
        server.away = true
        sync.pause()
        assertTrue(sync.sharing.isPaused)
        source.put("a", 70.0, NOW - DAY)
        assertNull(sync.sync(SyncReason.MANUAL))
        assertFalse(sync.settle())
        server.away = false
        assertTrue(sync.settle())
        assertEquals("paused", server.enrollment.status)

        // It goes on from now: what was recorded before stays here.
        sync.resume("session")
        time = NOW + 2 * DAY
        source.put("b", 71.0, NOW + DAY + 1)
        assertNull(sync.sync(SyncReason.MANUAL)!!.failure)
        assertEquals(listOf(71.0), server.numbers())
    }

    @Test
    fun `stopping can ask for everything to be deleted`() = runTest {
        join()
        server.away = true
        sync.stop(delete = true)
        assertTrue(sync.sharing.isOver)
        assertNull(store.token)
        server.away = false
        assertTrue(sync.settle())
        assertEquals(listOf("request-deletion"), server.told)
        assertEquals("requested", sync.sharing.enrollment.deletionStatus)
    }

    @Test
    fun `values are worked out here, and their records stay here`() = runTest {
        val average = SharedMetric(WEIGHT, "average", required = true, unit = "kg")
        val monthly = SharedMetric(WEIGHT, "max", required = true, unit = "kg", interval = "month")
        join(metrics = listOf(average, monthly, average.copy(function = "duration")))
        val day = Instant.ofEpochMilli(NOW).atZone(ZoneId.systemDefault()).toLocalDate().minusDays(2)
        val noon = day.atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        source.put("a", 70.0, noon)
        source.put("b", 72.0, noon + 1000)
        assertNull(sync.sync(SyncReason.MANUAL)!!.failure)
        // The month isn't over, and nobody agreed to the two readings.
        assertEquals(listOf(71.0), server.numbers())
        assertTrue(server.rows.keys.single().startsWith("$WEIGHT:average:"))
        source.put("b", 74.0, noon + 1000)
        sync.sync(SyncReason.MANUAL)
        assertEquals(listOf(72.0), server.numbers())
        assertNull(average.copy(function = "duration").source(RecordType.entries))
    }

    @Test
    fun `weeks and months count from the first day of the request`() = runTest {
        val zone = ZoneId.systemDefault()
        fun day(year: Int, month: Int, day: Int) = LocalDate.of(year, month, day).atStartOfDay(zone).toInstant().toEpochMilli()
        val month = BucketGrid(AggregateUnit.MONTH, zone, LocalDate.of(2026, 1, 31))
        assertEquals(listOf(day(2026, 1, 31), day(2026, 2, 28), day(2026, 3, 31)), month.starts(day(2026, 1, 31), day(2026, 4, 30)))
        assertEquals(day(2025, 12, 31), month.floor(day(2026, 1, 30)))
        assertEquals(day(2026, 1, 28), BucketGrid(AggregateUnit.WEEK, zone, LocalDate.of(2026, 2, 4)).floor(day(2026, 2, 3)))

        val weekly = SharedMetric(WEIGHT, "average", required = true, unit = "kg", interval = "week")
        join(metrics = listOf(weekly))
        val first = server.enrollment.start
        source.put("a", 70.0, first + 2 * DAY)
        source.put("b", 72.0, first + 6 * DAY)
        sync.sync(SyncReason.MANUAL)
        val start = server.rows.values.first { it.getValue("value") !is JsonNull }.getValue("start").jsonPrimitive.long
        assertTrue(start - first in 0 until DAY)
    }

    @Test
    fun `another phone that takes over ends it here until it is moved back`() = runTest {
        join()
        source.put("a", 70.0, NOW - DAY)
        server.change("session", "", "credential")
        assertNotNull(sync.sync(SyncReason.MANUAL)!!.failure)
        sync.take(server.enrollment)
        assertTrue(sync.sharing.held)
        sync.take(server.enrollment)
        assertTrue(sync.sharing.held)
        sync.moveHere("session")
        assertNull(sync.sync(SyncReason.MANUAL)!!.failure)
        assertEquals(listOf(70.0), server.numbers())
    }

    @Test
    fun `signing out holds it, and the same account lets it go on`() = runTest {
        join()
        sync.hold()
        assertNull(sync.sync(SyncReason.MANUAL))
        // Someone else signed in.
        sync.take(null)
        assertTrue(sync.sharing.held)
        sync.take(server.enrollment)
        assertNotNull(sync.sync(SyncReason.MANUAL))
    }

    @Test
    fun `links are read as the iPhone reads them`() {
        val id = "3f2b8c1e-0000-4000-8000-000000000001"
        val code = "a".repeat(43)
        assertEquals(SharedLink(id, code), SharedLink.parse("https://app.pulshealth.com/collect/$id#$code"))
        assertEquals(SharedLink(id, code), SharedLink.parse(" puls://collection?id=${id.uppercase()}&invite=$code\n"))
        assertEquals(SharedLink(id, null), SharedLink.parse("https://app.pulshealth.com/collect/$id"))
        assertNull(SharedLink.parse("https://app.pulshealth.example/collect/$id#$code"))
        assertNull(SharedLink.parse("https://app.pulshealth.com/join/$id"))
        assertNull(SharedLink.parse("puls://pair?id=$id"))
        for (broken in listOf(
            "https://app.pulshealth.com/collect/$id#short", "https://app.pulshealth.com/collect/1#$code",
            "puls://collection?id=$id&invite=$code&url=https://example.com", "puls://collection?id=$id&id=$id",
            "https://app.pulshealth.com:8443/collect/$id#$code",
        )) assertTrue(broken, SharedLink.isOne(broken) && runCatching { SharedLink.parse(broken) }.isFailure)
    }
}
