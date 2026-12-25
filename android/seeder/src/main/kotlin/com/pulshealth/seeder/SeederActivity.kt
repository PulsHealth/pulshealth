package com.pulshealth.seeder

import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.util.Log
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.HealthConnectFeatures
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.aggregate.AggregateMetric
import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ElevationGainedRecord
import androidx.health.connect.client.records.ExerciseLap
import androidx.health.connect.client.records.ExerciseRoute
import androidx.health.connect.client.records.ExerciseRouteResult
import androidx.health.connect.client.records.ExerciseSegment
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.FloorsClimbedRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.records.WheelchairPushesRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.request.AggregateRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.health.connect.client.units.Energy
import androidx.health.connect.client.units.Length
import androidx.health.connect.client.units.Mass
import com.pulshealth.madeup.EveryType
import com.pulshealth.madeup.Sample
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.zip.GZIPInputStream
import kotlin.math.cos
import kotlin.math.sin
import kotlin.reflect.KClass
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject

/**
 * A button for each thing a health app does to its records. From a script:
 *
 *     adb shell am start -n com.pulshealth.seeder/.SeederActivity --es do weights
 *     adb logcat -s Seeder
 */
class SeederActivity : ComponentActivity() {
    private val client by lazy { HealthConnectClient.getOrCreate(this) }
    private lateinit var status: TextView
    private var waiting: String? = null

    private val actions = linkedMapOf<String, Pair<String, suspend () -> String>>(
        "weights" to ("Add 30 weights" to { addWeights(count = 30, firstDaysAgo = 0) }),
        "old" to ("Add 1,500 weights older than 30 days" to { addWeights(count = 1_500, firstDaysAgo = 40) }),
        "runs" to ("Add 3 runs with maps" to { addRuns() }),
        "edit" to ("Edit a weight and a run" to { edit() }),
        "delete" to ("Delete a weight" to { delete() }),
        "dump" to ("Write all records to a file" to { dump() }),
        "auto" to ("Add a weight from 5 years ago" to { addWeights(count = 1, firstDaysAgo = 1_826) }),
        "now" to ("Add a weight measured now" to { addWeightNow() }),
        "types" to ("Add one record of every type" to { addEveryType() }),
        "sample" to ("Add the sample person's weeks" to { addSample() }),
        "dense" to ("Add a year of heart rate, one a minute" to { addDenseYear() }),
        "steps" to ("Delete the steps of 2 days ago" to { deleteSteps() }),
        "allow" to ("Ask Health Connect for everything" to { "answered" }),
        "totals" to ("Write day totals to a file" to { totals() }),
    )

    /** All that the manifest names, as far as this phone knows them. */
    private val permissions by lazy {
        packageManager.getPackageInfo(packageName, PackageManager.GET_PERMISSIONS).requestedPermissions.orEmpty()
            .filter { it.startsWith("android.permission.health.") }
            .filter { runCatching { packageManager.getPermissionInfo(it, 0) }.isSuccess }.toSet()
    }

    private val ask = registerForActivityResult(PermissionController.createRequestPermissionResultContract()) {
        waiting?.let(::run)
        waiting = null
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val list = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            fitsSystemWindows = true
            setPadding(48, 48, 48, 48)
        }
        status = TextView(this).apply { textSize = 18f }
        for ((name, action) in actions) {
            list.addView(Button(this).apply { text = action.first; setOnClickListener { start(name) } })
        }
        list.addView(status)
        setContentView(list)
        intent.getStringExtra("do")?.let(::script)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra("do")?.let(::script)
    }

    /** A script grants what it needs itself, and answers only the question it asked for. */
    private fun script(name: String) = if (name == "allow") start(name) else run(name)

    private fun start(name: String) {
        MainScope().launch {
            if (client.permissionController.getGrantedPermissions().containsAll(permissions)) {
                run(name)
            } else {
                waiting = name
                ask.launch(permissions)
            }
        }
    }

    private fun run(name: String) {
        MainScope().launch(Dispatchers.Default) {
            val result = runCatching { actions.getValue(name).second() }.getOrElse { "failed: $it" }
            Log.i("Seeder", "$name: $result")
            runOnUiThread { status.text = result }
        }
    }

    private val today: Instant = Instant.now().truncatedTo(ChronoUnit.DAYS)
    private fun offset(time: Instant) = ZoneId.systemDefault().rules.getOffset(time)

    private fun weight(daysAgo: Int, kilograms: Double, version: Long = 1): WeightRecord {
        val time = today.minus(daysAgo.toLong(), ChronoUnit.DAYS).minusSeconds(3_600)
        return WeightRecord(
            time = time,
            zoneOffset = offset(time),
            weight = Mass.kilograms(kilograms),
            metadata = Metadata.autoRecorded(
                Device(Device.TYPE_SCALE, "Example", "Scale 1"), clientRecordId(daysAgo), version,
            ),
        )
    }

    private fun clientRecordId(daysAgo: Int) = "weight-${today.minus(daysAgo.toLong(), ChronoUnit.DAYS)}"

    private suspend fun addWeights(count: Int, firstDaysAgo: Int): String {
        val records = List(count) { weight(firstDaysAgo + it, 70 + it % 50 / 10.0) }
        records.chunked(500).forEach { client.insertRecords(it) }
        return "$count weights"
    }

    /** Another record each time, unlike the others. */
    private suspend fun addWeightNow(): String {
        val now = Instant.now().truncatedTo(ChronoUnit.SECONDS)
        client.insertRecords(
            listOf(
                WeightRecord(
                    time = now,
                    zoneOffset = offset(now),
                    weight = Mass.kilograms(72.5),
                    metadata = Metadata.manualEntry(),
                ),
            ),
        )
        return "a weight now"
    }

    private fun run(daysAgo: Int, title: String, version: Long = 1): ExerciseSessionRecord {
        val start = today.minus(daysAgo.toLong(), ChronoUnit.DAYS).minusSeconds(7_200)
        val end = start.plusSeconds(1_800)
        val half = start.plusSeconds(900)
        return ExerciseSessionRecord(
            startTime = start,
            startZoneOffset = offset(start),
            endTime = end,
            endZoneOffset = offset(end),
            metadata = Metadata.activelyRecorded(
                Device(Device.TYPE_WATCH, "Example", "Watch 1"), "run-${start.epochSecond}", version,
            ),
            exerciseType = ExerciseSessionRecord.EXERCISE_TYPE_RUNNING,
            title = title,
            notes = "Made up",
            segments = listOf(ExerciseSegment(start, end, ExerciseSegment.EXERCISE_SEGMENT_TYPE_RUNNING)),
            laps = listOf(
                ExerciseLap(start, half, Length.meters(2_500.0)),
                ExerciseLap(half, end, Length.meters(2_450.5)),
            ),
            exerciseRoute = ExerciseRoute(
                List(300) {
                    val angle = it / 300.0 * 2 * Math.PI
                    ExerciseRoute.Location(
                        time = start.plusSeconds(it * 6L),
                        latitude = 45.0 + 0.01 * sin(angle),
                        longitude = 9.0 + 0.01 * cos(angle),
                        horizontalAccuracy = Length.meters(4.0),
                        altitude = Length.meters(120 + 5 * sin(angle)),
                    )
                },
            ),
        )
    }

    private suspend fun addRuns(): String {
        client.insertRecords(listOf(1, 3, 5).map { run(it, "Morning run") })
        return "3 runs"
    }

    /** The same client IDs with a higher version: Health Connect changes the records in place. */
    private suspend fun edit(): String {
        val version = System.currentTimeMillis()
        client.insertRecords(listOf(weight(2, 99.9, version)))
        client.insertRecords(listOf(run(3, "Renamed run", version)))
        return "edited"
    }

    /** What Health Connect holds, for a script to compare with a server. */
    private suspend fun dump(): String {
        val lines = all(WeightRecord::class).map {
            JSONObject().put("type", "WeightRecord").put("start", it.time.toEpochMilli())
                .put("end", it.time.toEpochMilli()).put("offset", it.zoneOffset?.totalSeconds)
                .put("kilograms", it.weight.inKilograms)
        } + all(ExerciseSessionRecord::class).map {
            JSONObject().put("type", "ExerciseSessionRecord").put("start", it.startTime.toEpochMilli())
                .put("end", it.endTime.toEpochMilli()).put("offset", it.startZoneOffset?.totalSeconds)
                .put("title", it.title).put("laps", it.laps.size)
                .put("points", (it.exerciseRouteResult as? ExerciseRouteResult.Data)?.exerciseRoute?.route?.size ?: 0)
        }
        File(getExternalFilesDir(null), "records.jsonl").writeText(lines.joinToString("\n"))
        return "${lines.size} records written"
    }

    private suspend fun <T : Record> all(type: KClass<T>): List<T> = buildList {
        var page: String? = null
        do {
            val end = TimeRangeFilter.before(Instant.now().plus(1, ChronoUnit.DAYS))
            val response = client.readRecords(ReadRecordsRequest(type, end, pageToken = page))
            addAll(response.records)
            page = response.pageToken
        } while (!page.isNullOrEmpty())
    }

    /**
     * One record of each type, from yesterday noon, with the values of the
     * example in docs/protocol. One at a time, because a phone may not know a
     * type yet: those are named in the answer.
     */
    private suspend fun addEveryType(): String {
        val first = today.minus(12, ChronoUnit.HOURS)
        val improved = client.features.getFeatureStatus(HealthConnectFeatures.FEATURE_EXERCISE_SESSION_IMPROVEMENTS) ==
            HealthConnectFeatures.FEATURE_STATUS_AVAILABLE
        val refused = EveryType(first).records(improved).mapNotNull { record ->
            val problem = runCatching { client.insertRecords(listOf(record)) }.exceptionOrNull() ?: return@mapNotNull null
            Log.w("Seeder", "${record::class.simpleName} refused", problem)
            record::class.simpleName
        }
        return "from ${first.toEpochMilli()}, effort $improved, refused ${refused.joinToString(",").ifEmpty { "none" }}"
    }

    private suspend fun addSample(): String {
        val file = File(getExternalFilesDir(null), "sample.ndjson.gz")
        val now = Instant.now()
        val lines = GZIPInputStream(file.inputStream()).bufferedReader().readLines()
        val (records, others) = lines.partition { it.startsWith("{\"record\"") }
        // Half a year at once is more than an app's memory holds.
        val parts = records.chunked(4_000).asSequence().map { Sample(others + it, now) }
        var count = 0
        var shift = 0L
        for (part in parts) {
            shift = part.shift
            for (few in part.records().chunked(200)) {
                insertPatiently(few)
                count += few.size
            }
        }
        return "$count records, shift $shift, until ${now.toEpochMilli()}"
    }

    /** Android lets an app write only so much at a time, and half a year is more. */
    private suspend fun insertPatiently(records: List<Record>) {
        repeat(40) {
            val problem = runCatching { client.insertRecords(records) }.exceptionOrNull() ?: return
            if ("quota" !in problem.toString().lowercase()) throw problem
            Log.i("Seeder", "waiting: $problem")
            delay(15_000)
        }
        client.insertRecords(records)
    }

    /** As much as a watch that never rests would leave: to see how the app copes, not to look real. */
    private suspend fun addDenseYear(): String {
        val end = Instant.now().truncatedTo(ChronoUnit.HOURS)
        for (hours in (1L..365L * 24).chunked(100)) {
            insertPatiently(
                hours.map { ago ->
                    val start = end.minus(ago, ChronoUnit.HOURS)
                    HeartRateRecord(
                        startTime = start, startZoneOffset = offset(start),
                        endTime = start.plusSeconds(3_600), endZoneOffset = offset(start),
                        samples = List(60) { HeartRateRecord.Sample(start.plusSeconds(it * 60L), 55L + (ago * 7 + it * 3) % 60) },
                        metadata = Metadata.autoRecorded(Device(Device.TYPE_WATCH, "Example", "Watch 1")),
                    )
                },
            )
        }
        return "${365 * 24 * 60} readings"
    }

    private suspend fun deleteSteps(): String {
        val day = LocalDate.now().minusDays(2)
        client.deleteRecords(StepsRecord::class, TimeRangeFilter.between(day.atStartOfDay(), day.plusDays(1).atStartOfDay()))
        return "deleted $day"
    }

    /** Health Connect's own sum for each of the last 40 days that has data. */
    private suspend fun totals(): String {
        val metrics = mapOf<String, Pair<AggregateMetric<*>, (Any) -> Double>>(
            "StepsRecord" to (StepsRecord.COUNT_TOTAL to { (it as Long).toDouble() }),
            "DistanceRecord" to (DistanceRecord.DISTANCE_TOTAL to { (it as Length).inMeters }),
            "ElevationGainedRecord" to (ElevationGainedRecord.ELEVATION_GAINED_TOTAL to { (it as Length).inMeters }),
            "FloorsClimbedRecord" to (FloorsClimbedRecord.FLOORS_CLIMBED_TOTAL to { it as Double }),
            "WheelchairPushesRecord" to (WheelchairPushesRecord.COUNT_TOTAL to { (it as Long).toDouble() }),
            "ActiveCaloriesBurnedRecord" to
                (ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL to { (it as Energy).inKilocalories }),
        )
        val lines = metrics.flatMap { (type, metric) ->
            (0L..40L).mapNotNull { before ->
                val day = LocalDate.now().minusDays(before)
                val period = TimeRangeFilter.between(day.atStartOfDay(), day.plusDays(1).atStartOfDay())
                val result = client.aggregate(AggregateRequest(setOf(metric.first), period))
                if (result.dataOrigins.isEmpty()) return@mapNotNull null
                result[metric.first]?.let { JSONObject().put("type", type).put("date", "$day").put("value", metric.second(it)) }
            }
        }
        File(getExternalFilesDir(null), "totals.jsonl").writeText(lines.joinToString("\n"))
        return "${lines.size} totals written"
    }

    private suspend fun delete(): String {
        client.deleteRecords(WeightRecord::class, emptyList(), listOf(clientRecordId(4)))
        return "deleted"
    }
}
