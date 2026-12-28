package com.pulshealth.sync

import com.pulshealth.core.HealthRecord
import com.pulshealth.core.Reading
import com.pulshealth.core.ReadingValue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class RecordedTotalsTest {
    private fun burned(app: String, start: Long, number: Double) = HealthRecord(
        "$app$start", "TotalCaloriesBurnedRecord", start, start + 10, app = app,
        readings = listOf(Reading("energy", start, start + 10, ReadingValue.Number(number))),
    )

    @Test
    fun `only what the app with the most recorded counts, and a stretch without records stays empty`() {
        val totals = RecordedTotals(listOf(100, 200, 300), end = 400)
        listOf(
            burned("phone", 95, 1.0), // began before the first
            burned("phone", 100, 40.0), burned("watch", 110, 30.0), burned("watch", 195, 30.0),
            burned("phone", 300, 7.0), burned("phone", 400, 9.0),
        ).forEach { totals.add(it, "energy") }
        assertEquals(listOf(60.0, null, 7.0), listOf(totals[0], totals[1], totals[2]))
        assertNull(RecordedTotals(listOf(100), 200)[0])
    }
}
