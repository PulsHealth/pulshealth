package com.pulshealth.core

import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.export.ExportSource
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private const val HEART = "HeartRateRecord"
private const val STEPS = "StepsRecord"
private val zone: ZoneId = ZoneId.of("Europe/Rome")

private fun at(text: String) = LocalDateTime.parse(text).atZone(zone).toInstant().toEpochMilli()

/** Health Connect in memory, for the records' engine and for the values. */
private class Phone : ExportSource, RecordSource {
    val records = mutableListOf<HealthRecord>()
    var access = HealthAccess(setOf(HEART, STEPS), background = true, history = true)
    var steps = mutableMapOf<LocalDate, Double>()
    var fails: Exception? = null
    var reads = 0

    fun heart(time: String, value: Double) {
        val start = at(time)
        records += HealthRecord("h${records.size}", HEART, start, start, readings = listOf(Reading("beatsPerMinute", start, start, ReadingValue.Number(value))))
    }

    override suspend fun access() = access

    override suspend fun page(type: String, start: Long?, end: Long, pageToken: String?, pageSize: Int): HistoryPage {
        fails?.let { throw it }
        reads++
        val walked = steps.keys.map { HealthRecord("s$it", STEPS, at("${it}T12:00"), at("${it}T12:10")) }
        val all = (records + walked).filter { it.type == type && it.start < end && it.start >= (start ?: 0) }.sortedBy { it.start }
        return HistoryPage(all.take(pageSize).map { SourceRecord(it) }, null).also { check(all.size <= pageSize || pageSize == 1) }
    }

    override suspend fun sums(type: String, field: String, unit: AggregateUnit, start: Long, end: Long): Map<Long, Double> {
        check(unit == AggregateUnit.DAY)
        return steps.mapKeys { at("${it.key}T00:00") }.filterKeys { it in start until end }
    }

    override suspend fun changesToken(type: String) = ""
    override suspend fun changes(type: String, token: String) = ChangesPage.Page(emptyList(), emptyList(), "", false)
    override suspend fun history(type: String, before: Long?, pageToken: String?, from: Long?) = error("records are not wanted")
    override suspend fun dayTotals(type: String, from: LocalDate, until: LocalDate) = emptyMap<LocalDate, Double>()
    override suspend fun isGone(type: String, recordID: String) = false
    override suspend fun route(recordID: String) = RouteAnswer.None
}

private class Values : RecordsServer {
    val stored = mutableMapOf<Pair<String, Long>, Double>()
    val uploads = mutableListOf<List<AggregateValue>>()
    var features = setOf("records", RecordsServer.AGGREGATES)
    var failAt: Int? = null
    override suspend fun requireRecords() = features
    override suspend fun recordIDs(type: String, from: Long, until: Long) = emptySet<String>()
    override suspend fun send(upload: Upload, reason: String): UploadAnswer {
        check(upload.records.isEmpty())
        uploads += upload.aggregates
        if (uploads.size - 1 == failAt) throw ServerException(ServerException.Problem.UNREACHABLE)
        for (it in upload.aggregates) {
            val key = it.series.function.wire to it.start
            it.value?.let { value -> stored[key] = value } ?: stored.remove(key)
        }
        return UploadAnswer()
    }
}

class AggregateSyncTest {
    private val phone = Phone()
    private val server = Values()
    private val average = AggregateSeries(HEART, "beatsPerMinute", AggregateFunction.AVERAGE, AggregateUnit.HOUR)
    private val highest = average.copy(function = AggregateFunction.MAX)
    private val steps = AggregateSeries(STEPS, "count", AggregateFunction.SUM)
    private var choice = Choice(emptySet(), aggregates = setOf(average))
    private var now: ZonedDateTime = LocalDateTime.parse("2026-12-20T10:30").atZone(zone)
    private val engine = SyncEngine(phone, MemorySyncStore(), server, now = { now }, values = { phone }) { choice }

    private suspend fun sync(reason: SyncReason = SyncReason.PERIODIC) = engine.sync(reason)
    private fun hours(function: String = "average") = server.stored.filterKeys { it.first == function }.mapKeys { it.key.second }

    @Test
    fun `values go without the records, only of hours that are over, newest first`() = runTest {
        phone.heart("2026-03-01T08:10", 60.0)
        phone.heart("2026-12-20T09:10", 70.0)
        phone.heart("2026-12-20T09:20", 80.0)
        phone.heart("2026-12-20T10:10", 99.0)
        val report = sync()
        assertNull(report.failure)
        assertEquals(mapOf(at("2026-03-01T08:00") to 60.0, at("2026-12-20T09:00") to 75.0), hours())
        assertEquals(2, report.values)
        assertEquals(at("2026-12-20T09:00"), server.uploads.first().single().start)
        // Nothing is said about hours without a reading, and a moment later nothing at all.
        assertEquals(2, server.uploads.size)
        sync()
        assertEquals(2, server.uploads.size)
        now = now.plusHours(1)
        sync()
        assertEquals(99.0, hours()[at("2026-12-20T10:00")])
    }

    @Test
    fun `a late or deleted reading of the last week changes its hour, an older one within a month`() = runTest {
        phone.heart("2026-06-01T08:10", 60.0)
        phone.heart("2026-06-02T08:10", 61.0)
        phone.heart("2026-12-18T09:10", 70.0)
        phone.heart("2026-12-18T11:10", 90.0)
        sync()
        phone.records.removeAll { it.start == at("2026-12-18T11:10") || it.start == at("2026-06-02T08:10") }
        phone.heart("2026-12-18T09:40", 80.0)
        now = now.plusHours(2)
        sync()
        assertEquals(mapOf(at("2026-06-01T08:00") to 60.0, at("2026-06-02T08:00") to 61.0, at("2026-12-18T09:00") to 75.0), hours())
        now = now.plusDays(31)
        sync()
        assertEquals(mapOf(at("2026-06-01T08:00") to 60.0, at("2026-12-18T09:00") to 75.0), hours())
    }

    @Test
    fun `what Android deleted by itself stays on the server`() = runTest {
        phone.heart("2026-01-01T08:10", 60.0)
        phone.heart("2026-12-18T09:10", 70.0)
        sync()
        phone.records.removeAt(0)
        now = now.plusDays(40)
        sync()
        assertEquals(60.0, hours()[at("2026-01-01T08:00")])
    }

    @Test
    fun `without access to older data nothing older is sent or cleared`() = runTest {
        phone.heart("2026-06-01T08:10", 60.0)
        phone.heart("2026-12-18T09:10", 70.0)
        sync()
        phone.access = phone.access.copy(history = false)
        val old = phone.records.removeAt(0)
        now = now.plusDays(35)
        sync()
        val clearing = server.uploads.drop(2).flatten().filter { it.value == null }
        assertTrue(clearing.all { it.start >= at("2026-12-25T10:30") })
        assertEquals(60.0, hours()[at("2026-06-01T08:00")])
        // And back again.
        phone.records += old.copy(readings = old.readings.map { it.copy(value = ReadingValue.Number(65.0)) })
        phone.access = phone.access.copy(history = true)
        now = now.plusHours(1)
        sync()
        assertEquals(65.0, hours()[at("2026-06-01T08:00")])
    }

    @Test
    fun `an interrupted run goes on where it stopped`() = runTest {
        for (day in 1..28 step 3) for (month in 1..11) phone.heart("2026-%02d-%02dT08:10".format(month, day), 50.0 + month)
        server.failAt = 2
        assertTrue(sync().stopped is ServerException)
        val confirmed = server.stored.size
        assertTrue(confirmed in 1 until phone.records.size)
        server.failAt = null
        server.uploads.clear()
        now = now.plusMinutes(1)
        assertNull(sync().failure)
        assertEquals(phone.records.size, server.stored.size)
        assertEquals(phone.records.size - confirmed, server.uploads.sumOf { it.size })
    }

    @Test
    fun `a first day, and an earlier one later`() = runTest {
        phone.heart("2026-02-01T08:10", 60.0)
        phone.heart("2026-06-01T08:10", 61.0)
        phone.heart("2026-12-18T09:10", 70.0)
        choice = choice.copy(from = at("2026-06-01T00:00"))
        sync()
        assertEquals(2, hours().size)
        choice = choice.copy(from = null)
        now = now.plusHours(1)
        sync()
        assertEquals(3, hours().size)
    }

    @Test
    fun `days of Health Connect's own sums, and a second value of the same type`() = runTest {
        phone.steps[LocalDate.parse("2026-12-19")] = 8_000.0
        phone.steps[LocalDate.parse("2026-12-20")] = 3_000.0
        phone.heart("2026-12-18T09:10", 70.0)
        phone.heart("2026-12-18T09:20", 90.0)
        choice = Choice(emptySet(), aggregates = setOf(average, steps))
        sync()
        assertEquals(mapOf(at("2026-12-19T00:00") to 8_000.0), hours("sum"))
        choice = choice.copy(aggregates = setOf(average, highest, steps))
        sync()
        assertEquals(mapOf(at("2026-12-18T09:00") to 90.0), hours("max"))
    }

    @Test
    fun `a server that doesn't take them gets none, and a paused one neither`() = runTest {
        phone.heart("2026-12-18T09:10", 70.0)
        server.features = setOf("records")
        assertNull(sync().failure)
        server.features += RecordsServer.AGGREGATES
        choice = Choice(emptySet())
        sync()
        assertTrue(server.uploads.isEmpty())
    }

    @Test
    fun `a failed read is an error and never an empty hour`() = runTest {
        phone.heart("2026-12-18T09:10", 70.0)
        sync()
        val before = server.uploads.size
        phone.fails = IllegalStateException("no answer")
        now = now.plusHours(2)
        assertEquals("no answer", sync().aggregates.getValue(average).failure?.message)
        phone.fails = SourceBusyException()
        assertTrue(sync(SyncReason.MANUAL).stopped is SourceBusyException)
        assertEquals(before, server.uploads.size)
    }
}
