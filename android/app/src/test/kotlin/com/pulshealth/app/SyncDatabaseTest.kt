package com.pulshealth.app

import com.pulshealth.core.AggregateProgress
import com.pulshealth.core.Profile
import com.pulshealth.core.RecordType
import com.pulshealth.core.TypeProgress
import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.sync.RunEntry
import com.pulshealth.sync.Server
import com.pulshealth.sync.SyncDatabase
import com.pulshealth.sync.TypeStatus
import java.time.LocalDate
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class SyncDatabaseTest {
    private val database = SyncDatabase(RuntimeEnvironment.getApplication()).apply {
        // Sealing a real token needs Android's key store.
        writableDatabase.execSQL(
            "INSERT INTO server (url, user_id, token, types, maps) VALUES ('https://sync.example.com', 'user', x'00', 'StepsRecord', 1)",
        )
    }
    private val server = Server(1, "https://sync.example.com", "user", null, setOf(RecordType.STEPS), maps = true, from = null, paused = false)

    @Test fun `an error keeps the last sync that worked`() {
        database.save(server, mapOf("StepsRecord" to TypeStatus(syncedAt = 5)))
        database.save(server, mapOf("StepsRecord" to TypeStatus(null, "REFUSED", 9, "400")))
        assertEquals(TypeStatus(5, "REFUSED", 9, "400"), database.statuses(server)["StepsRecord"])
        database.save(server, mapOf("StepsRecord" to TypeStatus(syncedAt = 12)))
        assertEquals(TypeStatus(12), database.statuses(server)["StepsRecord"])
    }

    @Test fun `starting over forgets one type's progress, and that something was sent before`() = runBlocking {
        val store = database.store(server)
        val progress = TypeProgress("token", 3, true, null, true, 40, null, 8)
        store.commit("StepsRecord", progress)
        store.commit("WeightRecord", progress)
        database.startOver(server, RecordType.STEPS)
        assertEquals(TypeProgress(hadHistoryAccess = true, compareBefore = 0), store.progress("StepsRecord"))
        assertEquals(progress, store.progress("WeightRecord"))
    }

    @Test fun `a server keeps its aggregates and how far each came`() = runBlocking {
        val daily = AggregateSeries("StepsRecord", "count", AggregateFunction.SUM)
        val hourly = daily.copy(unit = AggregateUnit.HOUR)
        database.update(server.copy(aggregates = setOf(daily, hourly), getsProfile = true))
        assertEquals(listOf(setOf(daily, hourly) to true), database.servers().map { it.aggregates to it.getsProfile })
        val store = database.aggregates(server)
        val progress = AggregateProgress(1, 2, true, true, 3, 4, 5)
        store.save(listOf(daily), progress)
        assertEquals(listOf(progress, AggregateProgress()), listOf(store.progress(daily), store.progress(hourly)))
        database.startOver(server)
        assertEquals(AggregateProgress(), store.progress(daily))
    }

    @Test fun `a server hears of the profile once, and an empty one only clears`() {
        val alex = Profile("Alex", null, LocalDate.of(1990, 5, 17), Profile.Sex.OTHER)
        assertFalse(database.lacks(server, database.profile()))
        database.save(alex)
        assertEquals(alex, database.profile())
        assertTrue(database.lacks(server, alex))
        database.confirm(server, alex)
        assertFalse(database.lacks(server, alex))
        assertTrue(database.lacks(server, Profile()))
    }

    @Test fun `a run keeps what it sent of each type`() {
        val run = RunEntry(7, "manual", 12, 1, 0, null, null, 900, mapOf("StepsRecord" to 9, "WeightRecord" to 3))
        database.add(server, run)
        database.add(server, run.copy(time = 8, types = emptyMap()))
        assertEquals(listOf(emptyMap(), run.types), database.runs(server).map { it.types })
        assertEquals(run, database.runs(server).last())
    }
}
