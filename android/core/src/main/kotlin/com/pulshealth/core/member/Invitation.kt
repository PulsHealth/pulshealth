package com.pulshealth.core.member

import com.pulshealth.core.Asked
import com.pulshealth.core.Field
import com.pulshealth.core.RecordType
import com.pulshealth.core.WORKOUT_NAME
import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.holds
import com.pulshealth.core.series
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** What a business's invitation says, as the PulsHealth server gives it (`docs/business.md`). */
@Serializable
data class Invitation(
    val business: Business,
    val collection: Collection,
    /** `name`, or `code` when the business knows people by a code it gave them. */
    val known: String,
    val asksName: Boolean? = null,
    val asksEmail: Boolean? = null,
    /** The code, when the link already holds it. */
    val code: String? = null,
    val consentText: String? = null,
    val consentVersion: String,
) {
    @Serializable
    data class Business(val name: String, val verified: Boolean, val logoUrl: String? = null, val privacyUrl: String? = null) {
        /** On the PulsHealth server itself. */
        val logo get() = logoUrl?.takeIf { Regex("https://[a-z0-9.-]+\\.pulshealth\\.com/").matchesAt(it, 0) }
        val notice get() = privacyUrl?.takeIf { it.startsWith("https://", ignoreCase = true) }
    }

    @Serializable
    data class Collection(
        val title: String,
        val items: List<Item>,
        /** `ongoing` or `once`. */
        val cadence: String,
        /** Null asks for everything there is. */
        val historyStart: Long? = null,
        val endsAt: Long? = null,
        val ethicsRef: String? = null,
        /** The host the data goes to. */
        val server: String,
    )

    val isOnce get() = collection.cadence == "once"
    val wantsCode get() = known == "code"
    val wantsEmail get() = !wantsCode && asksEmail == true
    val wantsName get() = !wantsCode && (asksName ?: true || !wantsEmail)

    companion object {
        internal val json = Json {
            ignoreUnknownKeys = true
            explicitNulls = false
        }
    }
}

/** One thing a business asks for. */
@Serializable
data class Item(
    /** Apple's name of a type, `daily:` and one, `aggregate:<type>:<function>:<period>`, or `routes`. */
    val key: String,
    val name: String,
    val optional: Boolean,
) {
    val isRoutes get() = key == ROUTES

    /** What it names, in Apple's words. */
    val type get() = when {
        isRoutes -> WORKOUT_NAME
        key.startsWith(DAILY) -> key.removePrefix(DAILY)
        key.startsWith(AGGREGATE) -> key.removePrefix(AGGREGATE).substringBefore(':')
        else -> key
    }

    /** False for records as they were made. */
    val isValue get() = key.startsWith(DAILY) || key.startsWith(AGGREGATE)

    /** What of Android's it stands for. Null when this phone has no such thing. */
    fun source(offered: Iterable<RecordType>): RecordType? = offered.find { type ->
        type.holds(this.type) && (!isValue || series(type).isNotEmpty())
    }

    /** What it asks to have worked out, from the records of [type]. */
    fun series(type: RecordType): List<AggregateSeries> {
        if (key.startsWith(DAILY)) {
            return listOf(AggregateFunction.SUM, AggregateFunction.AVERAGE)
                .flatMap { Asked(this.type, it, AggregateUnit.DAY).series(type) }
        }
        val parts = key.split(':')
        if (!key.startsWith(AGGREGATE) || parts.size != 4) return emptyList()
        val function = AggregateFunction.entries.find { it.wire == parts[2] } ?: return emptyList()
        val unit = AggregateUnit.entries.find { it.wire == parts[3] } ?: return emptyList()
        return Asked(this.type, function, unit).series(type)
    }

    /** Whether a reading in [field] is part of it. One record can hold more than was asked for, as a meal does. */
    fun holds(field: Field) = type in field.metric.apple

    companion object {
        const val ROUTES = "routes"
        private const val DAILY = "daily:"
        private const val AGGREGATE = "aggregate:"
    }
}

/** Where the data goes and whether it should, as the PulsHealth server says at every check-in. */
@Serializable
data class Connection(
    /** The business approves each person first, and has not yet. */
    val waiting: Boolean = false,
    val sending: Boolean,
    /** `person` or `business`. */
    val pausedBy: String? = null,
    val selection: List<String>,
    /** The most that may be switched on: what was chosen when joining. */
    val agreed: List<String>,
    val historyStart: Long? = null,
    val endsAt: Long? = null,
    val server: Server,
) {
    /** [token] is empty in anything that is stored: it is kept apart, encrypted. */
    @Serializable
    data class Server(val url: String, val user: String, val token: String = "") {
        /** Never the token, which must not reach a log through a string. */
        override fun toString() = "Server($url)"
    }
}

/**
 * What the phone tells PulsHealth after it sent something: how much and when,
 * never a reading. The server refuses a field it does not know.
 */
@Serializable
data class CheckIn(
    /** The same when it is sent again, so that nothing counts twice. */
    val id: String,
    val types: List<Entry>,
    val appVersion: String,
    /** The system and its version. The name is from when there were only iPhones. */
    val iosVersion: String,
    val backgroundRefresh: Boolean?,
    val serverError: String?,
    val finished: Boolean?,
) {
    @Serializable
    data class Entry(
        val type: String,
        val records: Int? = null,
        val bytes: Long? = null,
        val lastSent: Long? = null,
        val empty: Boolean? = null,
    )
}
