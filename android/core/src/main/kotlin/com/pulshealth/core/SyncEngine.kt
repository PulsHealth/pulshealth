package com.pulshealth.core

import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

enum class SyncReason(val wire: String) { MANUAL("manual"), FOREGROUND("foreground"), PERIODIC("periodic") }

data class SyncReport(
    val types: Map<String, TypeOutcome> = emptyMap(),
    /** What ended the whole run early, if anything did. */
    val stopped: Throwable? = null,
    /** Android does not let the app read in the background, so nothing was tried. */
    val needsBackgroundAccess: Boolean = false,
) {
    val sent get() = types.values.sumOf { it.sent }
    val deleted get() = types.values.sumOf { it.deleted }
    val rejected get() = types.values.flatMap { it.rejected }
    val failure get() = stopped ?: types.values.firstNotNullOfOrNull { it.failure }
}

data class TypeOutcome(
    /** Records the server confirmed, also those it already had. */
    val sent: Int = 0,
    val deleted: Int = 0,
    val routes: Int = 0,
    val rejected: List<RejectedRecord> = emptyList(),
    val noAccess: Boolean = false,
    val failure: Throwable? = null,
)

/**
 * Sends one server what Health Connect holds and what changes there.
 *
 * Progress is saved only after the server has confirmed the upload it belongs
 * to. Stopping at any moment therefore costs at most a page sent twice, and the
 * server answers that with "unchanged".
 *
 * For each type: take a bookmark, then read history newest first, then follow
 * changes from the bookmark. The bookmark comes first so that nothing written
 * while history is being read can fall in between.
 */
class SyncEngine(
    private val source: RecordSource,
    private val store: SyncStore,
    private val server: RecordsServer,
    private val limits: UploadLimits = UploadLimits(),
    /** Asked before every upload: the person can pause, or switch a type off, during a run. */
    private val maySend: suspend (type: String) -> Boolean = { true },
) {
    /** The server wants one upload at a time from one phone, in order. */
    private val turn = Mutex()

    suspend fun sync(types: List<String>, reason: SyncReason): SyncReport = turn.withLock {
        val outcomes = linkedMapOf<String, TypeOutcome>()
        try {
            val access = source.access()
            // Without this permission a background read shows only our own
            // records, which are none. That must never pass for "no data".
            if (reason == SyncReason.PERIODIC && !access.background) {
                return SyncReport(needsBackgroundAccess = true)
            }
            server.requireRecords()
            for (type in types) {
                val run = TypeRun(type, reason, access)
                try {
                    run.sync()
                } catch (e: CancellationException) {
                    throw e
                } catch (_: SwitchedOff) {
                    // What was confirmed until now is saved.
                } catch (e: Exception) {
                    run.outcome = run.outcome.copy(failure = e)
                    // One type can be refused, or unreadable, on its own. A
                    // server that is away, or a phone that asks to wait, is so
                    // for every type.
                    if (e is SourceBusyException || (e is ServerException && !e.onlyThisUpload)) {
                        outcomes[type] = run.outcome
                        return SyncReport(outcomes, stopped = e)
                    }
                }
                outcomes[type] = run.outcome
            }
            // Another app's path can be read only while ours is on screen.
            if (reason != SyncReason.PERIODIC && WORKOUT in types && WORKOUT in access.types) {
                val sent = sendWaitingRoutes(reason)
                outcomes.computeIfPresent(WORKOUT) { _, it -> it.copy(routes = it.routes + sent) }
            }
            SyncReport(outcomes)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            SyncReport(outcomes, stopped = e)
        }
    }

    /**
     * A path the person has just allowed for this once. It cannot be read
     * again later, so it is sent from what Android handed over.
     */
    suspend fun sendAllowedRoute(route: WorkoutRoute, reason: SyncReason) = turn.withLock {
        server.requireRecords()
        if (route.points.isNotEmpty()) server.send(Upload(routes = listOf(route)), reason.wire)
        store.settleRoute(route.recordID)
    }

    private suspend fun sendWaitingRoutes(reason: SyncReason): Int {
        var sent = 0
        for (id in store.waitingRoutes()) {
            if (!maySend(WORKOUT)) break
            when (val answer = source.route(id)) {
                is RouteAnswer.Available -> {
                    if (answer.route.points.isNotEmpty()) {
                        server.send(Upload(routes = listOf(answer.route)), reason.wire)
                        sent++
                    }
                    store.settleRoute(id)
                }
                RouteAnswer.None, RouteAnswer.RecordGone -> store.settleRoute(id)
                RouteAnswer.NeedsConsent -> Unit
            }
        }
        return sent
    }

    private class SwitchedOff : Exception()

    private inner class TypeRun(
        private val type: String,
        private val reason: SyncReason,
        private val access: HealthAccess,
    ) {
        var outcome = TypeOutcome()
        private var progress = TypeProgress()

        suspend fun sync() {
            progress = store.progress(type)
            if (type !in access.types) {
                outcome = outcome.copy(noAccess = true)
                // Changes made while access was off may never be reported, so
                // once it is back this type is read again from the start.
                if (progress.changesToken != null) save(progress.copy(changesToken = null))
                return
            }
            if (progress.changesToken == null) startOver()
            if (progress.hadHistoryAccess != access.history) {
                // More history can be read now: go on below what was reached.
                save(
                    progress.copy(
                        hadHistoryAccess = access.history,
                        historyComplete = progress.historyComplete && !access.history,
                    ),
                )
            }
            followChanges()
            if (!progress.historyComplete) readHistory()
        }

        private suspend fun startOver() {
            save(
                TypeProgress(
                    changesToken = source.changesToken(type),
                    hadHistoryAccess = access.history,
                    recordsSent = progress.recordsSent,
                ),
            )
        }

        private suspend fun followChanges() {
            while (true) {
                when (val page = source.changes(type, progress.changesToken!!)) {
                    ChangesPage.Expired -> return startOver()
                    is ChangesPage.Page -> {
                        // An ID may be named once in an upload. When a page
                        // names it both ways, the record is there again.
                        val present = page.records.mapTo(HashSet()) { it.record.id }
                        send(
                            page.records.distinctBy { it.record.id },
                            page.deletions.distinct().filter { it !in present },
                        ) { it.copy(changesToken = page.nextToken) }
                        if (!page.hasMore) return
                    }
                }
            }
        }

        private suspend fun readHistory() {
            // The end is exclusive, and other records may start in the same
            // millisecond as the last one confirmed.
            val before = progress.readBackTo?.plus(1)
            var pageToken: String? = null
            do {
                val page = source.history(type, before, pageToken)
                pageToken = page.nextPageToken
                val oldest = page.records.minOfOrNull { it.record.start }
                send(page.records.distinctBy { it.record.id }, emptyList()) {
                    it.copy(readBackTo = oldest ?: it.readBackTo, historyComplete = pageToken == null)
                }
            } while (pageToken != null)
        }

        /** Uploads one page and, once all of it is confirmed, saves [advance]. */
        private suspend fun send(
            records: List<SourceRecord>,
            deletions: List<String>,
            advance: (TypeProgress) -> TypeProgress,
        ) {
            val routes = records.mapNotNull { (it.route as? RouteAnswer.Available)?.route }
                .filter { it.points.isNotEmpty() }
            val rejected = mutableListOf<RejectedRecord>()
            for (upload in splitIntoUploads(records.map { it.record }, routes, deletions, limits)) {
                if (!maySend(type)) throw SwitchedOff()
                rejected += server.send(upload, reason.wire).rejected
            }
            store.commit(
                type,
                advance(progress).let { it.copy(recordsSent = it.recordsSent + records.size - rejected.size) }
                    .also { progress = it },
                routesToSend = records.filter { it.route == RouteAnswer.NeedsConsent }.map { it.record.id },
                routesSettled = deletions + records.map { it.record.id },
            )
            outcome = outcome.copy(
                sent = outcome.sent + records.size - rejected.size,
                deleted = outcome.deleted + deletions.size,
                routes = outcome.routes + routes.size,
                rejected = outcome.rejected + rejected,
            )
        }

        private suspend fun save(new: TypeProgress) {
            store.commit(type, new)
            progress = new
        }
    }

    companion object {
        const val WORKOUT = "ExerciseSessionRecord"
    }
}
