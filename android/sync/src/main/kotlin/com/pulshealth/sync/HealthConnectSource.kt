package com.pulshealth.sync

import android.content.Context
import android.health.connect.HealthConnectException
import android.os.RemoteException
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.changes.DeletionChange
import androidx.health.connect.client.changes.UpsertionChange
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.request.ChangesTokenRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import com.pulshealth.core.ChangesPage
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.HistoryPage
import com.pulshealth.core.RecordSource
import com.pulshealth.core.RecordType
import com.pulshealth.core.RouteAnswer
import com.pulshealth.core.SourceBusyException
import java.time.Instant
import kotlin.reflect.KClass

/** Health Connect on this phone. Reads only; this app never writes there. */
class HealthConnectSource(context: Context) : RecordSource {
    private val client by lazy { HealthConnectClient.getOrCreate(context.applicationContext) }

    override suspend fun access(): HealthAccess = asking {
        val granted = client.permissionController.getGrantedPermissions()
        HealthAccess(
            types = RecordType.entries.filter { permission(it) in granted }.mapTo(HashSet()) { it.wire },
            background = BACKGROUND in granted,
            history = HISTORY in granted,
        )
    }

    override suspend fun changesToken(type: String): String = asking {
        client.getChangesToken(ChangesTokenRequest(setOf(recordClass(type))))
    }

    override suspend fun changes(type: String, token: String): ChangesPage = asking {
        val response = client.getChanges(token)
        if (response.changesTokenExpired) return@asking ChangesPage.Expired
        ChangesPage.Page(
            records = response.changes.filterIsInstance<UpsertionChange>().map { it.record.toSource() },
            deletions = response.changes.filterIsInstance<DeletionChange>().map { it.recordId },
            nextToken = response.nextChangesToken,
            hasMore = response.hasMore,
        )
    }

    override suspend fun history(type: String, before: Long?, pageToken: String?, from: Long?): HistoryPage = asking {
        // Records can lie in the future, by a wrong clock or a planned meal, so
        // "all" has an end far ahead and not now.
        val end = before?.let(Instant::ofEpochMilli) ?: Instant.now().plusSeconds(TEN_YEARS)
        val response = client.readRecords(
            ReadRecordsRequest(
                recordType = recordClass(type),
                timeRangeFilter = if (from == null) TimeRangeFilter.before(end)
                else TimeRangeFilter.between(Instant.ofEpochMilli(from), end),
                ascendingOrder = false,
                pageSize = PAGE,
                pageToken = pageToken,
            ),
        )
        HistoryPage(response.records.map { it.toSource() }, response.pageToken?.takeIf { it.isNotEmpty() })
    }

    override suspend fun route(recordID: String): RouteAnswer = asking {
        val session = try {
            client.readRecord(ExerciseSessionRecord::class, recordID).record
        } catch (e: RemoteException) {
            // What the library throws for an ID that is not there.
            if (e.message == "No records") return@asking RouteAnswer.RecordGone
            throw e
        }
        session.routeAnswer()
    }

    private suspend fun <T> asking(action: suspend () -> T): T = try {
        action()
    } catch (e: Exception) {
        val cause = generateSequence<Throwable>(e) { it.cause }.filterIsInstance<HealthConnectException>().firstOrNull()
        when (cause?.errorCode) {
            HealthConnectException.ERROR_RATE_LIMIT_EXCEEDED,
            HealthConnectException.ERROR_DATA_SYNC_IN_PROGRESS,
            -> throw SourceBusyException(e)
            else -> throw e
        }
    }

    companion object {
        const val BACKGROUND = HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND
        const val HISTORY = HealthPermission.PERMISSION_READ_HEALTH_DATA_HISTORY

        /** What the app asks for in Android's own screen, all at once. */
        fun permissions(types: Set<RecordType>): Set<String> = types.mapTo(HashSet(), ::permission) + BACKGROUND + HISTORY

        private const val PAGE = 1_000
        private const val TEN_YEARS = 10L * 366 * 86_400

        fun permission(type: RecordType): String = HealthPermission.getReadPermission(recordClass(type.wire))

        fun isAvailable(context: Context) =
            HealthConnectClient.getSdkStatus(context) == HealthConnectClient.SDK_AVAILABLE

        private fun recordClass(type: String): KClass<out Record> = when (type) {
            RecordType.WEIGHT.wire -> WeightRecord::class
            RecordType.WORKOUT.wire -> ExerciseSessionRecord::class
            else -> throw IllegalArgumentException("no such type: $type")
        }
    }
}
