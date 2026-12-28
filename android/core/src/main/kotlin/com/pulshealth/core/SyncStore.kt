package com.pulshealth.core

/** How far one type has come for one server. */
data class TypeProgress(
    /** Taken before any history is read, so nothing written meanwhile is missed. */
    val changesToken: String? = null,
    /** History is confirmed from now back to this start time. */
    val readBackTo: Long? = null,
    val historyComplete: Boolean = false,
    /** Where that history began, when the person asked for less than all of it. */
    val historyFrom: Long? = null,
    /** Whether that history was read with access to more than 30 days. */
    val hadHistoryAccess: Boolean = false,
    val recordsSent: Long = 0,
    /** Deletions may have been missed: what the server holds from before this time is still to be compared. */
    val compareBefore: Long? = null,
    /** When the latest record that was sent started. */
    val newest: Long? = null,
)

/**
 * Where progress for one server is kept: bookmarks, dates and the IDs of
 * workouts whose map the server does not have. Never a health reading.
 */
interface SyncStore {
    suspend fun progress(type: String): TypeProgress

    /**
     * Saves, all or nothing, what the server has just confirmed. Called only
     * after a 2xx answer (or when there was nothing to send).
     */
    suspend fun commit(
        type: String,
        progress: TypeProgress,
        routesToSend: List<String> = emptyList(),
        routesSettled: List<String> = emptyList(),
    )

    /** Workouts whose path the server does not have, in the order they came. */
    suspend fun waitingRoutes(): List<String>

    suspend fun settleRoute(recordID: String)
}

class MemorySyncStore : SyncStore {
    private val types = mutableMapOf<String, TypeProgress>()
    private val routes = linkedSetOf<String>()

    override suspend fun progress(type: String) = types[type] ?: TypeProgress()

    override suspend fun commit(
        type: String,
        progress: TypeProgress,
        routesToSend: List<String>,
        routesSettled: List<String>,
    ) {
        types[type] = progress
        routes -= routesSettled.toSet()
        routes += routesToSend
    }

    override suspend fun waitingRoutes() = routes.toList()

    override suspend fun settleRoute(recordID: String) {
        routes -= recordID
    }
}
