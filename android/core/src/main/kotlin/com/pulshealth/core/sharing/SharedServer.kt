package com.pulshealth.core.sharing

import com.pulshealth.core.AggregateValue
import com.pulshealth.core.HealthRecord
import com.pulshealth.core.JsonServer
import com.pulshealth.core.Metric
import com.pulshealth.core.ReadingValue
import com.pulshealth.core.RecordType
import com.pulshealth.core.RecordsServer
import com.pulshealth.core.ServerException
import com.pulshealth.core.Upload
import com.pulshealth.core.UploadAnswer
import com.pulshealth.core.export.convert
import java.security.MessageDigest
import java.util.UUID
import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/**
 * Which records were sent for one request, and in how many rows. The server
 * keeps a row under its first value and knows nothing of records, so a changed
 * or deleted one has to be taken out row by row. No reading is in it.
 */
interface SentRows {
    data class Entry(
        val id: String,
        val type: String,
        val start: Long,
        /** When the record that was sent had last changed. Null until the server confirmed it. */
        val modified: Long?,
        val rows: Int,
    )

    suspend fun get(ids: Collection<String>): Map<String, Entry>
    suspend fun put(entries: List<Entry>)
    suspend fun remove(ids: Collection<String>)
    suspend fun ids(type: String, from: Long, until: Long): Set<String>
}

/** Hands one body to the PulsHealth server under a request's own credential. */
fun interface SharedPost {
    suspend fun post(body: String): Reply

    /** The receipt: null where the server gave none. */
    data class Reply(val status: Int, val batchID: String?, val digest: String?)

    companion object {
        fun http(site: String, token: String): SharedPost {
            val server = JsonServer(site)
            return SharedPost { body ->
                val answer = server.ask("POST", "api/sharing", token, body)
                fun text(name: String) = (answer.json[name] as? JsonPrimitive)?.contentOrNull
                Reply(answer.status, text("batchID"), text("digest"))
            }
        }
    }
}

/**
 * The PulsHealth server's collection of a request, for a [com.pulshealth.core.SyncEngine].
 * It takes only single values under Apple's names, each with its time: nothing
 * about the app, the phone or anything else a record says leaves through here.
 */
class SharedServer(private val sent: SentRows, private val server: SharedPost, private val enrollment: () -> Enrollment) : RecordsServer {

    override suspend fun requireRecords() = setOf(RecordsServer.AGGREGATES)

    override suspend fun send(upload: Upload, reason: String): UploadAnswer {
        val before = sent.get(upload.records.map { it.id } + upload.deletions)
        // One already there as it is now needs nothing.
        val records = upload.records.filter { it.modified == null || before[it.id]?.modified != it.modified }
        val rows = records.associateWith(::rows)

        val stale = records.mapNotNull { before[it.id] } + upload.deletions.mapNotNull(before::get)
        for (keys in stale.flatMap { entry -> List(entry.rows) { key(entry.id, it) } }.chunked(MOST)) post(Body(deletions = keys))
        sent.remove(stale.map { it.id })

        val new = rows.filterValues { it.isNotEmpty() }
        fun entry(record: HealthRecord, modified: Long?) =
            SentRows.Entry(record.id, record.type, record.start, modified, new.getValue(record).size)
        // Written down first: if the answer is lost, these rows may be there.
        sent.put(new.keys.map { entry(it, null) })
        for (some in new.values.flatten().chunked(MOST)) post(Body(records = some))
        sent.put(new.keys.map { entry(it, it.modified) })
        // One value has one key, and the newest stays.
        for (some in upload.aggregates.flatMap(::rows).chunked(MOST)) post(Body(records = some))
        return UploadAnswer(added = new.size, deleted = upload.deletions.size)
    }

    override suspend fun recordIDs(type: String, from: Long, until: Long) = sent.ids(type, from, until)

    private fun rows(record: HealthRecord): List<Row> {
        val type = RecordType.named(record.type) ?: return emptyList()
        val enrollment = enrollment()
        fun row(metric: SharedMetric, start: Long, end: Long, value: Double?, category: Int?) =
            if (start < enrollment.start || start >= enrollment.end || end > enrollment.end || end < start) null
            else Row("", metric.type, "raw", start, end, value, category, metric.unit)
        return enrollment.metrics.filterNot { it.isValue }.flatMap { metric ->
            val fields = type.fields.filter(metric::holds).associateBy { it.name }
            if (Metric.SLEEP_STAGE in fields.values.map { it.metric } && record.readings.isEmpty()) {
                // An app that knows no stages says only when someone slept.
                return@flatMap listOfNotNull(row(metric, record.start, record.end, null, ASLEEP))
            }
            record.readings.mapNotNull { reading ->
                val field = fields[reading.field] ?: return@mapNotNull null
                when (val value = reading.value) {
                    is ReadingValue.Number -> row(metric, reading.start, reading.end, field.convert(value.value), null)
                    is ReadingValue.State -> category(field.metric, value.name)?.let { row(metric, reading.start, reading.end, null, it) }
                }
            }
        }.mapIndexed { index, row -> row.copy(key = key(record.id, index)) }
    }

    private fun rows(value: AggregateValue): List<Row> {
        val enrollment = enrollment()
        if (value.start < enrollment.start || value.end > enrollment.end) return emptyList()
        return enrollment.metrics.filter { value.series in it.series() }.map {
            Row("${it.key}:${value.start}", it.type, it.function, value.start, value.end, value.value, null, it.unit, it.interval)
        }
    }

    /** Different for each request, so that nobody can tell from two that they are the same person's. */
    private fun key(record: String, index: Int): String {
        val hash = sha256("${enrollment().id}\n$record\n$index").take(32)
        return listOf(0..7, 8..11, 12..15, 16..19, 20..31).joinToString("-") { hash.substring(it) }
    }

    private suspend fun post(body: Body) {
        val text = json.encodeToString(Body.serializer(), body)
        val reply = server.post(text)
        when (reply.status) {
            200 -> if (reply.batchID != body.batchID || reply.digest != sha256(text)) throw failure(ServerException.Problem.NEEDS_UPDATE, reply)
            401 -> throw failure(ServerException.Problem.WRONG_TOKEN, reply)
            403 -> throw failure(ServerException.Problem.WRONG_USER, reply)
            400, 413 -> throw failure(ServerException.Problem.REFUSED, reply)
            404, 405 -> throw failure(ServerException.Problem.NEEDS_UPDATE, reply)
            else -> throw failure(ServerException.Problem.BUSY, reply)
        }
    }

    private fun failure(problem: ServerException.Problem, reply: SharedPost.Reply) = ServerException(problem, "${reply.status}")

    @Serializable
    private data class Body(
        val batchID: String = UUID.randomUUID().toString(),
        val records: List<Row> = emptyList(),
        val deletions: List<String> = emptyList(),
    )

    @OptIn(ExperimentalSerializationApi::class)
    @Serializable
    private data class Row(
        val key: String,
        val type: String,
        val function: String,
        val start: Long,
        val end: Long,
        val value: Double?,
        val category: Int?,
        val unit: String?,
        /** Left out for a day. */
        @EncodeDefault(EncodeDefault.Mode.NEVER) val interval: String? = null,
    )

    companion object {
        private const val MOST = 5_000
        private val json = Json { encodeDefaults = true }

        private fun sha256(text: String) =
            MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") { "%02x".format(it) }

        /** `HKCategoryValueSleepAnalysis.asleepUnspecified`. */
        private const val ASLEEP = 1

        /** Apple's number for one of Android's states, or null where Apple has none that means the same. */
        internal fun category(metric: Metric, state: String): Int? = when (metric) {
            Metric.SLEEP_STAGE -> mapOf("asleep" to ASLEEP, "awake" to 2, "awake_in_bed" to 2, "light" to 3, "deep" to 4, "rem" to 5)[state]
            Metric.MENSTRUATION_FLOW -> mapOf("unknown" to 1, "light" to 2, "medium" to 3, "heavy" to 4)[state]
            Metric.CERVICAL_MUCUS -> mapOf("dry" to 1, "sticky" to 2, "creamy" to 3, "watery" to 4, "egg_white" to 5)[state]
            Metric.OVULATION_TEST -> mapOf("negative" to 1, "positive" to 2, "inconclusive" to 3, "high" to 4)[state]
            // That it happened is all these say.
            Metric.MINDFULNESS, Metric.INTERMENSTRUAL_BLEEDING, Metric.SEXUAL_ACTIVITY -> 0
            else -> null
        }
    }
}
