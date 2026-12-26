package com.pulshealth.app.connections

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.health.connect.client.records.ExerciseRoute
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.core.Link
import com.pulshealth.core.LinkRequest
import com.pulshealth.core.OneCopy
import com.pulshealth.core.RecordType
import com.pulshealth.core.SyncReason
import com.pulshealth.sync.SentCopy
import com.pulshealth.sync.SyncController
import com.pulshealth.sync.SyncProblem
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * A setup or one-time link between opening it and Continue. Until then nothing
 * is saved and the server is not contacted: the link is a stranger's.
 */
class Review(val link: Link) {
    val request: LinkRequest = when (link) {
        is Link.Setup -> link.request
        is Link.Once -> link.request
        is Link.Pair -> error("a pairing code asks for nothing")
    }

    /** `host[:port][/path]`, all of it: a shortened one is how a look-alike passes. */
    val server = link.code.serverURL.substringAfter("://")

    /** What the person leaves on. */
    var types by mutableStateOf(request.all)
    private val records get() = request.types intersect types
    private val aggregates get() = request.aggregates.filterTo(LinkedHashSet()) { series -> types.any { it.wire == series.type } }
    var maps by mutableStateOf(request.maps)
    val sendsMaps get() = maps && RecordType.WORKOUT in types

    // Worked out once, so that what is sent is what was on screen.
    private val today = LocalDate.now()
    private val zone = ZoneId.systemDefault()

    /** Where a new connection starts, as on the iPhone. */
    val from: Long = today.minusDays(Link.DEFAULT_DAYS).atStartOfDay(zone).toInstant().toEpochMilli()

    /** The days of a copy, or null when none of them is over. */
    val period: LongRange? = (link as? Link.Once)?.period(today, zone)

    sealed interface Phase {
        data object Asking : Phase
        data object Working : Phase
        data class Failed(val problem: SyncProblem) : Phase
        /** A copy has arrived. */
        data object Sent : Phase
    }

    var phase by mutableStateOf<Phase>(Phase.Asking)
        private set
    var sent by mutableIntStateOf(0)
        private set
    var counts by mutableStateOf(emptyMap<String, Int>())
        private set
    var waitingMaps by mutableStateOf(emptyList<String>())
        private set

    private var copy: OneCopy? = null
    private var job: Job? = null

    fun connect(app: PulsHealthApp, onConnected: (Long) -> Unit) {
        phase = Phase.Working
        job = app.mainScope.launch {
            when (val result = app.sync.connect(link.code, records, sendsMaps, from, aggregates)) {
                is SyncController.Connection.Failed -> phase = Phase.Failed(result.problem)
                is SyncController.Connection.Made -> {
                    app.scope.launch { app.sync.sync(SyncReason.MANUAL, only = result.server) }
                    onConnected(result.server)
                }
            }
        }
    }

    /** Sends the copy, or what is left of it after it stopped. */
    fun send(app: PulsHealthApp) {
        val link = link as? Link.Once ?: return
        val period = period ?: return
        phase = Phase.Working
        job = app.mainScope.launch {
            val copy = copy ?: app.sync.copy(link, types, sendsMaps, period).also { copy = it }
            val problem = app.sync.send(copy) { sent = it }
            counts = copy.sent.toMap()
            waitingMaps = copy.waitingRoutes.toList()
            if (problem != null) {
                phase = Phase.Failed(problem)
                return@launch
            }
            phase = Phase.Sent
            app.sync.remember(
                SentCopy(0, System.currentTimeMillis(), link.code.serverURL, link.code.userID, types, period),
            )
        }
    }

    fun send(app: PulsHealthApp, recordID: String, route: ExerciseRoute) {
        val copy = copy ?: return
        app.mainScope.launch {
            // On a failure the workout stays in the list, to be tried again.
            app.sync.send(copy, route, recordID)
            waitingMaps = copy.waitingRoutes.toList()
        }
    }

    fun stop() {
        job?.cancel()
        // What was confirmed stays sent, and Continue goes on from there.
        if (phase == Phase.Working) phase = Phase.Asking
    }
}
