package com.pulshealth.core

import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.AggregateUnit
import java.net.URLEncoder
import java.time.LocalDate

/**
 * One thing a request asks for: every record of a type, or one value per hour,
 * day, week or month. [type] is Apple Health's name, which PulsHealth reads on
 * both phones, or Health Connect's for what only Android has.
 */
data class Asked(val type: String, val function: AggregateFunction? = null, val unit: AggregateUnit = AggregateUnit.DAY) {
    val onlyAndroid get() = !type.startsWith("HK")

    companion object {
        /**
         * What an iPhone is asked for where it has several types for one of
         * Android's. Not all of them, since the person reads the whole list and
         * a file holds thirty.
         */
        private val chosen = mapOf(
            RecordType.DISTANCE to listOf("DistanceWalkingRunning", "DistanceCycling", "DistanceSwimming"),
            RecordType.SPEED to listOf("RunningSpeed", "WalkingSpeed", "CyclingSpeed"),
            RecordType.NUTRITION to
                listOf("DietaryEnergyConsumed", "DietaryCarbohydrates", "DietarySugar", "DietaryProtein", "DietaryFatTotal"),
        ).mapValues { (_, names) -> names.map { "HKQuantityTypeIdentifier$it" } }

        /** Every record of [type]. [Link.parse] turns the names back into it. */
        fun records(type: RecordType): List<Asked> = names(type).map(::Asked)

        fun values(type: RecordType, function: AggregateFunction, unit: AggregateUnit): List<Asked> =
            // Apple counts resting energy as a sum, Android as a rate that has none.
            (if (type == RecordType.BASAL_METABOLIC_RATE) listOf(type.wire) else names(type)).map { Asked(it, function, unit) }

        private fun names(type: RecordType): List<String> = when {
            type == RecordType.WORKOUT -> listOf(WORKOUT_NAME)
            type in chosen -> chosen.getValue(type)
            else -> type.fields.flatMap { it.metric.apple }.distinct().ifEmpty { listOf(type.wire) }
        }
    }
}

/** What Apple Health calls a workout. */
internal const val WORKOUT_NAME = "HKWorkoutTypeIdentifier"

/** Links name types as Apple Health does; what is on Android alone has Health Connect's names. */
internal fun RecordType.holds(name: String) = name == wire ||
    (this == RecordType.WORKOUT && name == WORKOUT_NAME) ||
    fields.any { name in it.metric.apple }

/** What this phone computes for [asked], or nothing when it can't. */
internal fun Asked.series(type: RecordType): List<AggregateSeries> {
    if (function == null) return emptyList()
    return type.fields
        .filter { it.metric.unit != null && (this.type == type.wire || this.type in it.metric.apple) }
        .filter { (it.metric.daily == DailyRule.SUM) == (function == AggregateFunction.SUM) }
        .map { AggregateSeries(type.wire, it.name, function, unit) }
}

/**
 * The web link that asks someone to send data to a server (`docs/setup-links.md`),
 * the opposite of [Link.parse]. [code] is one the server made for this request:
 * a phone's own token can write as anyone and never belongs in a link.
 */
class RequestLink(
    private val code: PairingCode,
    private val types: Set<RecordType>,
    private val values: List<Asked>,
    private val routes: Boolean,
    private val name: String,
    private val message: String,
) {
    /** For data that keeps coming. */
    fun setup(): String = page("setup", emptyList())

    /** For one copy of certain days, both included. */
    fun once(firstDay: LocalDate, lastDay: LocalDate): String =
        page("once", listOf("from" to "$firstDay", "to" to "$lastDay"))

    /** Everything secret follows the `#`, which a browser does not send to the site. */
    private fun page(page: String, days: List<Pair<String, String>>): String {
        val workouts = if (RecordType.WORKOUT !in types) emptyList() else listOfNotNull("enhanced", "routes".takeIf { routes })
        val items = listOf(
            "url" to code.serverURL, "token" to code.token, "user" to code.userID,
            "types" to types.flatMap(Asked::records).joinToString(",") { it.type },
            // An iPhone and a Watch both count a walk, so the records alone don't add
            // up. One copy goes without: Android has no totals to add to it.
            "daily" to types.filter { it.totalField != null && page == "setup" }.flatMap(Asked::records)
                .filterNot { it.onlyAndroid }.joinToString(",") { it.type },
            "aggregates" to values.joinToString(",") { "${it.type}:${it.function!!.wire}:${it.unit.wire}" },
            "workouts" to workouts.joinToString(","),
            "name" to Link.oneLine(name, Link.NAME_LIMIT).orEmpty(),
            "message" to Link.oneLine(message, Link.MESSAGE_LIMIT).orEmpty(),
        ) + days
        return "https://pulshealth.com/$page/#" + items.filter { it.second.isNotEmpty() }.joinToString("&") { (name, value) ->
            // As the iPhone app writes them: a list stays readable, and a space is never a plus.
            val encoded = URLEncoder.encode(value, "UTF-8").replace("+", "%20").replace("%2C", ",")
            "$name=" + if (name == "aggregates") encoded.replace("%3A", ":") else encoded
        }
    }
}
