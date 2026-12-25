package com.pulshealth.core.sharing

import com.pulshealth.core.Account
import com.pulshealth.core.Asked
import com.pulshealth.core.Field
import com.pulshealth.core.RecordType
import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.series
import java.net.URI
import java.util.UUID
import kotlinx.serialization.Serializable

/**
 * An invitation to a request that the PulsHealth server collects
 * (`docs/collection-requests.md`):
 *
 * ```
 * https://app.pulshealth.com/collect/<id>#<invite>
 * puls://collection?id=<id>&invite=<invite>
 * ```
 *
 * It never names a server, so only the app's own is ever asked.
 */
data class SharedLink(val id: String, val invite: String?) {
    class Invalid : Exception("not a request link")

    companion object {
        private val secret = Regex("[A-Za-z0-9_-]{43}")

        /** Whether [text] is meant to be one, complete or not. */
        fun isOne(text: String) = try {
            parse(text) != null
        } catch (_: Invalid) {
            true
        }

        /** Null when [text] is something else. */
        fun parse(text: String): SharedLink? {
            val uri = runCatching { URI(text.trim()) }.getOrNull() ?: return null
            val host = uri.host?.lowercase() ?: return null
            val (id, invite) = when (uri.scheme?.lowercase()) {
                "https" -> {
                    if (host != "app.pulshealth.com" || !uri.path.startsWith("/collect/")) return null
                    if (uri.port >= 0 || uri.userInfo != null || uri.rawQuery != null) throw Invalid()
                    uri.path.removePrefix("/collect/").removeSuffix("/") to uri.rawFragment
                }
                "puls" -> {
                    if (host != "collection") return null
                    val items = uri.rawQuery.orEmpty().split('&').groupBy({ it.substringBefore('=') }, { it.substringAfter('=', "") })
                    if (items.keys.any { it != "id" && it != "invite" } || items.values.any { it.size > 1 }) throw Invalid()
                    items["id"]?.single().orEmpty() to items["invite"]?.single()
                }
                else -> return null
            }
            val uuid = runCatching { UUID.fromString(id) }.getOrNull()?.toString()
            if (uuid != id.lowercase() || (invite != null && !secret.matches(invite))) throw Invalid()
            return SharedLink(uuid, invite)
        }
    }
}

/** One thing a request asks for, in Apple's words, which is all the PulsHealth server knows. */
@Serializable
data class SharedMetric(
    val type: String,
    /** `raw` for every record, or how a period becomes one value. */
    val function: String,
    val required: Boolean,
    val unit: String? = null,
    /** Left out for a day. */
    val interval: String? = null,
    /** Left out for all devices. Android has neither an iPhone's nor an Apple Watch's. */
    val devices: String? = null,
) {
    val key get() = listOfNotNull(type, function, interval, devices).joinToString(":")
    val isValue get() = function != "raw"

    /**
     * What of Android's it is the same as. Null where Android only has something
     * near it, such as all distance for walking: the server would file it under
     * the wrong name.
     */
    fun source(offered: Iterable<RecordType>): RecordType? =
        if (devices != null) null else offered.find { type -> type.fields.any(::holds) && (!isValue || series(type).isNotEmpty()) }

    /** What this phone works out for it. Nothing for a value Android's apps don't count, such as the time covered. */
    fun series(): List<AggregateSeries> = source(RecordType.entries)?.let(::series).orEmpty()

    private fun series(type: RecordType): List<AggregateSeries> {
        val function = AggregateFunction.entries.find { it.wire == function } ?: return emptyList()
        val unit = AggregateUnit.entries.find { it.wire == (interval ?: "day") } ?: return emptyList()
        return Asked(this.type, function, unit).series(type).filter { series -> type.fields.any { it.name == series.field && holds(it) } }
    }

    fun holds(field: Field) = !field.metric.related && type in field.metric.apple && field.metric.unit == unit
}

/** What someone asks for. It can't change once it is made. */
@Serializable
data class SharedRequest(
    val id: String,
    val title: String,
    val organizer: String,
    /** `general`, `group` or `study`. */
    val kind: String,
    val purpose: String,
    val contact: String,
    val consentText: String,
    /** `once` or `ongoing`. */
    val mode: String,
    val historyDays: Int,
    val durationDays: Int,
    val retentionDays: Int,
    val metrics: List<SharedMetric>,
    val version: Int,
    val status: String = "open",
    /** Requests from before there were dates count days from when someone joins. */
    val startAt: Long? = null,
    val endAt: Long? = null,
) {
    val isOnce get() = mode == "once"
    val hasNoEnd get() = endAt == Account.NO_END
    val keepsForever get() = retentionDays == Account.NO_RETENTION

    /** Null where the app that made it wrote that nothing was given. */
    val name get() = organizer.takeIf { it != "No name given" }
    val message get() = purpose.takeIf { it != NOT_GIVEN }
    val answersTo get() = contact.takeIf { it != NOT_GIVEN }

    /** A title of its own, unlike the ones the apps write. */
    val ownTitle get() = title.takeIf { it != "Request for health data" && !it.contains(organizer, ignoreCase = true) }
}

private const val NOT_GIVEN = "Not given"

/** One person's yes to a request, as the server keeps it. */
@Serializable
data class Enrollment(
    val id: String,
    val request: SharedRequest,
    /** `active`, `paused`, `stopped` or `complete`. */
    val status: String,
    val metrics: List<SharedMetric>,
    val start: Long,
    val end: Long,
    /** Counts the credentials given out: only the newest one works. */
    val generation: Int,
    val lastReceived: Double? = null,
    /** `requested` or `confirmed`. */
    val deletionStatus: String? = null,
) {
    val isOver get() = status == "stopped" || status == "complete"
}
