package com.pulshealth.seeder

import android.content.Intent
import android.os.Bundle
import android.util.Log
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseLap
import androidx.health.connect.client.records.ExerciseRoute
import androidx.health.connect.client.records.ExerciseRouteResult
import androidx.health.connect.client.records.ExerciseSegment
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.health.connect.client.units.Length
import androidx.health.connect.client.units.Mass
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlin.math.cos
import kotlin.math.sin
import kotlin.reflect.KClass
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.MainScope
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
    )

    private val permissions = setOf(
        HealthPermission.getReadPermission(WeightRecord::class),
        HealthPermission.getWritePermission(WeightRecord::class),
        HealthPermission.getReadPermission(ExerciseSessionRecord::class),
        HealthPermission.getWritePermission(ExerciseSessionRecord::class),
        HealthPermission.PERMISSION_WRITE_EXERCISE_ROUTE,
    )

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
        intent.getStringExtra("do")?.let(::start)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra("do")?.let(::start)
    }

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

    private suspend fun delete(): String {
        client.deleteRecords(WeightRecord::class, emptyList(), listOf(clientRecordId(4)))
        return "deleted"
    }
}
