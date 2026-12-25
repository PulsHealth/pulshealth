package com.pulshealth.sync

import android.content.Context
import android.content.pm.PackageManager
import android.health.connect.HealthConnectException
import android.os.RemoteException
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.HealthConnectFeatures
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
    private val offered by lazy { offered(context) }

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

    companion object {
        const val BACKGROUND = HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND
        const val HISTORY = HealthPermission.PERMISSION_READ_HEALTH_DATA_HISTORY

        /** What to ask for in Android's own screen, all at once, to read [types]. */
        fun permissions(types: Set<RecordType>): Set<String> = types.mapTo(HashSet(), ::permission) + BACKGROUND + HISTORY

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

        private const val PAGE = 1_000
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
