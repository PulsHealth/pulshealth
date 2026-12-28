package com.pulshealth.core

import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId

/** The person's own choice, for all of their servers. */
data class ReminderSettings(val isOn: Boolean = true, val days: Int = 7, val weekly: Boolean = false) {
    companion object {
        val DAYS = listOf(3, 7, 14)
    }
}

/** A server that should be getting data, and since when it has had none. */
data class ReminderSource(
    val id: Long,
    val name: String,
    val since: Long,
    /** The server turns some types down while others arrive. */
    val refused: Boolean = false,
) {
    /** What one type last did. */
    data class Type(val lastSync: Long?, val failed: Boolean = false)

    companion object {
        /**
         * Null while nothing has arrived there yet. [excusedUntil] is the last try
         * that failed in a way the person can't fix, such as the PulsHealth server
         * being away for everyone.
         */
        fun of(id: Long, name: String, types: List<Type>, excusedUntil: Long? = null): ReminderSource? {
            val newest = types.mapNotNull { it.lastSync }.maxOrNull() ?: return null
            // Types without news still count as synced, so the newest date
            // alone would hide a server that refuses all the others.
            val stuck = types.filter { it.failed }.mapNotNull { it.lastSync }.maxOrNull()
            return when {
                excusedUntil != null -> ReminderSource(id, name, maxOf(newest, excusedUntil))
                stuck != null && stuck < newest -> ReminderSource(id, name, stuck, refused = true)
                else -> ReminderSource(id, name, newest)
            }
        }
    }
}

/**
 * When to remind whom, as on the iPhone. A sync that works moves a server's
 * `since`, and every date with it, so a reminder comes only when nothing has
 * worked for that long.
 */
object ReminderPlan {
    private val HOUR = LocalTime.of(10, 0)

    /** A weekly reminder comes this many more times, then stays silent. */
    private const val REPEATS = 4

    fun dates(source: ReminderSource, settings: ReminderSettings, zone: ZoneId): List<Long> {
        if (!settings.isOn) return emptyList()
        val limit = Instant.ofEpochMilli(source.since).atZone(zone).plusDays(settings.days.toLong())
        var first = limit.with(HOUR)
        if (!first.isAfter(limit)) first = first.plusDays(1).with(HOUR)
        val times = if (settings.weekly) REPEATS else 0
        return (0..times).map { first.plusWeeks(it.toLong()).toInstant().toEpochMilli() }
    }

    fun next(sources: List<ReminderSource>, settings: ReminderSettings, now: Long, zone: ZoneId): Long? =
        sources.flatMap { dates(it, settings, zone) }.filter { it > now }.minOrNull()

    /** The servers whose reminder came due after [checked] and until [now]. */
    fun due(sources: List<ReminderSource>, settings: ReminderSettings, checked: Long, now: Long, zone: ZoneId) =
        sources.filter { source -> dates(source, settings, zone).any { it in checked + 1..now } }

    /** Whether what an earlier reminder said is still true of any server. */
    fun isOverdue(sources: List<ReminderSource>, settings: ReminderSettings, now: Long, zone: ZoneId) =
        sources.any { source -> dates(source, settings, zone).any { it <= now } }
}
