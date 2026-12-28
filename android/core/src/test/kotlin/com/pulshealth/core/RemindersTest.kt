package com.pulshealth.core

import java.time.ZoneId
import java.time.ZonedDateTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RemindersTest {
    private val zone = ZoneId.of("America/New_York")
    private fun at(month: Int, day: Int, hour: Int = 10, minute: Int = 0) =
        ZonedDateTime.of(2026, month, day, hour, minute, 0, 0, zone).toInstant().toEpochMilli()

    private val week = ReminderSettings()

    @Test fun `comes at ten in the morning after the days are over`() {
        assertEquals(listOf(at(3, 8)), ReminderPlan.dates(ReminderSource(1, "Home", at(3, 1, 9)), week, zone))
        assertEquals(listOf(at(3, 9)), ReminderPlan.dates(ReminderSource(1, "Home", at(3, 1, 10)), week, zone))
        // Clocks went forward on March 8.
        assertEquals(listOf(at(3, 14)), ReminderPlan.dates(ReminderSource(1, "Home", at(3, 6, 22)), week, zone))
    }

    @Test fun `repeats four more weeks`() {
        val dates = ReminderPlan.dates(ReminderSource(1, "Home", at(6, 1, 9)), ReminderSettings(days = 3, weekly = true), zone)
        assertEquals(listOf(at(6, 4), at(6, 11), at(6, 18), at(6, 25), at(7, 2)), dates)
    }

    @Test fun `is shown once and not again until the next date`() {
        val sources = listOf(ReminderSource(1, "Home", at(6, 1, 9)), ReminderSource(2, "Coach", at(6, 7, 9)))
        assertEquals(at(6, 8), ReminderPlan.next(sources, week, at(6, 7), zone))
        assertEquals(listOf(1L), ReminderPlan.due(sources, week, at(6, 7), at(6, 8), zone).map { it.id })
        assertTrue(ReminderPlan.due(sources, week, at(6, 8), at(6, 9), zone).isEmpty())
        assertEquals(at(6, 14), ReminderPlan.next(sources, week, at(6, 8), zone))
        // A phone that was off for both says it once, about both.
        assertEquals(2, ReminderPlan.due(sources, week, at(6, 7), at(6, 20), zone).size)
    }

    @Test fun `a sync takes it back`() {
        assertTrue(ReminderPlan.isOverdue(listOf(ReminderSource(1, "Home", at(6, 1))), week, at(6, 20), zone))
        assertFalse(ReminderPlan.isOverdue(listOf(ReminderSource(1, "Home", at(6, 19))), week, at(6, 20), zone))
    }

    @Test fun `off says nothing`() {
        val sources = listOf(ReminderSource(1, "Home", at(6, 1)))
        assertNull(ReminderPlan.next(sources, week.copy(isOn = false), at(6, 2), zone))
        assertTrue(ReminderPlan.due(sources, week.copy(isOn = false), 0, at(6, 20), zone).isEmpty())
    }

    @Test fun `since when a server has had nothing`() {
        fun type(lastSync: Long?, failed: Boolean = false) = ReminderSource.Type(lastSync, failed)
        assertNull(ReminderSource.of(1, "Home", listOf(type(null), type(null, failed = true))))
        assertEquals(ReminderSource(1, "Home", 9), ReminderSource.of(1, "Home", listOf(type(5), type(9))))
        // One type is refused for days while the other still arrives.
        assertEquals(ReminderSource(1, "Home", 5, refused = true), ReminderSource.of(1, "Home", listOf(type(5, true), type(9))))
        // All of them stopped at once: that is a server without data, not one that refuses some.
        assertEquals(ReminderSource(1, "Home", 9), ReminderSource.of(1, "Home", listOf(type(9, true), type(9, true))))
        assertEquals(ReminderSource(1, "Home", 20), ReminderSource.of(1, "Home", listOf(type(9)), excusedUntil = 20))
    }
}
