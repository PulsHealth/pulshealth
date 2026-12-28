package com.pulshealth.core.export

import com.pulshealth.core.Asked
import com.pulshealth.core.FileRequest
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.HealthRecord
import com.pulshealth.core.HistoryPage
import com.pulshealth.core.Reading
import com.pulshealth.core.ReadingValue
import com.pulshealth.core.RecordDevice
import com.pulshealth.core.RecordType
import com.pulshealth.core.RouteAnswer
import com.pulshealth.core.RoutePoint
import com.pulshealth.core.SourceBusyException
import com.pulshealth.core.SourceRecord
import com.pulshealth.core.SyncEngine
import com.pulshealth.core.WorkoutRoute
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.zip.ZipFile
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

private const val WORKOUT = SyncEngine.WORKOUT
private const val HEART = "HeartRateRecord"
private const val STEPS = "StepsRecord"
private const val WEIGHT = "WeightRecord"
private const val FAT = "BodyFatRecord"
private const val SLEEP = "SleepSessionRecord"
private const val PRESSURE = "BloodPressureRecord"
private const val DISTANCE = "DistanceRecord"
private const val ENERGY = "ActiveCaloriesBurnedRecord"
private const val BURNED = "TotalCaloriesBurnedRecord"
private const val MINUTE = 60_000L
private const val HOUR = 60 * MINUTE
private const val DAY = 24 * HOUR

/** Health Connect in memory. */
private class FakeSource(records: List<HealthRecord>) : ExportSource {
    val records = records.sortedBy { it.start }
    var access = HealthAccess(
        setOf(WORKOUT, HEART, STEPS, WEIGHT, FAT, SLEEP, PRESSURE, DISTANCE, ENERGY, BURNED), background = false, history = true,
    )
    val routes = mutableMapOf<String, RouteAnswer>()
    val sums = mutableMapOf<Pair<AggregateUnit, Long>, Double>()
    var beforePage: (type: String, page: Int) -> Unit = { _, _ -> }
    var pages = 0
    val askedSums = mutableListOf<Pair<Long, Long>>()

    override suspend fun access() = access

    override suspend fun page(type: String, start: Long?, end: Long, pageToken: String?, pageSize: Int): HistoryPage {
        beforePage(type, pages++)
        val all = records.filter { it.type == type && it.end >= (start ?: Long.MIN_VALUE) && it.start < end }
        val from = pageToken?.toInt() ?: 0
        val page = all.drop(from).take(pageSize).map { SourceRecord(it, routes[it.id]?.let { RouteAnswer.NeedsConsent } ?: RouteAnswer.None) }
        return HistoryPage(page, if (from + page.size < all.size) "${from + page.size}" else null)
    }

    override suspend fun route(recordID: String) = routes.getValue(recordID)

    override suspend fun sums(type: String, field: String, unit: AggregateUnit, start: Long, end: Long): Map<Long, Double> {
        askedSums += start to end
        return sums.filterKeys { it.first == unit && it.second in start until end }.mapKeys { it.key.second }
    }
}

class ExportTest {
    @get:Rule val folder = TemporaryFolder()

    private val zone = ZoneId.of("Europe/Rome")
    private fun at(day: String, hour: Int = 0, minute: Int = 0) =
        LocalDate.parse(day).atTime(hour, minute).atZone(zone).toInstant().toEpochMilli()

    private val now = at("2026-12-20", 15)

    private fun number(field: String, value: Double, start: Long, end: Long = start) =
        Reading(field, start, end, ReadingValue.Number(value))

    private fun record(
        id: String, type: String, start: Long, end: Long = start, vararg readings: Reading,
        app: String? = "com.watch", device: String? = null, detail: JsonObject? = null,
    ) = HealthRecord(
        id, type, start, end, app = app, device = device?.let { RecordDevice("watch", "Samsung", it) },
        readings = readings.toList(), detail = detail, startOffset = 3_600, modified = start,
    )

    private fun heart(id: String, value: Double, time: Long, app: String = "com.watch") =
        record(id, HEART, time, time, number("beatsPerMinute", value, time), app = app)

    private fun run(id: String, start: Long, end: Long, app: String = "com.watch") = record(
        id, WORKOUT, start, end, app = app, detail = JsonObject(mapOf("exerciseType" to JsonPrimitive("running"))),
    )

    private suspend fun export(
        source: ExportSource,
        selection: ExportSelection,
        format: ExportFormat = ExportFormat.CSV,
        start: Long? = null,
        end: Long? = null,
        csv: CsvOptions = CsvOptions(),
        zipped: Boolean = false,
        progress: (ExportProgress) -> Unit = {},
    ) = ExportRun(
        source, ExportQuery(selection, start, end, zone, now),
        ExportFiles(File(folder.root, "one").also { it.mkdirs() }, format, csv, zipped, "1.0 (1)"),
        appName = { if (it == "com.watch") "Watch, Inc" else it }, onProgress = progress,
    ).run()

    private fun ExportResult.text(name: String) =
        files.single { it.name.endsWith("-$name.csv") }.readText()

    private fun ExportResult.manifest() =
        Json.parseToJsonElement(files.single { it.name.endsWith("-manifest.json") }.readText()).jsonObject

    @Test
    fun columnsAreTheIPhonesAsDocumented() {
        val documented = File(System.getProperty("puls.export")).readLines()
            .filter { "| yes |" in it || "| no — device only |" in it }
            .associate { line ->
                val cells = line.trim('|').split("|").map { it.trim() }
                cells[0].trim('`') to cells[2].split(",").map { it.trim().trim('`') }
            }
        for (dataset in ExportDataset.entries) assertEquals(dataset.wire, documented[dataset.wire], dataset.columns)
    }

    @Test
    fun oneRowPerReadingInTheMetricsUnit() = runTest {
        val t = at("2026-12-01", 8)
        val source = FakeSource(
            listOf(
                record("p", PRESSURE, t, t, number("systolic", 121.0, t), number("diastolic", 79.5, t)),
                record("f", FAT, t, t, number("percentage", 57.0, t), app = "com.scale"),
                record("s", SLEEP, t, t + HOUR, Reading("stage", t, t + MINUTE, ReadingValue.State("deep"))),
                record("n", SLEEP, t + DAY, t + DAY + HOUR),
            ),
        )
        val result = export(source, ExportSelection(setOf(PRESSURE, FAT, SLEEP)))
        assertEquals(
            """
            type,unit,uuid,start,end,value,label,source
            body_fat,%,f,$t,$t,0.57,,com.scale
            blood_pressure_systolic,mmHg,p,$t,$t,121,,"Watch, Inc"
            blood_pressure_diastolic,mmHg,p,$t,$t,79.5,,"Watch, Inc"
            sleep_stage,,s,$t,${t + MINUTE},5,deep,"Watch, Inc"
            sleep_stage,,n,${t + DAY},${t + DAY + HOUR},2,asleep,"Watch, Inc"
            """.trimIndent().lines().toSet(),
            result.text("samples").trimEnd().lines().toSet(),
        )
        assertEquals(mapOf(ExportDataset.SAMPLES to 5L), result.rows)
        assertTrue(result.isComplete)
        assertTrue(result.manifest()["complete"]!!.jsonPrimitive.boolean)
    }

    @Test
    fun aRequestedFileSaysWhatItAnswersAndLeavesOutTheDaysBefore() = runTest {
        // A Tuesday: its week began before the first day that was asked for.
        val asked = Asked.values(RecordType.HEART_RATE, AggregateFunction.AVERAGE, AggregateUnit.WEEK) + Asked.records(RecordType.WEIGHT)
        val link = FileRequest.link(
            asked, LocalDate.of(2026, 12, 1), LocalDate.of(2026, 12, 14), ExportFormat.JSONL, null, "Sam", "", Instant.ofEpochMilli(now),
        )
        val request = FileRequest.parse(link!!, now = Instant.ofEpochMilli(now), zone = zone)
        val period = request.period(zone)
        val types = setOf(RecordType.HEART_RATE)
        val query = ExportQuery(request.selection(types), period.first, period.last + 1, zone, maxOf(now, period.last + 1), onlyWhole = true)
        val beats = listOf("2026-11-30", "2026-12-02", "2026-12-08").map { heart(it, 60.0, at(it, 9)) }
        val files = ExportFiles(File(folder.root, "one").also { it.mkdirs() }, ExportFormat.CSV, answer = FileRequest.Answer(request, types, "submission"))
        val result = ExportRun(FakeSource(beats), query, files).run()
        val weeks = result.text("aggregates").trimEnd().lines().drop(1).map { it.split(",")[5].toLong() }
        assertEquals(listOf(at("2026-12-07")), weeks)
        val manifest = result.manifest()
        assertEquals("submission", manifest.getValue("submissionID").jsonPrimitive.content)
        val answered = manifest.getValue("dataRequest").jsonObject
        assertEquals(1, answered.getValue("metrics").jsonArray.size)
        assertEquals("Sam", answered.getValue("requester").jsonPrimitive.content)
    }

    @Test
    fun theRangeCountsWhereARecordStarts() = runTest {
        val start = at("2026-12-01")
        val end = at("2026-12-03")
        val source = FakeSource(
            listOf(
                record("before", STEPS, start - HOUR, start + HOUR, number("count", 1.0, start - HOUR, start + HOUR)),
                record("first", STEPS, start, start + HOUR, number("count", 2.0, start, start + HOUR)),
                record("last", STEPS, end - 1, end + HOUR, number("count", 3.0, end - 1, end + HOUR)),
                record("after", STEPS, end, end + HOUR, number("count", 4.0, end, end + HOUR)),
            ),
        )
        val result = export(source, ExportSelection(setOf(STEPS)), start = start, end = end)
        assertEquals(listOf("first", "last"), result.text("samples").trim().lines().drop(1).map { it.split(",")[2] })
    }

    @Test
    fun optionsChangeDatesNamesAndColumns() = runTest {
        val t = at("2026-12-01", 8, 5) + 9_007
        val source = FakeSource(listOf(record("h", HEART, t, t, number("beatsPerMinute", 61.0, t), device = "SM-R930")))
        val selection = ExportSelection(setOf(HEART))
        val readable = CsvOptions(dates = CsvDates.DATE_TIME, readableNames = true, recordIDs = false, sourceDetails = true, metadata = true)
        assertEquals(
            "type,unit,start,end,value,label,source,sourceBundleID,device,deviceType,method,metadata\n" +
                "Heart rate,count/min,2026-12-01 08:05:09,2026-12-01 08:05:09,61,,\"Watch, Inc\",com.watch,Samsung SM-R930," +
                "watch,unknown,\"{\"\"startOffset\"\":3600,\"\"modified\"\":$t}\"\n",
            export(source, selection, csv = readable).text("samples"),
        )
        File(folder.root, "one").deleteRecursively()
        val iso = export(source, selection, csv = CsvOptions(dates = CsvDates.ISO_8601)).text("samples")
        assertTrue(iso, "2026-12-01T08:05:09.007+01:00" in iso)
    }

    @Test
    fun aWorkoutGetsItsNumbersFromItsOwnApp() = runTest {
        val start = at("2026-12-05", 18)
        val end = start + HOUR
        val source = FakeSource(
            listOf(
                run("w", start, end),
                record("d1", DISTANCE, start, end, number("distance", 9_000.0, start, end)),
                // More, but from the phone in the pocket.
                record("d2", DISTANCE, start, end, number("distance", 9_500.0, start, end), app = "com.phone"),
                // The steps of an afternoon are not the workout's.
                record("d3", DISTANCE, start - 2 * HOUR, end, number("distance", 20_000.0, start - 2 * HOUR, end)),
                record("e", ENERGY, start, end, number("energy", 640.5, start, end), app = "com.phone"),
                heart("h0", 80.0, start - MINUTE), heart("h1", 150.0, start + MINUTE), heart("h2", 160.0, start + 2 * MINUTE),
                heart("h3", 90.0, end + MINUTE),
            ),
        )
        source.routes["w"] = RouteAnswer.Available(
            WorkoutRoute("w", listOf(RoutePoint(start, 45.4642, 9.19, 120.5, 4.0), RoutePoint(start + 1_000, 45.4643, 9.1901))),
        )
        val result = export(source, ExportSelection(setOf(WORKOUT), routes = true, workoutDetails = true))
        assertEquals(
            "uuid,activityType,start,end,durationS,distanceM,energyKcal,hasRoute,availableMetrics\n" +
                "w,running,$start,$end,3600,9000,640.5,true,heart_rate\n",
            result.text("workouts"),
        )
        assertEquals(
            "workoutUUID,type,unit,t,value\n" +
                "w,heart_rate,count/min,${start + MINUTE},150\nw,heart_rate,count/min,${start + 2 * MINUTE},160\n",
            result.text("workout_series"),
        )
        assertEquals(
            "workoutUUID,t,lat,lon,alt,hAcc,vAcc,speed,course\n" +
                "w,$start,45.4642,9.19,120.5,4,,,\nw,${start + 1_000},45.4643,9.1901,,,,,\n",
            result.text("workout_routes"),
        )
        // Speed, power and cadence were not allowed: the workouts are there, and this is said.
        assertEquals(setOf(ExportIssue.Kind.WORKOUTS_WITHOUT), result.warnings.map { it.kind }.toSet())
        assertTrue(result.isComplete)
    }

    @Test
    fun aMapThatWasNotAllowedIsReported() = runTest {
        val t = at("2026-12-05", 18)
        val source = FakeSource(listOf(run("a", t, t + HOUR), run("b", t + DAY, t + DAY + HOUR)))
        source.routes["a"] = RouteAnswer.NeedsConsent
        val result = export(source, ExportSelection(setOf(WORKOUT), routes = true))
        assertEquals(listOf(ExportIssue(ExportIssue.Kind.MAPS_NOT_ALLOWED, WORKOUT, 1)), result.warnings)
    }

    @Test
    fun thousandsOfWorkoutsNeedFewReads() = runTest {
        val first = at("2016-01-01")
        val runs = (0 until 3_000).map { run("w$it", first + it * DAY, first + it * DAY + HOUR) }
        val distances = runs.map { record("d${it.id}", DISTANCE, it.start, it.end, number("distance", 5_000.0, it.start, it.end)) }
        val source = FakeSource(runs + distances)
        val result = export(source, ExportSelection(setOf(WORKOUT)))
        assertEquals(3_000, result.text("workouts").lines().count { ",5000," in it })
        assertTrue("${source.pages} reads", source.pages < 400)
    }

    @Test
    fun averagesFollowTheServersRule() = runTest {
        val day = at("2026-12-01")
        val source = FakeSource(
            // A workout's dense minutes count as much as five quiet ones.
            (0 until 10).map { heart("dense$it", 160.0, day + 10 * HOUR + it * 1_000) } +
                heart("quiet", 60.0, day + 12 * HOUR) +
                // Another app with fewer readings is left out of the average.
                heart("other", 300.0, day + 13 * HOUR, app = "com.other") +
                heart("today", 70.0, at("2026-12-20", 1)),
        )
        val series = listOf(AggregateFunction.AVERAGE, AggregateFunction.MIN, AggregateFunction.MAX, AggregateFunction.LATEST)
            .map { AggregateSeries(HEART, "beatsPerMinute", it) }.toSet()
        val result = export(source, ExportSelection(aggregates = series), start = day - DAY)
        val rows = result.text("aggregates").trim().lines()
        assertEquals("type,func,intervalValue,intervalUnit,deviceFilter,bucketStart,bucketEnd,value,unit", rows[0])
        val firstDay = rows.filter { ",$day," in it }.associate { it.split(",").let { c -> c[1] to c[7] } }
        assertEquals(mapOf("average" to "110", "min" to "60", "max" to "160", "mostRecent" to "300"), firstDay)
        // From the first day with data up to yesterday, empty days included, today left out.
        assertEquals(19, rows.count { ",average," in it })
        assertTrue(rows.any { it == "heart_rate,average,1,day,all,${at("2026-12-02")},${at("2026-12-03")},,count/min" })
        assertFalse(rows.any { ",${at("2026-12-20")}," in it.substringBeforeLast(",").substringBeforeLast(",") && ",${at("2026-12-20")},${at("2026-12-21")}" in it })
    }

    @Test
    fun allCaloriesAreWhatWasRecorded() = runTest {
        val day = at("2026-12-01")
        fun burned(id: String, hour: Int, energy: Double, app: String) =
            record(id, BURNED, day + hour * HOUR, day + (hour + 1) * HOUR, number("energy", energy, day + hour * HOUR), app = app)
        val source = FakeSource(
            listOf(burned("a", 9, 100.0, "watch"), burned("b", 10, 150.0, "watch"), burned("c", 9, 240.0, "phone")),
        )
        source.sums[AggregateUnit.DAY to day] = 1_900.0
        val result = export(source, ExportSelection(aggregates = setOf(AggregateSeries(BURNED, "energy", AggregateFunction.SUM))))
        val rows = result.text("aggregates").trim().lines()
        assertTrue("$rows", rows.any { ",sum,1,day,all,$day,${day + DAY},250," in it })
        // A day without a record stays empty.
        assertTrue("$rows", rows.any { ",${day + DAY},${day + 2 * DAY},," in it })
    }

    @Test
    fun sumsAreAndroidsOwn() = runTest {
        val source = FakeSource(listOf(record("s", STEPS, at("2026-10-24", 9), at("2026-10-24", 10), number("count", 10.0, 0))))
        source.sums[AggregateUnit.DAY to at("2026-10-24")] = 8_421.0
        source.sums[AggregateUnit.DAY to at("2026-10-25")] = 1_000.0
        source.sums[AggregateUnit.WEEK to at("2026-10-19")] = 9_421.0
        val result = export(
            source,
            ExportSelection(
                aggregates = setOf(
                    AggregateSeries(STEPS, "count", AggregateFunction.SUM),
                    AggregateSeries(STEPS, "count", AggregateFunction.SUM, AggregateUnit.WEEK),
                ),
            ),
        )
        val rows = result.text("aggregates").trim().lines()
        assertTrue(rows.contains("steps,sum,1,day,all,${at("2026-10-24")},${at("2026-10-25")},8421,count"))
        // Clocks go back: this day has 25 hours.
        assertEquals(25 * HOUR, at("2026-10-26") - at("2026-10-25"))
        assertTrue(rows.contains("steps,sum,1,day,all,${at("2026-10-25")},${at("2026-10-26")},1000,count"))
        assertTrue(rows.contains("steps,sum,1,week,all,${at("2026-10-19")},${at("2026-10-26")},9421,count"))
    }

    @Test
    fun aDailySummaryHasAColumnPerSeries() = runTest {
        val day = at("2026-12-17")
        val source = FakeSource(listOf(heart("a", 60.0, day + HOUR), heart("b", 64.0, day + 2 * DAY)))
        val result = export(
            source,
            ExportSelection(
                aggregates = setOf(
                    AggregateSeries(HEART, "beatsPerMinute", AggregateFunction.AVERAGE),
                    AggregateSeries(HEART, "beatsPerMinute", AggregateFunction.MAX),
                ),
            ),
            csv = CsvOptions(layout = CsvLayout.DAILY_SUMMARY, readableNames = true, dates = CsvDates.DATE_TIME),
        )
        assertEquals(
            """
            date,timeZone,bucketStart,bucketEnd,Heart rate average (count/min),Heart rate max (count/min)
            2026-12-17,Europe/Rome,2026-12-17 00:00:00,2026-12-18 00:00:00,60,60
            2026-12-18,Europe/Rome,2026-12-18 00:00:00,2026-12-19 00:00:00,,
            2026-12-19,Europe/Rome,2026-12-19 00:00:00,2026-12-20 00:00:00,64,64

            """.trimIndent(),
            result.text("daily-summary"),
        )
    }

    @Test
    fun otherLayoutsKeepEveryRow() = runTest {
        val t = at("2026-12-01", 8)
        val source = FakeSource(
            (0 until 25).map { heart("h$it", 60.0 + it, t + it * MINUTE) } + run("w", t, t + HOUR) +
                record("k", WEIGHT, t, t, number("weight", 71.25, t)),
        )
        val selection = ExportSelection(setOf(HEART, WEIGHT, WORKOUT), setOf(AggregateSeries(WEIGHT, "weight", AggregateFunction.LATEST)))
        val byType = export(source, selection, csv = CsvOptions(layout = CsvLayout.DATA_TYPES, rowsPerFile = 10))
        assertEquals(
            listOf("heart_rate-part-0001", "heart_rate-part-0002", "heart_rate-part-0003", "weight-part-0001", "weight-part-0002", "workout-part-0001"),
            byType.files.dropLast(1).map { it.name.substringAfter("-type-").removeSuffix(".csv") }.sorted(),
        )
        val weights = byType.text("type-weight-part-0001").lines()
        assertEquals("dataset,type,unit,uuid,start,end,value,label,source,func,intervalValue,intervalUnit,deviceFilter,bucketStart,bucketEnd,workoutUUID,t", weights[0])
        File(folder.root, "one").deleteRecursively()
        val one = export(source, selection, csv = CsvOptions(layout = CsvLayout.COMBINED))
        val rows = one.text("records").trim().lines()
        assertEquals(1 + 25 + 1 + 1 + 19, rows.size)
        assertEquals(1, rows.map { it.split(",").size }.filterIndexed { i, _ -> "Watch" !in rows[i] }.toSet().size)
        assertEquals(47L - 1, one.manifest()["files"]!!.jsonArray[0].jsonObject["rows"]!!.jsonPrimitive.long)
    }

    @Test
    fun jsonIsWhatAServerWouldGet() = runTest {
        val t = at("2026-12-01", 8)
        val source = FakeSource(
            listOf(run("w", t, t + HOUR), heart("in", 150.0, t + MINUTE), heart("out", 60.0, t - DAY), record("f", FAT, t, t, number("percentage", 21.5, t))),
        )
        val selection = ExportSelection(setOf(WORKOUT, FAT), setOf(AggregateSeries(FAT, "percentage", AggregateFunction.AVERAGE)), workoutDetails = true)
        val lines = export(source, selection, ExportFormat.JSONL).files[0].readLines().map { Json.parseToJsonElement(it).jsonObject }
        File(folder.root, "one").deleteRecursively()
        val array = Json.parseToJsonElement(export(source, selection, ExportFormat.JSON).files[0].readText()) as JsonArray
        assertEquals(lines.map { it.keys }, array.map { it.jsonObject.keys })
        assertEquals(setOf("w", "f", "in"), lines.mapNotNull { it["record"]?.jsonObject?.get("id")?.jsonPrimitive?.content }.toSet())
        // Every header says how many lines of each kind follow it.
        var left = 0
        for (line in lines) {
            if ("recordsVersion" in line) {
                assertEquals(0, left)
                left = listOf("recordCount", "routeCount", "aggregateCount").sumOf { line[it]?.jsonPrimitive?.int ?: 0 }
            } else {
                left--
            }
        }
        assertEquals(0, left)
        val aggregate = lines.first { "aggregate" in it }["aggregate"]!!.jsonObject
        assertEquals("0.215", aggregate["value"]!!.jsonPrimitive.content)
    }

    @Test
    fun aTypeThatFailsLeavesTheOthers() = runTest {
        val t = at("2026-12-01", 8)
        val source = FakeSource(listOf(heart("h", 60.0, t), record("k", WEIGHT, t, t, number("weight", 70.0, t))))
        source.beforePage = { type, _ -> if (type == HEART) error("broken") }
        source.access = source.access.copy(types = source.access.types - FAT)
        val result = export(source, ExportSelection(setOf(HEART, WEIGHT, FAT)))
        assertFalse(result.isComplete)
        assertEquals(
            setOf(ExportIssue.Kind.NOT_READ to HEART, ExportIssue.Kind.NO_ACCESS to FAT),
            result.failures.map { it.kind to it.type }.toSet(),
        )
        assertFalse(result.manifest()["complete"]!!.jsonPrimitive.boolean)
        assertEquals(2, result.manifest()["failures"]!!.jsonArray.size)
    }

    @Test
    fun withoutOlderHistoryTheExportSaysSo() = runTest {
        val source = FakeSource(listOf(heart("h", 60.0, now - DAY)))
        source.access = source.access.copy(history = false)
        val whole = export(source, ExportSelection(setOf(HEART)))
        assertEquals(now - 30 * DAY, whole.onlySince)
        assertFalse(whole.isComplete)
        File(folder.root, "one").deleteRecursively()
        assertNull(export(source, ExportSelection(setOf(HEART)), start = now - 29 * DAY).onlySince)
    }

    @Test
    fun itWaitsWhenHealthConnectAsksTo() = runTest {
        val source = FakeSource((0 until 1_000).map { heart("h$it", 60.0, now - DAY + it) })
        source.beforePage = { _, page -> if (page in 1..3) throw SourceBusyException() }
        val phases = mutableListOf<ExportProgress.Phase>()
        val result = export(source, ExportSelection(setOf(HEART))) { phases += it.phase }
        assertEquals(1_000L, result.totalRows)
        assertEquals(3, phases.count { it == ExportProgress.Phase.WAITING })
    }

    @Test
    fun nothingIsLeftBehindWhenItEndsEarly() = runTest {
        val directory = File(folder.root, "one")
        val source = FakeSource((0 until 1_000).map { heart("h$it", 60.0, now - DAY + it) })
        source.beforePage = { _, page -> if (page == 1) throw CancellationException() }
        try {
            export(source, ExportSelection(setOf(HEART)))
            fail()
        } catch (_: CancellationException) {
        }
        assertFalse(directory.exists())
        try {
            export(FakeSource(emptyList()), ExportSelection(setOf(HEART)))
            fail()
        } catch (_: ExportException.NothingFound) {
        }
        assertFalse(directory.exists())
    }

    @Test
    fun aZipHoldsTheSameFiles() = runTest {
        val source = FakeSource(listOf(heart("h", 60.0, now - DAY)))
        val result = export(source, ExportSelection(setOf(HEART)), zipped = true)
        val zip = result.files.single()
        assertEquals("puls-export-20261220-150000.zip", zip.name)
        ZipFile(zip).use { opened ->
            assertEquals(
                listOf("samples.csv", "manifest.json").map { "puls-export-20261220-150000/puls-export-20261220-150000-$it" },
                opened.entries().toList().map { it.name },
            )
        }
        assertEquals(listOf(zip), zip.parentFile.listFiles()!!.toList())
    }

    /** Ten years of a watch: two million heart rates, made as they are read. */
    @Test
    fun aLargeHistoryIsNeverWholeInMemory() = runTest {
        val perRecord = 60
        val count = 2_000_000 / perRecord
        val first = now - count * HOUR - HOUR
        val source = object : ExportSource {
            override suspend fun access() = HealthAccess(setOf(HEART), background = false, history = true)
            override suspend fun route(recordID: String) = RouteAnswer.None
            override suspend fun sums(type: String, field: String, unit: AggregateUnit, start: Long, end: Long) = emptyMap<Long, Double>()
            override suspend fun page(type: String, start: Long?, end: Long, pageToken: String?, pageSize: Int): HistoryPage {
                val from = pageToken?.toInt() ?: 0
                val to = minOf(from + pageSize, count)
                val records = (from until to).map { n ->
                    val t = first + n * HOUR
                    SourceRecord(record("$n", HEART, t, t + HOUR, *Array(perRecord) { number("beatsPerMinute", 50.0 + (n + it) % 90, t + it * MINUTE) }))
                }
                return HistoryPage(records, if (to < count) "$to" else null)
            }
        }
        val series = setOf(
            AggregateSeries(HEART, "beatsPerMinute", AggregateFunction.AVERAGE),
            AggregateSeries(HEART, "beatsPerMinute", AggregateFunction.AVERAGE, AggregateUnit.HOUR),
        )
        val result = export(source, ExportSelection(setOf(HEART), series), zipped = true)
        assertEquals(count * perRecord.toLong(), result.rows[ExportDataset.SAMPLES])
        println("2 million readings: ${result.unzippedBytes / 1_000_000} MB, zipped ${result.bytes / 1_000_000} MB, ${result.duration} ms")
    }

    @Test
    fun weeksBeginOnMondayAndMonthsOnTheFirst() {
        val time = at("2026-12-20", 15)
        assertEquals(at("2026-12-14"), BucketGrid(AggregateUnit.WEEK, zone).floor(time))
        assertEquals(at("2026-12-01"), BucketGrid(AggregateUnit.MONTH, zone).floor(time))
        assertEquals(at("2027-01-01"), BucketGrid(AggregateUnit.MONTH, zone).next(at("2026-12-01")))
        assertEquals(Instant.parse("2026-12-20T14:00:00Z").toEpochMilli(), BucketGrid(AggregateUnit.HOUR, zone).floor(time + 1))
    }
}
