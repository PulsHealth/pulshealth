package com.pulshealth.core.member

import com.pulshealth.core.Choice
import com.pulshealth.core.HealthRecord
import com.pulshealth.core.RecordType
import com.pulshealth.core.Upload
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.member.MemberClient.Change
import java.time.Instant
import java.time.ZoneId
import java.util.UUID
import kotlinx.serialization.Serializable

/** An invitation the person said yes to, until it is answered: the server takes the same [id] for the same person. */
@Serializable
data class Application(
    val id: String = UUID.randomUUID().toString(),
    val host: String,
    val code: String,
    val invitation: Invitation,
    /** A name, or the code the business gave this person. */
    val knownAs: String,
    val email: String?,
    /** The [Item.key] of everything left on. */
    val selection: List<String>,
)

/**
 * Everything this phone keeps about one connection to a business, except its
 * tokens, which are stored encrypted, and how far each type has come, which is
 * where a server's is. No reading is in it.
 */
@Serializable
data class Membership(
    val id: String,
    val host: String,
    /** The invitation's, so that opening the same link again leads here. */
    val code: String,
    val invitation: Invitation,
    /** The name or code the business knows this person by. */
    val knownAs: String,
    val email: String?,
    val joinedAt: Long,
    val connection: Connection,
    val phase: Phase = Phase.ACTIVE,
    /** Since when the person has it paused. */
    val pausedAt: Long? = null,
    /** Pauses the person chose not to send. */
    val skipped: List<Pause> = emptyList(),
    /** What the person did here and PulsHealth has not been told yet. */
    val change: Change? = null,
    /** The items left on, when PulsHealth has not been told that one is off. */
    val untoldSelection: List<String>? = null,
    /** When the business's server last confirmed something, by item. */
    val sent: Map<String, Long> = emptyMap(),
    /** `unauthorized`, `unreachable` or `error`: why the business's server took nothing the last time. */
    val serverError: String? = null,
    val lastCheckIn: Long? = null,
    /** Confirmed by the business's server since the last check-in that was answered, by item. */
    val counts: Map<String, Count> = emptyMap(),
    /** From when to when values were counted, by item: they are sent again whenever they change. */
    val valuesCounted: Map<String, Pause> = emptyMap(),
    /** A check-in whose answer never came. It goes again before the next one. */
    val outbox: CheckIn? = null,
) {
    enum class Phase {
        ACTIVE,
        /** The business has no plan any more. It goes on. */
        PLAN_ENDED,
        /** The one copy was sent, the end date passed, or the business closed it. */
        ENDED,
        LEFT,
    }

    @Serializable
    data class Pause(val start: Long, val end: Long)

    @Serializable
    data class Count(val records: Int = 0, val bytes: Long = 0)

    constructor(application: Application, connection: Connection, now: Long) : this(
        application.id, application.host, application.code, application.invitation, application.knownAs, application.email,
        joinedAt = now, connection = connection.withoutToken(),
    )

    val business get() = invitation.business.name
    val isOver get() = phase == Phase.ENDED || phase == Phase.LEFT
    val isPausedByPerson get() = pausedAt != null || connection.pausedBy == "person"
    val isPausedByBusiness get() = !isOver && connection.pausedBy == "business"
    val isWaiting get() = !isOver && connection.waiting
    val lastSent get() = sent.values.maxOrNull()

    /** The items the person shares, or could. */
    val items get() = invitation.collection.items.filter { it.key in connection.agreed }

    fun isOn(item: Item) = item.key in connection.selection

    /**
     * What the business needs stays on while it is there to need it. An item
     * left off when joining was not agreed to, so that takes a new invitation.
     */
    fun canSwitch(item: Item) = !isOver && item.key in connection.agreed && (item.optional || phase == Phase.PLAN_ENDED)

    /** Whether anything may leave this phone for the business now. What the person stopped here counts at once. */
    fun isSending(now: Long): Boolean {
        if (change != null || pausedAt != null) return false
        // A day longer, for what was recorded just before the end.
        if (connection.endsAt != null && now >= connection.endsAt + DAY) return false
        return phase == Phase.PLAN_ENDED || (phase == Phase.ACTIVE && connection.sending && !connection.waiting)
    }

    private val on get() = invitation.collection.items.filter(::isOn)

    /** The types that go as they were recorded, each with the items it is sent for. */
    val recorded: Map<RecordType, List<Item>> by lazy {
        RecordType.entries.associateWith { type -> on.filter { !it.isValue && !it.isRoutes && it.source(listOf(type)) != null } }
            .filterValues { it.isNotEmpty() }
    }

    val values: Map<AggregateSeries, Item> by lazy {
        buildMap {
            for (item in on.filter { it.isValue }) {
                for (type in RecordType.entries) item.series(type).forEach { putIfAbsent(it, item) }
            }
        }
    }

    /** Everything to ask access for. */
    val types: Set<RecordType> get() = recorded.keys + values.keys.mapNotNull { RecordType.named(it.type) }

    private val routes get() = on.any { it.isRoutes } && RecordType.WORKOUT in recorded

    /** The last moment to read, excluded. One copy ends where it began. */
    private val until get() = if (invitation.isOnce) joinedAt else connection.endsAt ?: Long.MAX_VALUE

    fun choice(now: Long): Choice =
        if (!isSending(now)) Choice(emptySet())
        else Choice(recorded.keys.mapTo(LinkedHashSet()) { it.wire }, routes, connection.historyStart, values.keys, countsFromStart = true)

    /** Only what was agreed to: nothing else of a record that holds more, no map without its switch, no skipped pause. */
    internal fun trimmed(upload: Upload, zone: ZoneId): Upload {
        fun isLeftOut(time: Long) = time >= until || skipped.any { time >= it.start && time < it.end }
        return upload.copy(
            records = upload.records.filterNot { isLeftOut(it.start) }.mapNotNull(::trimmed),
            routes = upload.routes.filter { routes && !isLeftOut(it.points.first().time) },
            totals = upload.totals.filter { total ->
                val start = total.date.atStartOfDay(zone).toInstant().toEpochMilli()
                val end = total.date.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()
                // A day that was partly paused holds the paused part too.
                RecordType.named(total.type) in recorded && start < until && skipped.none { it.start < end && start < it.end }
            },
            aggregates = upload.aggregates.filter { value ->
                value.series in values && value.end <= until && skipped.none { it.start < value.end && value.start < it.end }
            },
            profile = null,
        )
    }

    private fun trimmed(record: HealthRecord): HealthRecord? {
        val type = RecordType.named(record.type) ?: return null
        val items = recorded[type] ?: return null
        // The app that made a record gives it this ID, which is the same for every business.
        val plain = record.copy(clientID = null, clientVersion = null)
        val left = type.fields.filterNot { field -> field.metric.apple.isEmpty() || items.any { it.holds(field) } }
        if (left.isEmpty() || record.readings.isEmpty()) return plain
        val names = left.map { it.name }
        return plain.copy(readings = record.readings.filterNot { it.field in names }).takeIf { it.readings.isNotEmpty() }
    }

    /** After the business's server confirmed [upload], which took [bytes]. */
    internal fun counted(upload: Upload, bytes: Long, now: Long): Membership {
        val new = mutableMapOf<String, Int>()
        val items = mutableSetOf<String>()
        for (record in upload.records) for (item in recorded[RecordType.named(record.type)].orEmpty()) {
            val fields = RecordType.named(record.type)!!.fields.filter(item::holds).map { it.name }
            if (fields.isNotEmpty() && record.readings.isNotEmpty() && record.readings.none { it.field in fields }) continue
            new.merge(item.key, 1, Int::plus)
        }
        if (upload.routes.isNotEmpty()) new[Item.ROUTES] = upload.routes.size
        // The last values go out again and again as they settle. Each counts once.
        val counted = valuesCounted.toMutableMap()
        for ((item, sent) in upload.aggregates.filter { it.value != null }.groupBy { values.getValue(it.series).key }) {
            items += item
            val before = counted[item]
            val more = sent.filter { before == null || it.start < before.start || it.end > before.end }
            if (more.isNotEmpty()) new.merge(item, more.size, Int::plus)
            counted[item] = Pause(
                minOf(sent.minOf { it.start }, before?.start ?: Long.MAX_VALUE), maxOf(sent.maxOf { it.end }, before?.end ?: Long.MIN_VALUE),
            )
        }
        items += new.keys
        if (items.isEmpty()) return this
        val share = bytes / items.size
        return copy(
            sent = sent + items.associateWith { now },
            valuesCounted = counted,
            counts = counts + items.associateWith { key ->
                val before = counts[key] ?: Count()
                Count(before.records + (new[key] ?: 0), before.bytes + share)
            },
        )
    }

    /** The first moment of the day the person joined. */
    fun joined(zone: ZoneId) = Instant.ofEpochMilli(joinedAt).atZone(zone).toLocalDate()

}

private const val DAY = 86_400_000L

internal fun Connection.withoutToken() = copy(server = server.copy(token = ""))
