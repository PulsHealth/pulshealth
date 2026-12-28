package com.pulshealth.sync

import android.content.Context
import android.content.pm.PackageManager
import android.health.connect.HealthConnectException
import android.health.connect.HealthConnectManager
import android.health.connect.changelog.ChangeLogsRequest
import android.health.connect.changelog.ChangeLogsResponse
import android.os.Build
import android.os.OutcomeReceiver
import android.os.RemoteException
import android.os.ext.SdkExtensions
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.HealthConnectFeatures
import androidx.health.connect.client.aggregate.AggregateMetric
import androidx.health.connect.client.aggregate.AggregationResult
import androidx.health.connect.client.changes.DeletionChange
import androidx.health.connect.client.changes.UpsertionChange
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.ActivityIntensityRecord
import androidx.health.connect.client.records.BasalBodyTemperatureRecord
import androidx.health.connect.client.records.BasalMetabolicRateRecord
import androidx.health.connect.client.records.BloodGlucoseRecord
import androidx.health.connect.client.records.BloodPressureRecord
import androidx.health.connect.client.records.BodyFatRecord
import androidx.health.connect.client.records.BodyTemperatureRecord
import androidx.health.connect.client.records.BodyWaterMassRecord
import androidx.health.connect.client.records.BoneMassRecord
import androidx.health.connect.client.records.CervicalMucusRecord
import androidx.health.connect.client.records.CyclingPedalingCadenceRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ElevationGainedRecord
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.FloorsClimbedRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.HeightRecord
import androidx.health.connect.client.records.HydrationRecord
import androidx.health.connect.client.records.IntermenstrualBleedingRecord
import androidx.health.connect.client.records.LeanBodyMassRecord
import androidx.health.connect.client.records.MenstruationFlowRecord
import androidx.health.connect.client.records.MenstruationPeriodRecord
import androidx.health.connect.client.records.MindfulnessSessionRecord
import androidx.health.connect.client.records.NutritionRecord
import androidx.health.connect.client.records.OvulationTestRecord
import androidx.health.connect.client.records.OxygenSaturationRecord
import androidx.health.connect.client.records.PlannedExerciseSessionRecord
import androidx.health.connect.client.records.PowerRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.RespiratoryRateRecord
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.SexualActivityRecord
import androidx.health.connect.client.records.SkinTemperatureRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.SpeedRecord
import androidx.health.connect.client.records.StepsCadenceRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.Vo2MaxRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.records.WheelchairPushesRecord
import androidx.health.connect.client.request.AggregateGroupByPeriodRequest
import androidx.health.connect.client.request.ChangesTokenRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import com.pulshealth.core.ChangesPage
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.HistoryPage
import com.pulshealth.core.RecordShape
import com.pulshealth.core.RecordSource
import com.pulshealth.core.RecordType
import com.pulshealth.core.RouteAnswer
import com.pulshealth.core.SourceBusyException
import java.time.Instant
import java.time.LocalDate
import java.time.Period
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.reflect.KClass
import kotlinx.coroutines.suspendCancellableCoroutine

/** Health Connect on this phone. Reads only; this app never writes there. */
class HealthConnectSource(context: Context) : RecordSource {
    private val client by lazy { HealthConnectClient.getOrCreate(context.applicationContext) }
    private val manager by lazy { context.applicationContext.getSystemService(HealthConnectManager::class.java) }
    private val offered by lazy { offered(context) }

    // Android 14 came without either.
    override val tellsAllDeletions by lazy { HISTORY !in needUpdate(context) }

    override suspend fun access(): HealthAccess = asking {
        val granted = client.permissionController.getGrantedPermissions()
        HealthAccess(
            types = offered.filter { permission(it) in granted }.mapTo(HashSet()) { it.wire },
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
        ).whole(token, ::namedChanges) { find(recordClass(type), it)?.toSource() }.let { page ->
            // Android 14 puts a workout's path in here even where the person
            // has not allowed it. The workout itself gives the true answer.
            page.copy(records = page.records.map { if (it.route is RouteAnswer.Available) it.copy(route = route(it.record.id)) else it })
        }
    }

    /** The library has no way to ask for fewer changes at once. */
    private suspend fun namedChanges(token: String): NamedChanges = suspendCancellableCoroutine { waiting ->
        manager.getChangeLogs(
            ChangeLogsRequest.Builder(token).setPageSize(CHANGES_AT_ONCE).build(),
            Runnable::run,
            object : OutcomeReceiver<ChangeLogsResponse, HealthConnectException> {
                override fun onResult(few: ChangeLogsResponse) = waiting.resume(
                    NamedChanges(
                        few.upsertedRecords.map { it.metadata.id }, few.deletedLogs.map { it.deletedRecordId },
                        few.nextChangesToken, few.hasMorePages(),
                    ),
                )

                override fun onError(error: HealthConnectException) = waiting.resumeWithException(error)
            },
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
                pageSize = pageSize(type),
                pageToken = pageToken,
            ),
        )
        val records = response.records.map { it.toSource() }
        if (records.isNotEmpty()) readingsPerRecord[type] = records.sumOf { it.record.readings.size } / records.size
        HistoryPage(records, response.pageToken?.takeIf { it.isNotEmpty() })
    }

    /**
     * One app writes a heart rate a minute, another a day of them in one record.
     * So a page is sized by what the last one held: large enough for Health
     * Connect's limit on questions, small enough for the phone's memory.
     */
    private val readingsPerRecord = ConcurrentHashMap<String, Int>()

    private fun pageSize(type: String): Int {
        val readings = readingsPerRecord[type]
            ?: return if (RecordType.named(type)?.shape in severalReadings) FIRST_PAGE else PAGE
        return (READINGS_AT_ONCE / maxOf(readings, 1)).coerceIn(SMALLEST_PAGE, PAGE)
    }

    override suspend fun dayTotals(type: String, from: LocalDate, until: LocalDate): Map<LocalDate, Double> = asking {
        val (metric, value) = totals.getValue(RecordType.named(type)!!)
        client.aggregateGroupByPeriod(
            AggregateGroupByPeriodRequest(
                metrics = setOf(metric),
                timeRangeFilter = TimeRangeFilter.between(from.atStartOfDay(), until.atStartOfDay()),
                timeRangeSlicer = Period.ofDays(1),
            ),
        )
            .mapNotNull { day -> value(day.result)?.let { day.startTime.toLocalDate() to it } }
            .toMap()
            // 0 can also mean that the person lets no app count. No total is
            // better then: the server adds up the records itself.
            .filterValues { it > 0 }
    }

    override suspend fun route(recordID: String): RouteAnswer = asking {
        find(ExerciseSessionRecord::class, recordID)?.routeAnswer() ?: RouteAnswer.RecordGone
    }

    override suspend fun isGone(type: String, recordID: String): Boolean = asking {
        find(recordClass(type), recordID) == null
    }

    /** Null when Health Connect has no such record. Throws when it doesn't let the app look. */
    private suspend fun <T : Record> find(type: KClass<T>, recordID: String): T? = try {
        client.readRecord(type, recordID).record
    } catch (e: RemoteException) {
        // What the library throws for an ID that is not there.
        if (e.message == "No records") null else throw e
    }

    companion object {
        const val BACKGROUND = HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND
        const val HISTORY = HealthPermission.PERMISSION_READ_HEALTH_DATA_HISTORY

        /** Whether a total says which apps it comes from. An older Health Connect names none. */
        internal fun namesSources() = SdkExtensions.getExtensionVersion(Build.VERSION_CODES.UPSIDE_DOWN_CAKE) >= 10

        /** What to ask for in Android's own screen, all at once, to read [types]. */
        fun permissions(context: Context, types: Set<RecordType>): Set<String> =
            types.mapTo(HashSet(), ::permission) + BACKGROUND + HISTORY - needUpdate(context)

        /** [BACKGROUND] and [HISTORY], where this phone's Health Connect is too old to have them. */
        fun needUpdate(context: Context): Set<String> {
            if (!isAvailable(context)) return emptySet()
            val features = HealthConnectClient.getOrCreate(context).features
            return mapOf(
                BACKGROUND to HealthConnectFeatures.FEATURE_READ_HEALTH_DATA_IN_BACKGROUND,
                HISTORY to HealthConnectFeatures.FEATURE_READ_HEALTH_DATA_HISTORY,
            ).filterValues { features.getFeatureStatus(it) != HealthConnectFeatures.FEATURE_STATUS_AVAILABLE }.keys
        }

        /**
         * The types a person can choose: those whose permission this build's
         * manifest names, and that this phone's Health Connect knows. So to
         * leave a type out of a build, take its permission out of the manifest
         * (`app/src/release/AndroidManifest.xml`); nothing else lists them.
         */
        fun offered(context: Context): List<RecordType> {
            val named = context.packageManager
                .getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS)
                .requestedPermissions.orEmpty().toSet()
            val features = if (isAvailable(context)) HealthConnectClient.getOrCreate(context).features else null
            return RecordType.entries.filter { type ->
                permission(type) in named && newer[type].let {
                    it == null || features?.getFeatureStatus(it) == HealthConnectFeatures.FEATURE_STATUS_AVAILABLE
                }
            }
        }

        /** Types that came with an update of Health Connect, after Android 14. */
        private val newer = mapOf(
            RecordType.SKIN_TEMPERATURE to HealthConnectFeatures.FEATURE_SKIN_TEMPERATURE,
            RecordType.PLANNED_EXERCISE_SESSION to HealthConnectFeatures.FEATURE_PLANNED_EXERCISE,
            RecordType.MINDFULNESS_SESSION to HealthConnectFeatures.FEATURE_MINDFULNESS_SESSION,
            RecordType.ACTIVITY_INTENSITY to HealthConnectFeatures.FEATURE_ACTIVITY_INTENSITY,
        )

        private class Total<T : Any>(val metric: AggregateMetric<T>, val number: (T) -> Double) {
            operator fun component1() = metric
            operator fun component2(): (AggregationResult) -> Double? = { result -> result[metric]?.let(number) }
        }

        /** In the units of `metrics.json`, as the records are. */
        private val totals = mapOf(
            RecordType.STEPS to Total(StepsRecord.COUNT_TOTAL) { it.toDouble() },
            RecordType.DISTANCE to Total(DistanceRecord.DISTANCE_TOTAL) { it.inMeters },
            RecordType.ELEVATION_GAINED to Total(ElevationGainedRecord.ELEVATION_GAINED_TOTAL) { it.inMeters },
            RecordType.FLOORS_CLIMBED to Total(FloorsClimbedRecord.FLOORS_CLIMBED_TOTAL) { it },
            RecordType.WHEELCHAIR_PUSHES to Total(WheelchairPushesRecord.COUNT_TOTAL) { it.toDouble() },
            RecordType.ACTIVE_CALORIES_BURNED to
                Total(ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL) { it.inKilocalories },
        )

        private val severalReadings = setOf(RecordShape.SERIES, RecordShape.SESSION)
        private const val PAGE = 1_000

        /** What apps write in one go is counted as one, so a step can hold more. */
        private const val CHANGES_AT_ONCE = 100
        private const val FIRST_PAGE = 100
        private const val SMALLEST_PAGE = 20
        private const val READINGS_AT_ONCE = 50_000
        private const val TEN_YEARS = 10L * 366 * 86_400

        fun permission(type: RecordType): String = HealthPermission.getReadPermission(recordClass(type))

        fun isAvailable(context: Context) =
            HealthConnectClient.getSdkStatus(context) == HealthConnectClient.SDK_AVAILABLE

        internal fun recordClass(type: String): KClass<out Record> =
            recordClass(RecordType.named(type) ?: throw IllegalArgumentException("no such type: $type"))

        internal fun recordClass(type: RecordType): KClass<out Record> = when (type) {
            RecordType.STEPS -> StepsRecord::class
            RecordType.DISTANCE -> DistanceRecord::class
            RecordType.ELEVATION_GAINED -> ElevationGainedRecord::class
            RecordType.FLOORS_CLIMBED -> FloorsClimbedRecord::class
            RecordType.WHEELCHAIR_PUSHES -> WheelchairPushesRecord::class
            RecordType.ACTIVE_CALORIES_BURNED -> ActiveCaloriesBurnedRecord::class
            RecordType.TOTAL_CALORIES_BURNED -> TotalCaloriesBurnedRecord::class
            RecordType.STEPS_CADENCE -> StepsCadenceRecord::class
            RecordType.SPEED -> SpeedRecord::class
            RecordType.POWER -> PowerRecord::class
            RecordType.CYCLING_PEDALING_CADENCE -> CyclingPedalingCadenceRecord::class
            RecordType.VO2_MAX -> Vo2MaxRecord::class
            RecordType.ACTIVITY_INTENSITY -> ActivityIntensityRecord::class
            RecordType.WORKOUT -> ExerciseSessionRecord::class
            RecordType.WEIGHT -> WeightRecord::class
            RecordType.HEIGHT -> HeightRecord::class
            RecordType.BODY_FAT -> BodyFatRecord::class
            RecordType.LEAN_BODY_MASS -> LeanBodyMassRecord::class
            RecordType.BONE_MASS -> BoneMassRecord::class
            RecordType.BODY_WATER_MASS -> BodyWaterMassRecord::class
            RecordType.BASAL_METABOLIC_RATE -> BasalMetabolicRateRecord::class
            RecordType.HEART_RATE -> HeartRateRecord::class
            RecordType.RESTING_HEART_RATE -> RestingHeartRateRecord::class
            RecordType.HEART_RATE_VARIABILITY_RMSSD -> HeartRateVariabilityRmssdRecord::class
            RecordType.OXYGEN_SATURATION -> OxygenSaturationRecord::class
            RecordType.RESPIRATORY_RATE -> RespiratoryRateRecord::class
            RecordType.BLOOD_PRESSURE -> BloodPressureRecord::class
            RecordType.BLOOD_GLUCOSE -> BloodGlucoseRecord::class
            RecordType.BODY_TEMPERATURE -> BodyTemperatureRecord::class
            RecordType.BASAL_BODY_TEMPERATURE -> BasalBodyTemperatureRecord::class
            RecordType.SKIN_TEMPERATURE -> SkinTemperatureRecord::class
            RecordType.SLEEP_SESSION -> SleepSessionRecord::class
            RecordType.HYDRATION -> HydrationRecord::class
            RecordType.NUTRITION -> NutritionRecord::class
            RecordType.MINDFULNESS_SESSION -> MindfulnessSessionRecord::class
            RecordType.MENSTRUATION_FLOW -> MenstruationFlowRecord::class
            RecordType.INTERMENSTRUAL_BLEEDING -> IntermenstrualBleedingRecord::class
            RecordType.CERVICAL_MUCUS -> CervicalMucusRecord::class
            RecordType.OVULATION_TEST -> OvulationTestRecord::class
            RecordType.SEXUAL_ACTIVITY -> SexualActivityRecord::class
            RecordType.MENSTRUATION_PERIOD -> MenstruationPeriodRecord::class
            RecordType.PLANNED_EXERCISE_SESSION -> PlannedExerciseSessionRecord::class
        }

        /** Tells "later" from "no" in what Health Connect throws. */
        internal suspend fun <T> asking(action: suspend () -> T): T = try {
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
    }
}
