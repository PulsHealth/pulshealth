package com.pulshealth.core

import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.export.BucketGrid
import com.pulshealth.core.export.ExportSource
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.ZonedDateTime
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private const val WEIGHT = "WeightRecord"
private const val WORKOUT = SyncEngine.WORKOUT

/** Health Connect in memory: records that can be edited, and a log of changes. */
internal class FakeSource(private val pageSize: Int = 10) : RecordSource {
    val records = linkedMapOf<String, SourceRecord>()
    private val log = mutableListOf<Pair<String, String>>() // type to ID
    private val typeOf = mutableMapOf<String, String>()
    var access = HealthAccess(setOf(WEIGHT, WORKOUT), background = true, history = true)
    var oldestWithoutHistory = 0L
    var expired = false
    var clock = 1_000L
    var beforeHistoryPage: () -> Unit = {}

    fun put(id: String, value: Double, start: Long = 100, type: String = WEIGHT, route: RouteAnswer = RouteAnswer.None) {
        val reading = Reading("weight", start, start, ReadingValue.Number(value))
        records[id] = SourceRecord(HealthRecord(id, type, start, start, modified = clock++, readings = listOf(reading)), route)
        typeOf[id] = type
        log += type to id
    }

    override var tellsAllDeletions = true

    fun delete(id: String) {
        records.remove(id)
        if (tellsAllDeletions) log += typeOf.getValue(id) to id
    }

    override suspend fun access() = access
    override suspend fun changesToken(type: String) = "${log.size}".also { expired = false }

    override suspend fun changes(type: String, token: String): ChangesPage {
        if (expired) return ChangesPage.Expired
        val from = token.toInt()
        val to = minOf(from + pageSize, log.size)
        val ids = log.subList(from, to).filter { it.first == type }.map { it.second }
        return ChangesPage.Page(
            ids.mapNotNull { records[it] }, ids.filter { it !in records }, "$to", hasMore = to < log.size,
        )
    }

    override suspend fun history(type: String, before: Long?, pageToken: String?, from: Long?): HistoryPage {
        beforeHistoryPage()
        val all = records.values
            .filter { it.record.type == type && it.record.start < (before ?: Long.MAX_VALUE) && it.record.start >= (from ?: 0) }
            .filter { access.history || it.record.start >= oldestWithoutHistory }
            .sortedByDescending { it.record.start }
        val from = pageToken?.toInt() ?: 0
        val to = minOf(from + pageSize, all.size)
        return HistoryPage(if (from < to) all.subList(from, to) else emptyList(), if (to < all.size) "$to" else null)
    }

    /** Not a plain sum: the higher of two readings that start together counts. */
    override suspend fun dayTotals(type: String, from: LocalDate, until: LocalDate): Map<LocalDate, Double> {
        sums += from to until
        return records.values.map { it.record }.filter { it.type == type }
            .groupBy { Instant.ofEpochMilli(it.start).atZone(ZoneOffset.UTC).toLocalDate() }
            .filterKeys { it >= from && it < until }
            .mapValues { (_, day) ->
                day.groupBy { it.start }.values.sumOf { same -> same.maxOf { (it.readings[0].value as ReadingValue.Number).value } }
            }
    }

    val sums = mutableListOf<Pair<LocalDate, LocalDate>>()

    val lookedUp = mutableListOf<String>()

    override suspend fun isGone(type: String, recordID: String): Boolean {
        lookedUp += recordID
        return recordID !in records
    }

    override suspend fun route(recordID: String) = records[recordID]?.route ?: RouteAnswer.RecordGone
}

/** What an export reads, from the same records. Sums are the day's, added up. */
internal class FakeExport(private val phone: FakeSource) : ExportSource {
    private fun records(type: String) = phone.records.values.filter { it.record.type == type }.sortedBy { it.record.start }

    override suspend fun access() = phone.access
    override suspend fun page(type: String, start: Long?, end: Long, pageToken: String?, pageSize: Int) =
        HistoryPage(records(type).filter { it.record.start < end && it.record.start >= (start ?: 0) }.take(pageSize), null)
    override suspend fun route(recordID: String) = RouteAnswer.None
    override suspend fun sums(type: String, field: String, unit: AggregateUnit, start: Long, end: Long): Map<Long, Double> {
        val grid = BucketGrid(unit, ZoneId.systemDefault())
        return records(type).map { it.record }.filter { it.start in start until end }.groupBy { grid.floor(it.start) }
            .mapValues { (_, all) -> all.sumOf { (it.readings[0].value as ReadingValue.Number).value } }
    }
}

/** Follows the server's rules in docs/protocol/records.md, section 3. */
internal class FakeServer : RecordsServer {
    val stored = mutableMapOf<String, HealthRecord>()
    val routes = mutableMapOf<String, WorkoutRoute>()
    val totals = sortedMapOf<LocalDate, Double>()
    val uploads = mutableListOf<Upload>()
    var failAt: Int? = null
    var loseAnswerAt: Int? = null
    var problem = ServerException.Problem.UNREACHABLE

    var listsAtOnce = 1_000

    override suspend fun requireRecords() = features
    var features = setOf("records", RecordsServer.AGGREGATES)

    override suspend fun recordIDs(type: String, from: Long, until: Long): Set<String> {
        check(until - from <= 35 * 86_400_000L)
        val ids = stored.values.filter { it.type == type && it.start in from..<until }.mapTo(HashSet()) { it.id }
        if (ids.size > listsAtOnce) throw ServerException(ServerException.Problem.REFUSED)
        return ids
    }

    override suspend fun send(upload: Upload, reason: String): UploadAnswer {
        val number = uploads.size
        uploads += upload
        if (number == failAt) throw ServerException(problem)
        val ids = upload.records.map { it.id } + upload.deletions
        check(ids.size == ids.toSet().size) { "an ID twice in one upload" }
        upload.records.forEach { new ->
            if ((stored[new.id]?.modified ?: 0) <= new.modified!!) stored[new.id] = new
        }
        upload.routes.forEach {
            check(it.recordID in stored) { "a route before its record" }
            routes[it.recordID] = it
        }
        upload.totals.forEach { if (it.value == null) totals.remove(it.date) else totals[it.date] = it.value }
        upload.deletions.forEach { stored.remove(it) }
        if (number == loseAnswerAt) throw ServerException(problem)
        return UploadAnswer(added = upload.records.size)
    }
}

class SyncEngineTest {
    private val source = FakeSource()
    private val store = MemorySyncStore()
    private val server = FakeServer()
    private var choice = Choice(setOf(WEIGHT, WORKOUT))
    private val engine = SyncEngine(source, store, server) { choice }

    private suspend fun sync(reason: SyncReason = SyncReason.MANUAL) = engine.sync(reason)

    private fun assertSame() = assertEquals(source.records.mapValues { it.value.record }, server.stored)

    @Test
    fun `history arrives newest first, and a second run sends nothing`() = runTest {
        repeat(35) { source.put("w$it", 70.0 + it, start = it.toLong()) }
        assertNull(sync().failure)
        assertSame()
        assertEquals("w34", server.uploads.first().records.first().id)
        val before = server.uploads.size
        sync()
        assertEquals(before, server.uploads.size)
    }

    @Test
    fun `edits and deletions follow`() = runTest {
        repeat(5) { source.put("w$it", 70.0, start = it.toLong()) }
        sync()
        source.put("w1", 71.5, start = 1)
        source.delete("w2")
        source.put("new", 80.0)
        source.delete("new") // written and gone between two runs
        val report = sync()
        assertEquals(2, report.deleted)
        assertSame()
    }

    @Test
    fun `whatever upload fails, the next runs finish without a gap`() = runTest {
        for (lost in listOf(false, true)) for (n in 0..4) {
            val source = FakeSource()
            val server = FakeServer()
            val engine = SyncEngine(source, MemorySyncStore(), server) { Choice(setOf(WEIGHT)) }
            repeat(42) { source.put("w$it", 1.0, start = (it / 3).toLong()) }
            if (lost) server.loseAnswerAt = n else server.failAt = n
            assertTrue(engine.sync(SyncReason.MANUAL).stopped is ServerException)
            source.put("w3", 2.0, start = 1)
            source.delete("w40")
            assertNull(engine.sync(SyncReason.MANUAL).failure)
            assertEquals("upload $n, lost $lost", source.records.mapValues { it.value.record }, server.stored)
        }
    }

    @Test
    fun `history goes on where it stopped`() = runTest {
        repeat(40) { source.put("w$it", 1.0, start = it.toLong()) }
        server.failAt = 2
        sync()
        server.uploads.clear()
        server.failAt = null
        sync()
        // Twenty were confirmed; only the last of those is read again.
        assertEquals(21, server.uploads.sumOf { it.records.size })
        assertSame()
    }

    @Test
    fun `what is written while history is read is not missed`() = runTest {
        repeat(25) { source.put("w$it", 1.0, start = it.toLong()) }
        var n = 0
        source.beforeHistoryPage = { source.put("during${n}", 1.0, start = 1_000L + n++) }
        sync()
        source.beforeHistoryPage = {}
        sync()
        assertSame()
    }

    @Test
    fun `an expired bookmark reads everything again`() = runTest {
        repeat(3) { source.put("w$it", 1.0, start = it.toLong()) }
        sync()
        source.put("w1", 2.0, start = 1)
        source.expired = true
        assertNull(sync().failure)
        assertSame()
    }

    @Test
    fun `an older Health Connect does not tell of every deletion, so the last days are compared`() = runTest {
        val day = 86_400_000L
        var now = Instant.ofEpochMilli(100 * day).atZone(ZoneOffset.UTC)
        val engine = SyncEngine(source, store, server, now = { now }) { Choice(setOf(WEIGHT)) }
        source.tellsAllDeletions = false
        source.put("1 days", 70.0, start = 99 * day)
        engine.sync(SyncReason.FOREGROUND)
        for (age in listOf(2, 3, 28, 40)) source.put("$age days", 70.0, start = (100 - age) * day)
        engine.sync(SyncReason.FOREGROUND)
        assertEquals(5, server.stored.size)

        // What lies further back may not be readable, so it stays.
        for (age in listOf(1, 28, 40)) source.delete("$age days")
        engine.sync(SyncReason.FOREGROUND)
        assertEquals(5, server.stored.size)
        now = now.plusHours(1)
        assertEquals(2, engine.sync(SyncReason.FOREGROUND).deleted)
        assertEquals(setOf("2 days", "3 days", "40 days"), server.stored.keys.toSet())

        source.delete("2 days")
        assertEquals(0, engine.sync(SyncReason.MANUAL).deleted)
        now = now.plusMinutes(5)
        assertEquals(1, engine.sync(SyncReason.MANUAL).deleted)
    }

    @Test
    fun `what was deleted while nobody followed is deleted on the server`() = runTest {
        val day = 86_400_000L
        val now = System.currentTimeMillis()
        repeat(60) { source.put("w$it", 1.0, start = now - it * day) }
        server.listsAtOnce = 20
        sync()
        source.expired = true
        source.records -= listOf("w3", "w50")
        source.put("w10", 2.0, start = now - 20 * day)
        // Android may have thrown away the oldest by itself.
        source.records -= listOf("w58", "w59")
        server.failAt = server.uploads.size + 6 // the first deletion
        sync()
        server.failAt = null
        assertEquals(2, sync().deleted)
        assertEquals(source.records.keys + listOf("w58", "w59"), server.stored.keys)
        source.lookedUp.clear()
        sync()
        assertEquals(emptyList<String>(), source.lookedUp)
    }

    @Test
    fun `access that was off reads the type again`() = runTest {
        source.put("w1", 1.0)
        sync()
        source.access = source.access.copy(types = setOf(WORKOUT))
        assertTrue(sync().types.getValue(WEIGHT).noAccess)
        source.put("w1", 2.0)
        assertEquals(1.0, (server.stored.getValue("w1").readings[0].value as ReadingValue.Number).value, 0.0)
        source.access = source.access.copy(types = setOf(WEIGHT, WORKOUT))
        sync()
        assertSame()
    }

    @Test
    fun `access to older data continues below what was reached`() = runTest {
        repeat(30) { source.put("w$it", 1.0, start = it.toLong()) }
        source.access = source.access.copy(history = false)
        source.oldestWithoutHistory = 20
        sync()
        assertEquals(10, server.stored.size)
        server.uploads.clear()
        source.access = source.access.copy(history = true)
        sync()
        assertSame()
        assertEquals(21, server.uploads.sumOf { it.records.size })
    }

    @Test
    fun `without background access nothing is read or recorded`() = runTest {
        source.put("w1", 1.0)
        source.access = source.access.copy(background = false)
        assertTrue(sync(SyncReason.PERIODIC).needsBackgroundAccess)
        assertEquals(TypeProgress(), store.progress(WEIGHT))
        assertTrue(server.uploads.isEmpty())
    }

    @Test
    fun `a refused type does not hold up the next, an absent server does`() = runTest {
        source.put("w1", 1.0)
        source.put("run", 1.0, type = WORKOUT)
        server.failAt = 0
        server.problem = ServerException.Problem.REFUSED
        val report = sync()
        assertNull(report.stopped)
        assertTrue(report.types.getValue(WEIGHT).failure is ServerException)
        assertEquals(setOf("run"), server.stored.keys)

        server.failAt = server.uploads.size
        server.problem = ServerException.Problem.UNREACHABLE
        source.put("run", 2.0, type = WORKOUT)
        assertFalse(WORKOUT in sync().types)
    }

    @Test
    fun `one type can be synced alone, and its newest record is kept`() = runTest {
        source.put("w1", 1.0, start = 100)
        source.put("w2", 1.0, start = 300)
        source.put("run", 1.0, type = WORKOUT)
        assertEquals(setOf(WEIGHT), engine.sync(SyncReason.MANUAL, only = WEIGHT).types.keys)
        assertEquals(setOf("w1", "w2"), server.stored.keys)
        source.put("w3", 1.0, start = 200)
        sync()
        assertEquals(300L, store.progress(WEIGHT).newest)
        assertSame()
    }

    @Test
    fun `started over, everything is sent again and leftovers are deleted`() = runTest {
        val now = System.currentTimeMillis()
        repeat(12) { source.put("w$it", 1.0, start = now - it * 1_000) }
        sync()
        source.records -= "w4"
        store.commit(WEIGHT, TypeProgress(compareBefore = 0))
        val report = sync()
        assertEquals(11, report.types.getValue(WEIGHT).sent)
        assertEquals(1, report.deleted)
        assertSame()
    }

    @Test
    fun `a map waits until the app is open and allowed`() = runTest {
        val route = WorkoutRoute("run", listOf(RoutePoint(1, 45.0, 9.0)))
        source.put("run", 1.0, type = WORKOUT, route = RouteAnswer.NeedsConsent)
        sync(SyncReason.PERIODIC)
        assertEquals(listOf("run"), store.waitingRoutes())
        sync()
        assertEquals(listOf("run"), store.waitingRoutes())
        source.records["run"] = source.records.getValue("run").copy(route = RouteAnswer.Available(route))
        sync(SyncReason.PERIODIC)
        assertTrue(server.routes.isEmpty())
        assertEquals(1, sync(SyncReason.FOREGROUND).types.getValue(WORKOUT).routes)
        assertEquals(route, server.routes["run"])
        assertTrue(store.waitingRoutes().isEmpty())
    }

    @Test
    fun `a map already allowed travels with its workout`() = runTest {
        val route = WorkoutRoute("run", listOf(RoutePoint(1, 45.0, 9.0)))
        source.put("run", 1.0, type = WORKOUT, route = RouteAnswer.Available(route))
        sync()
        assertEquals(route, server.routes["run"])
        assertEquals(1, server.uploads.size)
    }

    @Test
    fun `a pause stops a run before its next upload, and it goes on later`() = runTest {
        repeat(35) { source.put("w$it", it.toDouble(), start = 1_000L - it) }
        val on = Choice(setOf(WEIGHT))
        var uploads = 2
        val engine = SyncEngine(source, store, server) { if (server.uploads.size < uploads) on else Choice(emptySet()) }
        assertNull(engine.sync(SyncReason.MANUAL).failure)
        assertEquals(20, server.stored.size)

        uploads = 100
        // The other 15, and the last one again: others could have started in the same millisecond.
        assertEquals(16, engine.sync(SyncReason.MANUAL).sent)
        assertSame()
    }

    @Test
    fun `the first day can move either way without a gap`() = runTest {
        repeat(40) { source.put("w$it", 70.0, start = it.toLong()) }
        fun assertFrom(start: Long) =
            assertEquals(source.records.filterValues { it.record.start >= start }.keys, server.stored.keys)

        choice = choice.copy(from = 30)
        sync()
        assertFrom(30)
        source.put("w3", 71.0, start = 3) // too early to be sent
        sync()
        assertFrom(30)
        choice = choice.copy(from = 20)
        sync()
        assertFrom(20)

        choice = choice.copy(from = 35)
        sync()
        source.put("w25", 72.0, start = 25) // changed while it was out of reach
        sync()
        choice = choice.copy(from = null)
        sync()
        assertSame()
    }

    @Test
    fun `maps switched off wait until they are on`() = runTest {
        val route = WorkoutRoute("run", listOf(RoutePoint(1, 1.0, 2.0)))
        source.put("run", 1.0, type = WORKOUT, route = RouteAnswer.Available(route))
        choice = choice.copy(maps = false)
        sync()
        assertEquals(setOf("run"), server.stored.keys)
        assertTrue(server.routes.isEmpty())
        choice = choice.copy(maps = true)
        sync()
        assertEquals(route, server.routes["run"])
    }

    @Test
    fun `one copy holds its days and nothing else, also after a failure`() = runTest {
        repeat(45) { source.put("w$it", 70.0, start = it / 2L) }
        val route = WorkoutRoute("run", listOf(RoutePoint(1, 1.0, 2.0)))
        source.put("run", 1.0, start = 12, type = WORKOUT, route = RouteAnswer.Available(route))
        source.put("other", 1.0, start = 13, type = WORKOUT, route = RouteAnswer.NeedsConsent)
        for (n in 0..3) {
            val server = FakeServer().apply { failAt = n }
            val copy = OneCopy(source, server, listOf(WEIGHT, WORKOUT), maps = true, period = 5L until 20L)
            assertTrue(runCatching { copy.send() }.exceptionOrNull() is ServerException)
            copy.send()
            assertEquals(source.records.filterValues { it.record.start in 5L..19L }.keys, server.stored.keys)
            assertEquals(mapOf(WEIGHT to 30, WORKOUT to 2), copy.sent)
            assertEquals(setOf("run"), server.routes.keys)
            assertEquals(setOf("other"), copy.waitingRoutes)
        }
    }
}

class DayTotalsTest {
    private val steps = "StepsRecord"
    private val source = FakeSource().apply { access = access.copy(types = setOf(steps)) }
    private val server = FakeServer()
    private val totals = MemoryDayTotalsStore()
    private var now = ZonedDateTime.of(2026, 12, 25, 12, 0, 0, 0, ZoneOffset.UTC)
    private var from: Long? = null
    private val engine = SyncEngine(source, MemorySyncStore(), server, totals = totals, now = { now }) { Choice(setOf(steps), from = from) }

    private fun day(before: Long) = now.toLocalDate().minusDays(before)
    private fun at(before: Long) = now.minusDays(before).toInstant().toEpochMilli()
    private fun put(id: String, value: Double, before: Long) = source.put(id, value, at(before), steps)
    private suspend fun sync() = assertNull(engine.sync(SyncReason.MANUAL).failure)

    @Test
    fun `each day has one total, and only changed days are summed again`() = runTest {
        for (day in 0L..800L) put("d$day", 100.0 + day, day)
        put("watch", 9_000.0, 3) // at the same time as the phone's
        sync()
        assertEquals(801, server.totals.size)
        assertEquals(9_000.0, server.totals[day(3)]!!, 0.0)
        assertTrue(source.sums.all { (from, until) -> until <= from.plusDays(366) })

        source.sums.clear()
        sync()
        assertEquals(emptyList<Any>(), source.sums)

        put("late", 50.0, 5)
        put("d3", 1.0, 3)
        sync()
        assertEquals(listOf(day(5) to day(-1)), source.sums)
        assertEquals(105.0, server.totals[day(5)]!!, 0.0)

        // A new day goes on from the last sum.
        source.sums.clear()
        now = now.plusDays(2)
        sync()
        assertEquals(listOf(day(2) to day(-1)), source.sums)
    }

    @Test
    fun `a deletion clears its day, an old one with the next full sum`() = runTest {
        put("new", 10.0, 2)
        put("old", 20.0, 200)
        put("oldest", 30.0, 300)
        sync()
        source.delete("new")
        source.delete("old")
        sync()
        assertEquals(setOf(day(300), day(200)), server.totals.keys)
        now = now.plusDays(1)
        sync()
        assertEquals(setOf(day(301)), server.totals.keys)
        source.sums.clear()
        sync()
        assertEquals(emptyList<Any>(), source.sums)
    }

    @Test
    fun `without access to older data an empty old day clears nothing`() = runTest {
        put("a", 10.0, 100)
        put("b", 10.0, 1)
        sync()
        source.access = source.access.copy(history = false)
        source.records.clear() // Health Connect shows neither any more
        now = now.plusDays(31)
        sync()
        assertEquals(setOf(day(131), day(32)), server.totals.keys)
    }

    @Test
    fun `no day before the first one chosen, until an earlier one is`() = runTest {
        for (day in 0L..20L) put("d$day", 1.0, day)
        from = day(5).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
        sync()
        assertEquals(6, server.totals.size)
        from = null
        sync()
        assertEquals(21, server.totals.size)
    }

    @Test
    fun `a failure anywhere leaves no day out`() = runTest {
        for (n in 0..3) {
            val source = FakeSource().apply { access = access.copy(types = setOf(steps)) }
            val server = FakeServer().apply { failAt = n }
            val engine = SyncEngine(source, MemorySyncStore(), server, now = { now }) { Choice(setOf(steps)) }
            for (day in 0L..25L) source.put("d$day", 1.0, at(day), steps)
            engine.sync(SyncReason.MANUAL)
            source.put("d4", 7.0, at(4), steps)
            assertNull(engine.sync(SyncReason.MANUAL).failure)
            assertEquals("upload $n", 26, server.totals.size)
            assertEquals(7.0, server.totals[day(4)]!!, 0.0)
        }
    }
}
