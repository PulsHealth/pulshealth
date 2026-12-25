package com.pulshealth.app

import com.pulshealth.core.RecordType
import com.pulshealth.core.TypeProgress
import com.pulshealth.sync.RunEntry
import com.pulshealth.sync.Server
import com.pulshealth.sync.SyncDatabase
import com.pulshealth.sync.TypeStatus
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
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
        database.startOver(server, listOf(RecordType.STEPS))
        assertEquals(TypeProgress(hadHistoryAccess = true, compareBefore = 0), store.progress("StepsRecord"))
        assertEquals(progress, store.progress("WeightRecord"))
    }

    @Test fun `a run keeps what it sent of each type`() {
        val run = RunEntry(7, "manual", 12, 1, 0, null, null, 900, mapOf("StepsRecord" to 9, "WeightRecord" to 3))
        database.add(server, run)
        database.add(server, run.copy(time = 8, types = emptyMap()))
        assertEquals(listOf(emptyMap(), run.types), database.runs(server).map { it.types })
        assertEquals(run, database.runs(server).last())
    }
}
