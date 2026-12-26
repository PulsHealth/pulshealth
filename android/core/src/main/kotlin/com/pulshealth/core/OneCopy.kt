package com.pulshealth.core

import java.nio.ByteBuffer
import java.security.MessageDigest
import java.util.UUID

/**
 * One copy of certain days for a one-time link. It shares no progress with any
 * connected server and follows no changes, so whatever syncs goes on as it was.
 *
 * [send] can be called again after it stopped, and goes on after the last
 * upload the server confirmed. That place is kept in memory only.
 */
class OneCopy(
    private val source: RecordSource,
    private val server: RecordsServer,
    private val types: List<String>,
    private val maps: Boolean,
    /** Milliseconds, the end excluded, by when a record started. */
    private val period: LongRange,
    private val limits: UploadLimits = UploadLimits(),
) {
    private val finished = mutableSetOf<String>()
    private var readBackTo: Long? = null
    /** What the server has of the millisecond [readBackTo], which is read again. */
    private var confirmed = emptySet<String>()

    /** Records the server confirmed, by type. */
    val sent = linkedMapOf<String, Int>()

    /** Workouts whose map the person has to allow one by one. */
    val waitingRoutes = linkedSetOf<String>()

    suspend fun send(onProgress: (Int) -> Unit = {}) {
        server.requireRecords()
        for (type in types) {
            if (type in finished) continue
            var pageToken: String? = null
            val before = readBackTo?.plus(1) ?: (period.last + 1)
            do {
                val page = source.history(type, before, pageToken, from = period.first)
                pageToken = page.nextPageToken
                send(type, page.records.distinctBy { it.record.id }.filter { it.record.start in period && it.record.id !in confirmed })
                onProgress(sent.values.sum())
            } while (pageToken != null)
            finished += type
            readBackTo = null
            confirmed = emptySet()
        }
    }

    private suspend fun send(type: String, records: List<SourceRecord>) {
        if (records.isEmpty()) return
        val routes = if (!maps) emptyList() else {
            records.mapNotNull { (it.route as? RouteAnswer.Available)?.route }.filter { it.points.isNotEmpty() }
        }
        val rejected = splitIntoUploads(records.map { it.record }, routes, emptyList(), limits)
            .sumOf { server.send(it, REASON).rejected.size }
        sent.merge(type, records.size - rejected, Int::plus)
        if (maps) records.filter { it.route == RouteAnswer.NeedsConsent }.mapTo(waitingRoutes) { it.record.id }
        val oldest = records.minOf { it.record.start }
        val there = records.filter { it.record.start == oldest }.mapTo(HashSet()) { it.record.id }
        confirmed = if (oldest == readBackTo) confirmed + there else there
        readBackTo = oldest
    }

    /** A map the person has just allowed. */
    suspend fun send(route: WorkoutRoute) {
        if (route.points.isNotEmpty()) server.send(Upload(routes = listOf(route)), REASON)
        waitingRoutes -= route.recordID
    }

    companion object {
        private val REASON = SyncReason.MANUAL.wire

        /**
         * The same link opened again on this phone is the same device to its
         * server, which may keep a link to the first device that used it. Two
         * servers can't tell from it that they hear from one phone.
         */
        fun deviceID(phoneID: String, token: String): String {
            val hash = ByteBuffer.wrap(MessageDigest.getInstance("SHA-256").digest("$phoneID\n$token".toByteArray()))
            return UUID(hash.long, hash.long).toString()
        }
    }
}
