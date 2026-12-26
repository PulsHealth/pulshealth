package com.pulshealth.core

import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.ExportSource
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZonedDateTime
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
    val aggregates: Map<AggregateSeries, TypeOutcome> = emptyMap(),
    /** What the server says it takes, or null when it was not asked. */
    val features: Set<String>? = null,
) {
    val sent get() = types.values.sumOf { it.sent }
    val deleted get() = types.values.sumOf { it.deleted }
    /** Values of [aggregates]. */
    val values get() = aggregates.values.sumOf { it.sent }
    val rejected get() = types.values.flatMap { it.rejected }
    val failure get() = stopped ?: (types.values + aggregates.values).firstNotNullOfOrNull { it.failure }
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

/** What one server gets, as the person chose it. */
data class Choice(
    /** Empty while the server is paused. */
    val types: Set<String>,
    val maps: Boolean = true,
    /** Records that started earlier stay on the phone. */
    val from: Long? = null,
    /** Values worked out on the phone, whether or not the records behind them are sent. */
    val aggregates: Set<AggregateSeries> = emptySet(),
    /** Their weeks and months count from [from], for whoever asked for the days since then. */
    val countsFromStart: Boolean = false,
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
 * while history is being read can fall in between. Last come the day totals of
 * the days that changed ([DayTotalsProgress]).
 */
class SyncEngine(
    private val source: RecordSource,
    private val store: SyncStore,
    private val server: RecordsServer,
    private val limits: UploadLimits = UploadLimits(),
    private val totals: DayTotalsStore = MemoryDayTotalsStore(),
    private val now: () -> ZonedDateTime = ZonedDateTime::now,
    /** Where the values of [Choice.aggregates] are read, anew for each run. */
    private val values: (() -> ExportSource)? = null,
    private val aggregates: AggregateStore = MemoryAggregateStore(),
    /** Asked again before every upload: the person can pause, or change it, during a run. */
    private val choice: suspend () -> Choice,
) {
    /** The server wants one upload at a time from one phone, in order. */
    private val turn = Mutex()

    /** When each type was last compared by [TypeRun.deleteUntold]; forgotten with the app, which costs one more. */
    private val compared = HashMap<String, Instant>()

    /** [only] one type, or everything the server gets. */
    suspend fun sync(reason: SyncReason, only: String? = null): SyncReport = turn.withLock {
        val outcomes = linkedMapOf<String, TypeOutcome>()
        val values = linkedMapOf<AggregateSeries, TypeOutcome>()
        var features: Set<String>? = null
        try {
            val access = source.access()
            // Without this permission a background read shows only our own
            // records, which are none. That must never pass for "no data".
            if (reason == SyncReason.PERIODIC && !access.background) {
                return SyncReport(needsBackgroundAccess = true)
            }
            features = server.requireRecords()
            val choice = choice()
            for (type in choice.types) {
                if (only != null && type != only) continue
                val run = TypeRun(type, choice.from, reason, access)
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
                        return SyncReport(outcomes, stopped = e, features = features)
                    }
                }
                outcomes[type] = run.outcome
            }
            // Another app's path can be read only while ours is on screen.
            if (reason != SyncReason.PERIODIC && (only == null || only == WORKOUT) && WORKOUT in choice.types && WORKOUT in access.types) {
                val sent = sendWaitingRoutes(reason)
                outcomes.computeIfPresent(WORKOUT) { _, it -> it.copy(routes = it.routes + sent) }
            }
            if (RecordsServer.AGGREGATES in features) {
                val chosen = choice.aggregates.filter { only == null || it.type == only }
                sendAggregates(chosen, choice.from, access, reason, values)?.let {
                    return SyncReport(outcomes, stopped = it, aggregates = values, features = features)
                }
            }
            SyncReport(outcomes, aggregates = values, features = features)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            SyncReport(outcomes, stopped = e, aggregates = values, features = features)
        }
    }

    /** What ended it early, if that concerns more than one upload. */
    private suspend fun sendAggregates(
        chosen: List<AggregateSeries>,
        from: Long?,
        access: HealthAccess,
        reason: SyncReason,
        outcomes: MutableMap<AggregateSeries, TypeOutcome>,
    ): Exception? {
        val source = values?.invoke() ?: return null
        val (allowed, others) = chosen.partition { it.type in access.types }
        others.associateWithTo(outcomes) { TypeOutcome(noAccess = true) }
        for (together in allowed.groupBy { Triple(it.type, it.unit, aggregates.progress(it)) }.values) {
            together.associateWithTo(outcomes) { TypeOutcome() }
            val run = AggregateRun(source, access, aggregates, from, choice().countsFromStart, now(), asked = reason == SyncReason.MANUAL) { lines ->
                for (part in lines.chunked(limits.records)) {
                    val now = choice()
                    if (!now.aggregates.containsAll(together) || now.from != from) throw SwitchedOff()
                    server.send(Upload(aggregates = part), reason.wire)
                }
                for ((series, sent) in lines.groupBy { it.series }) outcomes.computeIfPresent(series) { _, it -> it.copy(sent = it.sent + sent.size) }
            }
            try {
                run.run(together)
            } catch (e: CancellationException) {
                throw e
            } catch (_: SwitchedOff) {
                // What was confirmed until now is saved.
            } catch (e: Exception) {
                for (series in together) outcomes.computeIfPresent(series) { _, it -> it.copy(failure = e) }
                if (e is SourceBusyException || (e is ServerException && !e.onlyThisUpload)) return e
            }
        }
        return null
    }

    suspend fun sendProfile(profile: Profile, reason: SyncReason) = turn.withLock {
        server.send(Upload(profile = profile), reason.wire)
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
            val choice = choice()
            if (!choice.maps || WORKOUT !in choice.types) break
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
        private val from: Long?,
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
            if (from != progress.historyFrom) moveStart()
            followChanges()
            if (!progress.historyComplete) readHistory()
            if (progress.compareBefore != null) deleteLeftOvers()
            if (!source.tellsAllDeletions) deleteUntold()
            RecordType.named(type)?.totalField?.let { sendTotals(it.name) }
        }

        /**
         * The person chose another first day. An earlier one opens the history
         * again below what was reached. After a later one, changes to what lies
         * before it are no longer followed, so it counts as not read.
         */
        private suspend fun moveStart() {
            val old = progress.historyFrom
            val earlier = old != null && (from == null || from < old)
            save(
                progress.copy(
                    historyFrom = from,
                    historyComplete = progress.historyComplete && !earlier,
                    compareBefore = if (earlier) comparisonEnd() else progress.compareBefore,
                    readBackTo = progress.readBackTo?.let { maxOf(it, from ?: it) },
                ),
            )
        }

        private suspend fun startOver() {
            save(
                TypeProgress(
                    historyFrom = from,
                    changesToken = source.changesToken(type),
                    hadHistoryAccess = access.history,
                    recordsSent = progress.recordsSent,
                    newest = progress.newest,
                    compareBefore = if (progress.recordsSent > 0 || progress.compareBefore != null) comparisonEnd() else null,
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
                val page = source.history(type, before, pageToken, from)
                pageToken = page.nextPageToken
                val oldest = page.records.minOfOrNull { it.record.start }
                send(page.records.distinctBy { it.record.id }, emptyList()) {
                    it.copy(readBackTo = oldest ?: it.readBackTo, historyComplete = pageToken == null)
                }
            } while (pageToken != null)
        }

        /** Records can start in the future, by a wrong clock. A year is enough for those. */
        private fun comparisonEnd() = now().plusYears(1).toInstant().toEpochMilli()

        /**
         * Finds what was deleted while changes were not followed: records that
         * the server has from this phone and Health Connect no longer has.
         *
         * Each is looked up by its ID before it is deleted, because "not in the
         * list" can also mean edited, or not readable. Nothing older than the
         * oldest record on the phone is touched: Android can be set to delete old
         * data by itself, and that must not empty the server unseen.
         */
        private suspend fun deleteLeftOvers() {
            val oldest = progress.readBackTo ?: Long.MAX_VALUE
            val all = deleteGone(oldest, progress.compareBefore ?: return) { save(progress.copy(compareBefore = it)) }
            if (all) save(progress.copy(compareBefore = null))
        }

        /**
         * The same for the last days, again and again, where changes don't tell.
         * Only so far back as the app can read under any permission it has now.
         */
        private suspend fun deleteUntold() {
            val now = now()
            val last = compared[type]?.let { Duration.between(it, now.toInstant()) }
            // Android lets an app read only so often.
            if (last != null && last < Duration.ofMinutes(if (reason == SyncReason.MANUAL) 5 else 60)) return
            val readable = now.minusDays(READABLE_DAYS).toInstant().toEpochMilli()
            // Once history is complete, older records can still have come as changes.
            val oldest = if (progress.historyComplete) from ?: 0 else progress.readBackTo ?: return
            if (deleteGone(maxOf(oldest, readable), comparisonEnd()) {}) compared[type] = now.toInstant()
        }

        /** Newest first; everything after [reached] is done. False when the access ended on the way. */
        private suspend fun deleteGone(oldest: Long, before: Long, reached: suspend (Long) -> Unit): Boolean {
            var end = before
            var length = COMPARED_AT_ONCE
            while (end > oldest) {
                val start = maxOf(oldest, end - length)
                val left = try {
                    server.recordIDs(type, start, end).toMutableSet()
                } catch (e: ServerException) {
                    // More than it lists at once.
                    if (!e.onlyThisUpload || length <= SHORTEST_COMPARED) throw e
                    length /= 2
                    continue
                }
                var pageToken: String? = null
                while (left.isNotEmpty()) {
                    val page = source.history(type, end, pageToken, start)
                    page.records.forEach { left -= it.record.id }
                    pageToken = page.nextPageToken ?: break
                }
                for (some in left.chunked(LOOKED_UP_AT_ONCE)) {
                    val gone = some.filter { source.isGone(type, it) }
                    if (type !in source.access().types) return false
                    send(emptyList(), gone) { it }
                }
                end = start
                reached(end)
            }
            return true
        }

        /** Uploads one page and, once all of it is confirmed, saves [advance]. */
        private suspend fun send(
            page: List<SourceRecord>,
            deletions: List<String>,
            advance: (TypeProgress) -> TypeProgress,
        ) {
            val records = page.filter { from == null || it.record.start >= from }
            val maps = choice().maps
            val routes = if (!maps) emptyList() else {
                records.mapNotNull { (it.route as? RouteAnswer.Available)?.route }.filter { it.points.isNotEmpty() }
            }
            val rejected = mutableListOf<RejectedRecord>()
            for (upload in splitIntoUploads(records.map { it.record }, routes, deletions, limits)) {
                val now = choice()
                if (type !in now.types || (upload.routes.isNotEmpty() && !now.maps)) throw SwitchedOff()
                rejected += server.send(upload, reason.wire).rejected
            }
            // Before the bookmark moves past these records, or their days would
            // be forgotten when the app is stopped in between.
            if (RecordType.named(type)?.totalField != null) {
                val before = totals.progress(type)
                val after = before.touched(records.map { it.record }, deletions.isNotEmpty(), now().zone)
                if (after != before) totals.save(type, after)
            }
            store.commit(
                type,
                advance(progress).let {
                    it.copy(
                        recordsSent = it.recordsSent + records.size - rejected.size,
                        newest = (records.map { one -> one.record.start } + listOfNotNull(it.newest)).maxOrNull(),
                    )
                }
                    .also { progress = it },
                // With maps switched off, all of them wait until it is on again.
                routesToSend = records.filter {
                    it.route == RouteAnswer.NeedsConsent || (!maps && it.route is RouteAnswer.Available)
                }.map { it.record.id },
                routesSettled = deletions + records.map { it.record.id },
            )
            outcome = outcome.copy(
                sent = outcome.sent + records.size - rejected.size,
                deleted = outcome.deleted + deletions.size,
                routes = outcome.routes + routes.size,
                rejected = outcome.rejected + rejected,
            )
        }

        private suspend fun sendTotals(field: String) {
            val now = now()
            val today = now.toLocalDate()
            val before = totals.progress(type)
            val firstDay = from?.let { Instant.ofEpochMilli(it).atZone(now.zone).toLocalDate() }
            val plan = before.plan(now, firstDay) ?: return
            val certain = if (access.history) LocalDate.MIN else today.minusDays(READABLE_DAYS)
            var start = plan.from
            while (start <= today) {
                val end = minOf(start.plusDays(TOTALS_AT_ONCE), today.plusDays(1))
                val values = source.dayTotals(type, start, end)
                val lines = start.datesUntil(end).toList().mapNotNull { day ->
                    // A day that is empty now may have had a total before. Say so
                    // only where empty can't mean "not allowed to read".
                    val value = values[day]
                    if (value != null || (!plan.first && day >= certain)) DayTotal(type, field, day, value) else null
                }
                for (part in lines.chunked(limits.records)) {
                    val now = choice()
                    if (type !in now.types || now.from != from) throw SwitchedOff()
                    outcome = outcome.copy(
                        rejected = outcome.rejected + server.send(Upload(totals = part), reason.wire).rejected,
                    )
                }
                start = end
            }
            totals.save(type, before.done(plan, now))
        }

        private suspend fun save(new: TypeProgress) {
            store.commit(type, new)
            progress = new
        }
    }

    companion object {
        const val WORKOUT = "ExerciseSessionRecord"

        /** Without access to older data Health Connect shows at least this much. */
        private const val READABLE_DAYS = 29L
        private const val TOTALS_AT_ONCE = 366L

        private const val DAY = 86_400_000L
        /** The longest the server lists (`docs/protocol/records.md` 6.1). */
        private const val COMPARED_AT_ONCE = 35 * DAY
        private const val SHORTEST_COMPARED = DAY / 24
        private const val LOOKED_UP_AT_ONCE = 100
    }
}
