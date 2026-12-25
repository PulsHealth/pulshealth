package com.pulshealth.sync

import android.content.Context
import android.content.pm.PackageManager
import android.text.format.DateUtils
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.request.AggregateGroupByDurationRequest
import androidx.health.connect.client.request.AggregateGroupByPeriodRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.pulshealth.core.FileRequest
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.HistoryPage
import com.pulshealth.core.RecordType
import com.pulshealth.core.RouteAnswer
import com.pulshealth.core.WorkoutRoute
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.export.CsvOptions
import com.pulshealth.core.export.ExportFiles
import com.pulshealth.core.export.ExportFormat
import com.pulshealth.core.export.ExportProgress
import com.pulshealth.core.export.ExportQuery
import com.pulshealth.core.export.ExportResult
import com.pulshealth.core.export.ExportRun
import com.pulshealth.core.export.ExportSource
import com.pulshealth.sync.HealthConnectSource.Companion.asking
import java.io.File
import java.time.Duration
import java.time.Instant
import java.time.LocalDateTime
import java.time.Period
import java.time.ZoneId
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Writes exports to this app's own temporary files. It shares nothing with the sync and its progress. */
class Exporter(
    private val context: Context,
    private val onScreen: OnScreen,
    private val clientVersion: String,
) {
    suspend fun access(): HealthAccess = HealthConnectSource(context).access()

    /** The latest workout of the range whose map Android would first ask the person about: one they remember. */
    suspend fun workoutToAsk(start: Long?, end: Long?, among: Set<String>? = null): String? = withContext(Dispatchers.IO) {
        val source = HealthConnectExportSource(context, onScreen)
        if (RecordType.WORKOUT.wire !in source.access().types) return@withContext null
        var latest: String? = null
        var token: String? = null
        do {
            val page = source.page(RecordType.WORKOUT.wire, start, end ?: System.currentTimeMillis(), token, 200)
            page.records.findLast { it.route == RouteAnswer.NeedsConsent && (among == null || it.record.id in among) }?.let { latest = it.record.id }
            token = page.nextPageToken
        } while (token != null)
        latest
    }

    /** Which of the workouts [waiting] for their maps to ask about: Android doesn't ask about one older than 30 days. */
    suspend fun mapToAsk(waiting: List<String>): String {
        val monthAgo = System.currentTimeMillis() - 30 * DateUtils.DAY_IN_MILLIS
        return runCatching { workoutToAsk(monthAgo, null, waiting.toSet()) }.getOrNull() ?: waiting.first()
    }

    suspend fun export(
        query: ExportQuery,
        format: ExportFormat,
        csv: CsvOptions,
        zipped: Boolean,
        /** The one map just allowed, when Android was not told to allow all of them. */
        allowed: WorkoutRoute?,
        /** The request that the files are for. They then have a folder of their own. */
        answer: FileRequest.Answer? = null,
        onProgress: (ExportProgress) -> Unit,
    ): ExportResult = withContext(Dispatchers.IO) {
        val folder = if (answer == null) Folder.EXPORTS else Folder.REQUESTS
        deleteFiles(context, folder)
        val directory = File(folder.of(context), UUID.randomUUID().toString()).apply { mkdirs() }
        val names = HashMap<String, String>()
        val result = ExportRun(
            HealthConnectExportSource(context, onScreen, allowed), query, ExportFiles(directory, format, csv, zipped, clientVersion, answer),
            appName = { names.getOrPut(it) { appName(it) } }, onProgress = onProgress,
        ).run()
        CleanUp.schedule(context)
        result
    }

    private fun appName(id: String) = try {
        val manager = context.packageManager
        manager.getApplicationLabel(manager.getApplicationInfo(id, 0)).toString()
    } catch (_: PackageManager.NameNotFoundException) {
        id
    }

    /** For an export that is shared and then forgotten. */
    class CleanUp(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
        override suspend fun doWork(): Result {
            deleteOldFiles(applicationContext)
            return Result.success()
        }

        internal companion object {
            fun schedule(context: Context) {
                val request = OneTimeWorkRequest.Builder(CleanUp::class.java).setInitialDelay(1, TimeUnit.DAYS).build()
                WorkManager.getInstance(context).enqueueUniqueWork("export-files", ExistingWorkPolicy.REPLACE, request)
            }
        }
    }

    /** The only folders other apps can be given files from (`res/xml/export_paths.xml`). */
    enum class Folder(private val path: String) {
        EXPORTS("exports"),
        REQUESTS("requests"),
        ;

        fun of(context: Context) = File(context.cacheDir, path)
    }

    companion object {
        private const val HOUR = 3_600_000L

        /**
         * For when the app starts. Android does not say when another app has
         * finished taking a file, and starts this app again to hand it one, so
         * files of the last hour stay.
         */
        fun deleteOldFiles(context: Context) = Folder.entries.forEach { deleteFiles(context, it, unusedFor = HOUR) }

        fun deleteFiles(context: Context, folder: Folder) = deleteFiles(context, folder, unusedFor = 0)

        private fun deleteFiles(context: Context, folder: Folder, unusedFor: Long) {
            val now = System.currentTimeMillis()
            folder.of(context).listFiles().orEmpty().filter { now - it.lastModified() >= unusedFor }.forEach { it.deleteRecursively() }
        }
    }
}

internal class HealthConnectExportSource(
    context: Context,
    private val onScreen: OnScreen,
    private val allowed: WorkoutRoute? = null,
) : ExportSource {
    private val client by lazy { HealthConnectClient.getOrCreate(context.applicationContext) }
    private val records = HealthConnectSource(context)
    private var access: HealthAccess? = null

    override suspend fun access(): HealthAccess = access ?: records.access().also { access = it }

    /** Off screen, Android answers with nothing unless background reading is allowed. */
    private suspend fun <T> reading(read: suspend () -> T): T =
        if (access().background) asking(read) else onScreen.whole { asking(read) }

    override suspend fun page(type: String, start: Long?, end: Long, pageToken: String?, pageSize: Int): HistoryPage = reading {
        val until = Instant.ofEpochMilli(end)
        val response = client.readRecords(
            ReadRecordsRequest(
                recordType = HealthConnectSource.recordClass(type),
                timeRangeFilter = if (start == null) TimeRangeFilter.before(until) else TimeRangeFilter.between(Instant.ofEpochMilli(start), until),
                ascendingOrder = true,
                pageSize = pageSize,
                pageToken = pageToken,
            ),
        )
        HistoryPage(response.records.map { it.toSource() }, response.pageToken?.takeIf { it.isNotEmpty() })
    }

    override suspend fun route(recordID: String): RouteAnswer =
        if (recordID == allowed?.recordID) RouteAnswer.Available(allowed) else reading { records.route(recordID) }

    override suspend fun sums(type: String, field: String, unit: AggregateUnit, start: Long, end: Long): Map<Long, Double> {
        val sum = ExportSums[type, field] ?: throw IllegalArgumentException("no total for $type.$field")
        val namesSources = HealthConnectSource.namesSources()
        val metrics = setOf(sum.metric)
        val period = when (unit) {
            AggregateUnit.HOUR -> null
            AggregateUnit.DAY -> Period.ofDays(1)
            AggregateUnit.WEEK -> Period.ofWeeks(1)
            AggregateUnit.MONTH -> Period.ofMonths(1)
        }
        val from = Instant.ofEpochMilli(start)
        val to = Instant.ofEpochMilli(end)
        // The calendar's days, not 24 hours: a day is 23 or 25 when clocks change.
        val zone = ZoneId.systemDefault()
        val results = reading {
            if (period == null) {
                client.aggregateGroupByDuration(
                    AggregateGroupByDurationRequest(metrics, TimeRangeFilter.between(from, to), Duration.ofHours(1)),
                ).map { it.startTime to it.result }
            } else {
                client.aggregateGroupByPeriod(
                    AggregateGroupByPeriodRequest(
                        metrics,
                        TimeRangeFilter.between(LocalDateTime.ofInstant(from, zone), LocalDateTime.ofInstant(to, zone)),
                        period,
                    ),
                ).map { it.startTime.atZone(zone).toInstant() to it.result }
            }
        }
        return buildMap { for ((time, result) in results) sum.of(result, namesSources)?.let { put(time.toEpochMilli(), it) } }
    }
}
