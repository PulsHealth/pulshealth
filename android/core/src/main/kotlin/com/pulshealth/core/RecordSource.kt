package com.pulshealth.core

import java.time.LocalDate

/** What the person has allowed, which Android tells an app (iOS does not). */
data class HealthAccess(
    val types: Set<String>,
    /** Reading while the app is not on screen. */
    val background: Boolean,
    /** Reading what is older than 30 days before the first permission. */
    val history: Boolean,
)

/**
 * Health Connect, as the engine needs it. A call that fails throws; it never
 * answers "nothing there" for "could not look".
 */
interface RecordSource {
    /** False for an older Health Connect, whose [changes] leave out what was deleted by the day or all at once. */
    val tellsAllDeletions: Boolean get() = true

    suspend fun access(): HealthAccess

    /** A bookmark: [changes] from here reports whatever is written after now. */
    suspend fun changesToken(type: String): String

    suspend fun changes(type: String, token: String): ChangesPage

    /**
     * Records that start before [before] and not before [from] (null: no limit),
     * newest first.
     * [pageToken] continues the read that gave it.
     */
    suspend fun history(type: String, before: Long?, pageToken: String?, from: Long? = null): HistoryPage

    /**
     * Health Connect's own sum for each day with data, from [from] and before
     * [until]. It counts once what a phone and a watch both measured.
     */
    suspend fun dayTotals(type: String, from: LocalDate, until: LocalDate): Map<LocalDate, Double>

    /** True only when Health Connect says that no record has this ID, which it says to an app that may read [type]. */
    suspend fun isGone(type: String, recordID: String): Boolean

    /** One workout's path. Another app's path can be read only while ours is open. */
    suspend fun route(recordID: String): RouteAnswer
}

data class SourceRecord(val record: HealthRecord, val route: RouteAnswer = RouteAnswer.None)

sealed interface RouteAnswer {
    data object None : RouteAnswer
    data class Available(val route: WorkoutRoute) : RouteAnswer
    /** There is one, but the person has to allow it, or open the app. */
    data object NeedsConsent : RouteAnswer
    /** The workout itself is gone. */
    data object RecordGone : RouteAnswer
}

sealed interface ChangesPage {
    /** Unused for 30 days. What changed since then can no longer be asked for. */
    data object Expired : ChangesPage

    data class Page(
        val records: List<SourceRecord>,
        val deletions: List<String>,
        val nextToken: String,
        val hasMore: Boolean,
    ) : ChangesPage
}

data class HistoryPage(val records: List<SourceRecord>, val nextPageToken: String?)

/** Health Connect limits how often an app may ask, and says so. */
class SourceBusyException(cause: Throwable? = null) : Exception("Health Connect asks to wait", cause)
