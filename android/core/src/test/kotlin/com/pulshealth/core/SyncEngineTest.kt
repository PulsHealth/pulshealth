package com.pulshealth.core

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private const val WEIGHT = "WeightRecord"
private const val WORKOUT = SyncEngine.WORKOUT

/** Health Connect in memory: records that can be edited, and a log of changes. */
private class FakeSource(private val pageSize: Int = 10) : RecordSource {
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

    fun delete(id: String) {
        records.remove(id)
        log += typeOf.getValue(id) to id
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

    override suspend fun history(type: String, before: Long?, pageToken: String?): HistoryPage {
        beforeHistoryPage()
        val all = records.values
            .filter { it.record.type == type && it.record.start < (before ?: Long.MAX_VALUE) }
            .filter { access.history || it.record.start >= oldestWithoutHistory }
            .sortedByDescending { it.record.start }
        val from = pageToken?.toInt() ?: 0
        val to = minOf(from + pageSize, all.size)
        return HistoryPage(if (from < to) all.subList(from, to) else emptyList(), if (to < all.size) "$to" else null)
    }

    override suspend fun route(recordID: String) = records[recordID]?.route ?: RouteAnswer.RecordGone
}

/** Follows the server's rules in docs/protocol/records.md, section 3. */
private class FakeServer : RecordsServer {
    val stored = mutableMapOf<String, HealthRecord>()
    val routes = mutableMapOf<String, WorkoutRoute>()
    val uploads = mutableListOf<Upload>()
    var failAt: Int? = null
    var loseAnswerAt: Int? = null
    var problem = ServerException.Problem.UNREACHABLE

    override suspend fun requireRecords() = Unit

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
        upload.deletions.forEach { stored.remove(it) }
        if (number == loseAnswerAt) throw ServerException(problem)
        return UploadAnswer(added = upload.records.size)
    }
}

class SyncEngineTest {
    private val source = FakeSource()
    private val store = MemorySyncStore()
    private val server = FakeServer()
    private val engine = SyncEngine(source, store, server)

    private suspend fun sync(reason: SyncReason = SyncReason.MANUAL) = engine.sync(listOf(WEIGHT, WORKOUT), reason)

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
            val engine = SyncEngine(source, MemorySyncStore(), server)
            repeat(42) { source.put("w$it", 1.0, start = (it / 3).toLong()) }
            if (lost) server.loseAnswerAt = n else server.failAt = n
            assertTrue(engine.sync(listOf(WEIGHT), SyncReason.MANUAL).stopped is ServerException)
            source.put("w3", 2.0, start = 1)
            source.delete("w40")
            assertNull(engine.sync(listOf(WEIGHT), SyncReason.MANUAL).failure)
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
        var allowed = 2
        val engine = SyncEngine(source, store, server, maySend = { allowed-- > 0 })
        val report = engine.sync(listOf(WEIGHT), SyncReason.MANUAL)
        assertNull(report.failure)
        assertEquals(20, server.stored.size)

        allowed = Int.MAX_VALUE
        // The other 15, and the last one again: others could have started in the same millisecond.
        assertEquals(16, engine.sync(listOf(WEIGHT), SyncReason.MANUAL).sent)
        assertSame()
    }
}
