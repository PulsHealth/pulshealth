package com.pulshealth.core.member

import com.pulshealth.core.FakeExport
import com.pulshealth.core.FakeServer
import com.pulshealth.core.FakeSource
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.MemoryAggregateStore
import com.pulshealth.core.MemoryDayTotalsStore
import com.pulshealth.core.MemorySyncStore
import com.pulshealth.core.Reading
import com.pulshealth.core.ReadingValue
import com.pulshealth.core.RecordType
import com.pulshealth.core.RoutePoint
import com.pulshealth.core.RouteAnswer
import com.pulshealth.core.ServerException
import com.pulshealth.core.SourceRecord
import com.pulshealth.core.SyncReason
import com.pulshealth.core.WorkoutRoute
import com.pulshealth.core.member.MemberClient.Change
import com.pulshealth.core.member.Membership.Phase
import java.util.UUID
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

private const val WEIGHT = "HKQuantityTypeIdentifierBodyMass"
private const val WORKOUT = "HKWorkoutTypeIdentifier"
private const val PROTEIN = "HKQuantityTypeIdentifierDietaryProtein"
private const val CAFFEINE = "HKQuantityTypeIdentifierDietaryCaffeine"
private const val DAY = 86_400_000L
private const val NOW = 1_797_857_280_000

/** PulsHealth as `web/lib/business/phone.ts` answers one person's phone. */
private class FakePulsHealth(var connection: Connection) : MemberClient {
    val checkIns = mutableListOf<CheckIn>()
    val requests = mutableListOf<JoinRequest>()
    var asked = 0
    var away = false
    var refusal: MemberRefusal? = null
    var loseAnswer = false
    var onAsk: () -> Unit = {}

    private fun answer(): Connection {
        if (away) throw ServerException(ServerException.Problem.UNREACHABLE)
        refusal?.let { throw it }
        return connection
    }

    override suspend fun invitation(code: String) = error("not asked")

    override suspend fun join(code: String, request: JoinRequest): MemberClient.Joined {
        requests += request
        return MemberClient.Joined("pmt", answer())
    }

    override suspend fun connection(token: String): Connection {
        asked++
        onAsk()
        return answer()
    }

    override suspend fun checkIn(token: String, checkIn: CheckIn): Connection {
        answer()
        checkIn.types.forEach { assertTrue(it.type, it.type in connection.agreed) }
        if (checkIns.none { it.id == checkIn.id }) checkIns += checkIn
        if (loseAnswer) throw ServerException(ServerException.Problem.UNREACHABLE).also { loseAnswer = false }
        return connection
    }

    override suspend fun select(token: String, selection: List<String>): Connection {
        answer()
        connection = connection.copy(selection = selection)
        return connection
    }

    override suspend fun change(token: String, change: Change): Connection {
        answer()
        connection = when (change) {
            Change.PAUSE -> connection.copy(sending = false, pausedBy = "person")
            Change.RESUME -> connection.copy(sending = true, pausedBy = null)
            Change.LEAVE -> connection.copy(sending = false)
        }
        return connection
    }

    /** Records of one item that were reported, over all check-ins. */
    fun reported(key: String) = checkIns.sumOf { it.types.find { type -> type.type == key }?.records ?: 0 }
}

internal class MemoryMemberStore(membership: Membership, override var memberToken: String?, override var serverToken: String?) : MemberStore {
    // As text, as on the phone.
    private var text = Json.encodeToString(Membership.serializer(), membership)
    override fun read() = Json.decodeFromString(Membership.serializer(), text)
    override fun write(membership: Membership) {
        text = Json.encodeToString(Membership.serializer(), membership)
    }
    override fun forgetTokens() {
        memberToken = null
        serverToken = null
    }
}

class MemberSyncTest {
    private val source = FakeSource().apply {
        access = HealthAccess(RecordType.entries.mapTo(HashSet()) { it.wire }, background = true, history = true)
    }
    private val business = FakeServer()
    private var tokens = mutableListOf<String>()
    private var validToken = "pcm_1"
    private var time = NOW
    private var items = listOf(
        Item(WEIGHT, "Weight", optional = false), Item(WORKOUT, "Workouts", optional = true),
        Item(Item.ROUTES, "Workout routes", optional = true), Item(PROTEIN, "Protein", optional = false),
        Item(CAFFEINE, "Caffeine", optional = true),
    )
    private val all = items.map { it.key }
    private val pulsHealth = FakePulsHealth(
        Connection(
            sending = true, selection = all, agreed = all, historyStart = NOW - 30 * DAY,
            server = Connection.Server("https://sync.example.com", "5ea4d000-0000-4000-8000-000000000009", "pcm_1"),
        ),
    )
    private lateinit var store: MemoryMemberStore
    private lateinit var sync: MemberSync
    private val progress = MemorySyncStore()

    private suspend fun join(selection: List<String> = all, cadence: String = "ongoing", offered: Collection<RecordType> = RecordType.entries) {
        val invitation = Invitation(
            Invitation.Business("Northside Strength", true),
            Invitation.Collection("Share your training", items, cadence, server = "sync.example.com"),
            known = "name", asksName = true, consentVersion = "1",
        )
        val application = Application(
            host = "app.pulshealth.com", code = "7KQ2M4XY", invitation = invitation, knownAs = "Rosa", email = null, selection = selection,
        )
        val joined = MemberSync.join(application, pulsHealth, offered, time)
        store = MemoryMemberStore(joined.membership, joined.memberToken, joined.serverToken)
        sync = MemberSync(
            store, pulsHealth, source, progress, MemoryDayTotalsStore(), MemoryAggregateStore(), "phone",
            MemberSync.Facts("1.0 (1)", "Android 17"), { time }, { FakeExport(source) },
        ) { server, device ->
            tokens += server.token
            assertNotEquals("phone", device)
            if (server.token != validToken) object : com.pulshealth.core.RecordsServer by business {
                override suspend fun requireRecords() = throw ServerException(ServerException.Problem.WRONG_TOKEN)
            } else business
        }
    }

    private suspend fun run(reason: SyncReason = SyncReason.MANUAL) {
        time += 120_000
        assertNull(sync.sync(reason)?.failure)
    }

    private fun weight(start: Long = time - DAY) = UUID.randomUUID().toString().also { source.put(it, 71.5, start) }

    private fun meal(protein: Double?, caffeine: Double?): String = UUID.randomUUID().toString().also {
        source.put(it, 0.0, time - DAY, RecordType.NUTRITION.wire)
        fun reading(name: String, value: Double?) = value?.let { Reading(name, time - DAY, time - DAY, ReadingValue.Number(value)) }
        source.records[it] = SourceRecord(
            source.records.getValue(it).record.copy(
                clientID = "secret", readings = listOfNotNull(reading("protein", protein), reading("caffeine", caffeine), reading("sugar", 9.0)),
            ),
        )
    }

    private fun values() = business.stored.values.map { record -> record.readings.map { it.field } }

    @Test
    fun `records go under IDs of their own, and later changes and deletions find them`() = runTest {
        val first = weight()
        val second = weight()
        join(selection = listOf(WEIGHT))
        run()
        assertEquals(2, business.stored.size)
        assertTrue(business.stored.keys.none { it == first || it == second })
        source.delete(first)
        run()
        assertEquals(1, business.stored.size)

        // Deleted while nobody followed: the IDs have to be read back.
        weight(start = time - 10 * DAY)
        run()
        source.delete(second)
        source.expired = true
        run()
        assertEquals(1, business.stored.size)
        assertTrue(second in source.lookedUp)

        val ids = MemberIDs("phone", "a")
        assertEquals(first, ids.ours(ids.theirs(first)))
        assertNotEquals(ids.theirs(first), MemberIDs("phone", "b").theirs(first))
        assertNotEquals(ids.device, MemberIDs("phone", "b").device)
    }

    @Test
    fun `only what was agreed to leaves, down to the parts of a record`() = runTest {
        weight(start = time - 60 * DAY)
        meal(protein = 30.0, caffeine = 80.0)
        meal(protein = null, caffeine = 95.0)
        source.put(UUID.randomUUID().toString(), 60.0, time - DAY, "HeartRateRecord")
        join(selection = listOf(WEIGHT, PROTEIN))
        run()
        assertEquals(listOf(listOf("protein")), values())
        assertNull(business.stored.values.single().clientID)
        assertEquals(1, pulsHealth.reported(PROTEIN))
        // Weight is older than the invitation asks for, so this phone has none.
        assertEquals(true, pulsHealth.checkIns.last().types.single { it.type == WEIGHT }.empty)
    }

    @Test
    fun `an item switched on later sends its part of records that went before`() = runTest {
        meal(protein = 30.0, caffeine = 80.0)
        meal(protein = null, caffeine = 95.0)
        join()
        val caffeine = items.last()
        sync.set(caffeine, on = false)
        assertFalse(CAFFEINE in pulsHealth.connection.selection)
        run()
        assertEquals(listOf(listOf("protein")), values())
        sync.set(caffeine, on = true)
        run()
        assertEquals(setOf(listOf("protein", "caffeine"), listOf("caffeine")), values().toSet())
        // One that is needed has no switch.
        sync.set(items.first(), on = false)
        assertTrue(WEIGHT in pulsHealth.connection.selection)
    }

    @Test
    fun `maps go only with their switch, and stop with workouts`() = runTest {
        val id = UUID.randomUUID().toString()
        val route = WorkoutRoute(id, listOf(RoutePoint(time - DAY, 45.0, 9.0)))
        source.put(id, 1.0, time - DAY, "ExerciseSessionRecord", RouteAnswer.Available(route))
        join()
        sync.set(items[2], on = false)
        run()
        assertEquals(0, business.routes.size)
        assertEquals(1, business.stored.size)
        sync.set(items[2], on = true)
        run()
        assertEquals(business.stored.keys, business.routes.keys)
        assertEquals(1, pulsHealth.reported(Item.ROUTES))
        sync.set(items[1], on = false)
        assertFalse(Item.ROUTES in pulsHealth.connection.selection)
    }

    @Test
    fun `counts reach PulsHealth once, also when an answer is lost`() = runTest {
        repeat(3) { weight() }
        join()
        pulsHealth.loseAnswer = true
        run()
        weight()
        run()
        assertEquals(4, pulsHealth.reported(WEIGHT))
        assertNull(sync.membership.outbox)
        val before = pulsHealth.checkIns.size
        run(SyncReason.PERIODIC)
        assertEquals("nothing new in the background", before, pulsHealth.checkIns.size)
        time += DAY
        run(SyncReason.PERIODIC)
        assertEquals(before + 1, pulsHealth.checkIns.size)
    }

    @Test
    fun `a pause counts before PulsHealth hears of it, and its days can be left out`() = runTest {
        join()
        pulsHealth.away = true
        sync.pause()
        weight(time)
        run()
        assertEquals(0, business.uploads.size)
        pulsHealth.away = false
        run()
        assertEquals("person", pulsHealth.connection.pausedBy)
        assertEquals(0, business.uploads.size)

        pulsHealth.away = true
        try {
            sync.resume(skipping = true)
            fail("PulsHealth still has it paused")
        } catch (_: ServerException) {
        }
        assertTrue(sync.membership.isPausedByPerson)
        pulsHealth.away = false
        time += DAY
        sync.resume(skipping = true)
        weight(time + 1)
        run()
        assertEquals(1, business.stored.size)

        // This time it goes too.
        sync.pause()
        weight(time + 1)
        time += DAY
        sync.resume(skipping = false)
        run()
        assertEquals(2, business.stored.size)
    }

    @Test
    fun `the business can pause in the middle of a run, and waits to approve`() = runTest {
        repeat(25) { weight(time - DAY + it) }
        pulsHealth.connection = pulsHealth.connection.let { it.copy(waiting = true, sending = false, server = it.server.copy(token = "")) }
        join()
        run()
        assertTrue(sync.membership.isWaiting)
        assertEquals(0, tokens.size)
        pulsHealth.connection = pulsHealth.connection.let { it.copy(waiting = false, sending = true, server = it.server.copy(token = "pcm_1")) }
        source.beforeHistoryPage = {
            if (business.stored.size == 10) {
                time += 120_000
                pulsHealth.connection = pulsHealth.connection.copy(sending = false, pausedBy = "business")
            }
        }
        run()
        assertEquals(10, business.stored.size)
        assertTrue(sync.membership.isPausedByBusiness)
    }

    @Test
    fun `a replaced key is asked for`() = runTest {
        weight()
        join()
        validToken = "pcm_2"
        pulsHealth.connection = pulsHealth.connection.let { it.copy(server = it.server.copy(token = "pcm_2")) }
        run()
        assertEquals(1, business.stored.size)
        assertNull(sync.membership.serverError)
        // One nobody has the answer to is told, and nothing is lost.
        validToken = "pcm_3"
        weight()
        time += 120_000
        sync.sync(SyncReason.MANUAL)
        assertEquals("unauthorized", pulsHealth.checkIns.last().serverError)
        validToken = "pcm_2"
        run()
        assertEquals(2, business.stored.size)
        assertNull(pulsHealth.checkIns.last().serverError)
    }

    @Test
    fun `an ended connection stops, one without a plan goes on`() = runTest {
        weight()
        join()
        val moved = pulsHealth.connection.let { it.copy(server = it.server.copy(token = "pcm_2")) }
        validToken = "pcm_2"
        pulsHealth.connection = moved
        pulsHealth.refusal = MemberRefusal(410, "ended", "No plan", moved)
        run()
        run()
        assertEquals(Phase.PLAN_ENDED, sync.membership.phase)
        assertEquals(1, business.stored.size)
        pulsHealth.refusal = null
        sync.checkIn()
        assertEquals(Phase.ACTIVE, sync.membership.phase)

        pulsHealth.refusal = MemberRefusal(410, "closed", "Over")
        weight()
        run()
        assertEquals(Phase.ENDED, sync.membership.phase)
        assertNull(store.serverToken)
        assertEquals(1, business.stored.size)
    }

    @Test
    fun `one copy ends when all of it was sent`() = runTest {
        repeat(3) { weight() }
        join(cadence = "once")
        source.access = source.access.copy(types = emptySet())
        run()
        assertEquals("nothing was allowed yet", Phase.ACTIVE, sync.membership.phase)
        source.access = source.access.copy(types = setOf("WeightRecord"))
        weight(time + 1_000)
        business.failAt = 0
        time += 120_000
        sync.sync(SyncReason.MANUAL)
        assertEquals(Phase.ACTIVE, sync.membership.phase)
        run()
        assertEquals(Phase.ENDED, sync.membership.phase)
        assertEquals(true, pulsHealth.checkIns.last().finished)
        assertEquals("without what came after joining", 3, business.stored.size)
    }

    @Test
    fun `leaving counts at once and is told later`() = runTest {
        weight()
        join()
        pulsHealth.away = true
        sync.leave()
        assertNull(store.serverToken)
        assertFalse(sync.hasLeft)
        run()
        assertEquals(0, business.uploads.size)
        pulsHealth.away = false
        run()
        assertTrue(sync.hasLeft)
        assertNull(store.memberToken)
    }

    @Test
    fun `joining names what this phone does not have, and keeps the last choice`() = runTest {
        // The first try got through with everything on, and its answer was lost.
        join(selection = listOf(WEIGHT, PROTEIN), offered = RecordType.entries - RecordType.WORKOUT)
        assertEquals(listOf(WORKOUT, Item.ROUTES), pulsHealth.requests.single().unavailable)
        assertEquals("Rosa", pulsHealth.requests.single().name)
        assertEquals(listOf(WEIGHT, PROTEIN), pulsHealth.connection.selection)
        assertEquals("", sync.membership.connection.server.token)
    }

    @Test
    fun `links to join, and only PulsHealth's`() {
        assertTrue(InvitationLink.isFix("puls://fix?code=7KQ2M4XY7KQ2M4XY"))
        assertTrue(InvitationLink.isFix("https://app.pulshealth.com/fix/7KQ2M4XY7KQ2M4XY"))
        assertFalse(InvitationLink.isFix("https://example.com/fix/7KQ2M4XY7KQ2M4XY"))
        assertFalse(InvitationLink.isOne("puls://fix?code=7KQ2M4XY7KQ2M4XY"))
        val link = InvitationLink("app.pulshealth.com", "7KQ2M4XY")
        assertEquals(link, InvitationLink.parse(" https://app.pulshealth.com/join/7kq2-m4xy "))
        assertEquals(link, InvitationLink.parse("puls://join?code=7KQ2M4XY&host=app.pulshealth.com"))
        assertEquals(link, InvitationLink.parse("pulsshare://join?host=app.pulshealth.com&code=7KQ2M4XY"))
        for (other in listOf("https://example.com/join/7KQ2M4XY", "puls://pair?url=x", "https://app.pulshealth.com/login", "hello")) {
            assertNull(other, InvitationLink.parse(other))
        }
        fun failure(text: String, local: Boolean = false) = try {
            InvitationLink.parse(text, local)
            null
        } catch (e: InvitationLink.Invalid) {
            e.failure
        }
        assertEquals(InvitationLink.Failure.UNTRUSTED, failure("puls://join?code=7KQ2M4XY&host=example.com"))
        assertEquals(InvitationLink.Failure.UNTRUSTED, failure("puls://join?code=7KQ2M4XY&host=evil.example%2F.pulshealth.com"))
        assertEquals(InvitationLink.Failure.UNTRUSTED, failure("puls://join?code=7KQ2M4XY&host=10.0.2.2:3000"))
        assertNull(failure("puls://join?code=7KQ2M4XY&host=10.0.2.2:3000", local = true))
        assertEquals(InvitationLink.Failure.INCOMPLETE, failure("puls://join?host=app.pulshealth.com"))
        assertEquals(InvitationLink.Failure.INCOMPLETE, failure("https://app.pulshealth.com/join/x"))
    }

    @Test
    fun `an answer with more in it than today's is read`() {
        val answer = """{"status":"active","waiting":false,"sending":true,"pausedBy":null,"covered":true,"selection":["$WEIGHT"],
            "agreed":["$WEIGHT"],"historyStart":1766361600000,"endsAt":null,"reminders":{"afterDays":7,"repeatDays":null},"inboxAt":1,
            "server":{"url":"https://sync.example.com","user":"u","token":"pcm_x"},"later":{}}"""
        val connection = Invitation.json.decodeFromString(Connection.serializer(), answer)
        assertEquals("pcm_x", connection.server.token)
        assertFalse("pcm_x" in "$connection")
        val checkIn = CheckIn("i", listOf(CheckIn.Entry(WEIGHT, empty = true)), "1.0 (1)", "Android 17", true, null, false)
        assertEquals(
            """{"id":"i","types":[{"type":"$WEIGHT","empty":true}],"appVersion":"1.0 (1)","iosVersion":"Android 17","backgroundRefresh":true,"finished":false}""",
            Invitation.json.encodeToString(CheckIn.serializer(), checkIn),
        )
    }

    @Test
    fun `items on Android`() {
        fun source(key: String) = Item(key, "", true).source(RecordType.entries)
        assertEquals(RecordType.WORKOUT, source(Item.ROUTES))
        assertEquals(RecordType.NUTRITION, source(CAFFEINE))
        assertEquals(RecordType.STEPS, source("daily:HKQuantityTypeIdentifierStepCount"))
        assertEquals(RecordType.HEART_RATE, source("aggregate:HKQuantityTypeIdentifierHeartRate:max:hour"))
        assertNull(source("aggregate:HKQuantityTypeIdentifierHeartRate:sum:hour"))
        assertNull(source("HKQuantityTypeIdentifierAppleStandTime"))
        assertNull(source("something:new"))
    }


    @Test
    fun `a daily value goes without its records, and counts once however often it is sent`() = runTest {
        val steps = "HKQuantityTypeIdentifierStepCount"
        items = listOf(Item("daily:$steps", "Daily steps", optional = false))
        pulsHealth.connection = pulsHealth.connection.copy(selection = listOf("daily:$steps"), agreed = listOf("daily:$steps"))
        join(selection = listOf("daily:$steps"), cadence = "once")
        val day = java.time.Instant.ofEpochMilli(NOW).atZone(java.time.ZoneId.systemDefault()).toLocalDate().minusDays(3)
        val noon = day.atTime(12, 0).atZone(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()
        source.put("a", 4000.0, noon, RecordType.STEPS.wire)
        source.put("b", 2000.0, noon + DAY, RecordType.STEPS.wire)
        assertNull(sync.sync(SyncReason.MANUAL)!!.failure)
        assertEquals(emptyMap<String, Any>(), business.stored)
        assertEquals(listOf(4000.0, 2000.0), business.uploads.flatMap { it.aggregates }.map { it.value })
        assertEquals(2, pulsHealth.reported("daily:$steps"))
        assertTrue(sync.membership.isOver)
    }
}
