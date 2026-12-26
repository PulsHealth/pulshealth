package com.pulshealth.sync

import java.time.LocalDate
import java.time.LocalDateTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** A chart is read in parts, newest first, and each part is given every reading since its start. */
class ChartSlotsTest {
    private val monday = LocalDate.of(2026, 6, 1)
    private val slots = HealthConnectReader.slots(BucketSize.DAY, monday, monday.plusDays(6))

    private fun at(day: Long, hour: Int): LocalDateTime = monday.plusDays(day).atTime(hour, 0)

    @Test
    fun `readings after the last day are not in it`() {
        assertEquals(at(6, 0), slots.startAround(at(6, 23)))
        assertNull(slots.startAround(at(7, 0)))
        assertNull(slots.startAround(at(30, 12)))
    }

    @Test
    fun `a reading is in the day it began`() {
        assertEquals(at(0, 0), slots.startAround(at(0, 0)))
        assertEquals(at(2, 0), slots.startAround(at(2, 15)))
    }
}
