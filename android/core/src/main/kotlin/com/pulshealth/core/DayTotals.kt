package com.pulshealth.core

import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.ZonedDateTime

/** Health Connect's own number for one local day. A null [value] clears an earlier one. */
data class DayTotal(val type: String, val field: String, val date: LocalDate, val value: Double?)

/**
 * The field Health Connect sums over a day without counting a phone and a watch
 * twice, or null. It does so only for these types; for the others its sum is a
 * plain one, which the server can work out from the records.
 *
 * Total calories are not among them: Health Connect fills every hour nobody
 * recorded with its estimate for a body at rest, so its number is partly made
 * up, and today's changes by the minute. The server adds up one source's
 * records instead.
 */
val RecordType.totalField: Field?
    get() = when (this) {
        RecordType.STEPS,
        RecordType.DISTANCE,
        RecordType.ELEVATION_GAINED,
        RecordType.FLOORS_CLIMBED,
        RecordType.WHEELCHAIR_PUSHES,
        RecordType.ACTIVE_CALORIES_BURNED,
        -> fields.single()
        else -> null
    }

/**
 * Which days of one type are to be summed again, for one server.
 *
 * New and edited records say which day they belong to. A deletion says nothing,
 * and an edit not where the record was before, so all days are summed again now
 * and then: a day after a deletion at the earliest, and every 30 days anyway,
 * because the person can also change which app counts first.
 */
data class DayTotalsProgress(
    /** The first day with a change that was not summed yet. */
    val changedFrom: LocalDate? = null,
    /** The first day with any record. */
    val oldest: LocalDate? = null,
    /** The day of the last sum, which went on after it. */
    val through: LocalDate? = null,
    /** Something was deleted since all days were summed. */
    val deleted: Boolean = false,
    /** Something was deleted since the last sum. */
    val justDeleted: Boolean = false,
    /** When all days were last summed, in milliseconds. */
    val allAt: Long? = null,
) {
    data class Plan(
        val from: LocalDate,
        val all: Boolean,
        /** Nothing was sent yet, so there is nothing to clear. */
        val first: Boolean,
    )

    internal fun touched(records: List<HealthRecord>, deletions: Boolean, zone: ZoneId): DayTotalsProgress {
        val day = records.minOfOrNull {
            val offset = it.startOffset?.let(ZoneOffset::ofTotalSeconds) ?: zone
            Instant.ofEpochMilli(it.start).atZone(offset).toLocalDate()
        }
        return copy(
            changedFrom = earlier(changedFrom, day),
            oldest = earlier(oldest, day),
            deleted = deleted || deletions,
            justDeleted = justDeleted || deletions,
        )
    }

    /** Null when no day needs a new sum. */
    internal fun plan(now: ZonedDateTime, firstDay: LocalDate?): Plan? {
        val oldest = oldest ?: return null
        val today = now.toLocalDate()
        val age = allAt?.let { Duration.between(Instant.ofEpochMilli(it), now.toInstant()) }
        val all = age == null || age.isNegative || age >= Duration.ofDays(30) || (deleted && age >= Duration.ofDays(1))
        if (!all && changedFrom == null && !justDeleted && through == today) return null
        val from = if (all) oldest else {
            val recent = if (justDeleted) today.minusDays(30) else today
            maxOf(oldest, listOfNotNull(changedFrom, through, recent).min())
        }
        // Records can lie in the future; those days come when they are here.
        return Plan(maxOf(minOf(from, today), firstDay ?: LocalDate.MIN), all, first = allAt == null)
    }

    internal fun done(plan: Plan, now: ZonedDateTime) = copy(
        changedFrom = null,
        through = now.toLocalDate(),
        deleted = deleted && !plan.all,
        justDeleted = false,
        allAt = if (plan.all) now.toInstant().toEpochMilli() else allAt,
    )

    private fun earlier(a: LocalDate?, b: LocalDate?) = listOfNotNull(a, b).minOrNull()
}

/** Where [DayTotalsProgress] is kept for one server. Days and dates only, never a total. */
interface DayTotalsStore {
    suspend fun progress(type: String): DayTotalsProgress
    suspend fun save(type: String, progress: DayTotalsProgress)
}

class MemoryDayTotalsStore : DayTotalsStore {
    private val types = mutableMapOf<String, DayTotalsProgress>()
    override suspend fun progress(type: String) = types[type] ?: DayTotalsProgress()
    override suspend fun save(type: String, progress: DayTotalsProgress) {
        types[type] = progress
    }
}
