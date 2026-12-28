package com.pulshealth.core

import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.Link.Failure
import com.pulshealth.core.ServerAddress.Reason
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LinksTest {
    private val user = "5ea4d000-0000-4000-8000-000000000001"

    private fun valid(text: String) = (Link.parse(text) as Link.Result.Valid).link
    private fun failure(text: String) = (Link.parse(text) as Link.Result.Invalid).failure

    @Test
    fun `reads a pairing code, alone or pasted with other text`() {
        val code = "puls://pair?url=https%3A%2F%2Fhost.example%3A8080%2Fputs%2F&token=a%2Bb+c&user=${user.uppercase()}"
        val expected = PairingCode("https://host.example:8080/puts", "a+b+c", user)
        for (text in listOf(code, "  $code\n", "<$code>", "Pairing payload:\n  $code\nScan it.", "“$code”")) {
            assertEquals(Link.Pair(expected), valid(text))
        }
        assertFalse(expected.toString().contains("a+b+c"))
    }

    @Test
    fun `refuses everything else with its own reason`() {
        val rest = "&token=t&user=$user"
        assertEquals(Failure.NOT_A_LINK, failure("https://example.com/?x=puls://pair?url=https://a$rest"))
        assertEquals(Failure.NOT_A_LINK, failure("puls://other?url=https%3A%2F%2Fa$rest"))
        assertEquals(Failure.INCOMPLETE, failure("puls://pair?url=https%3A%2F%2Fa&user=$user"))
        assertEquals(Failure.INCOMPLETE, failure("puls://pair?url=https%3A%2F%2Fa&token=a%0D%0AX-Evil%3A1&user=$user"))
        assertEquals(Failure.NOT_ENCRYPTED, failure("puls://pair?url=http%3A%2F%2Fexample.com$rest"))
        assertEquals(Failure.BAD_USER, failure("puls://pair?url=https%3A%2F%2Fa&token=t&user=1-2-3-4-5"))
    }

    @Test
    fun `plain http only on the local network`() {
        for (host in listOf("localhost", "nas.local", "10.0.2.2", "192.168.1.4", "172.16.0.1", "172.31.9.9", "169.254.1.1", "[::1]", "[fd00::1]")) {
            assertTrue(host, ServerAddress.validate("http://$host:8080") is ServerAddress.Result.Valid)
        }
        for (host in listOf("example.com", "172.32.0.1", "11.0.0.1", "10.0.0.1.example.com", "010.example", "[2001:db8::1]")) {
            assertEquals(host, ServerAddress.Result.Invalid(Reason.NOT_ENCRYPTED), ServerAddress.validate("http://$host"))
        }
    }

    @Test
    fun `addresses are cleaned or refused`() {
        assertEquals(ServerAddress.Result.Valid("https://a.example/puls"), ServerAddress.validate(" https://a.example/puls// "))
        val refused = mapOf(
            "" to Reason.EMPTY,
            "a.example:8080" to Reason.MISSING_SCHEME,
            "ftp://a.example" to Reason.UNSUPPORTED_SCHEME,
            "https://me:pw@a.example" to Reason.HAS_PASSWORD,
            "http://10.0.0.1@evil.example" to Reason.HAS_PASSWORD,
            "https://" to Reason.MALFORMED,
        )
        for ((text, reason) in refused) assertEquals(text, ServerAddress.Result.Invalid(reason), ServerAddress.validate(text))
    }

    @Test
    fun `the store version refuses http everywhere`() {
        assertEquals(
            ServerAddress.Result.Invalid(Reason.NOT_ENCRYPTED), ServerAddress.validate("http://192.168.1.5:8080", localHttp = false),
        )
        val code = "puls://pair?url=http%3A%2F%2F192.168.1.5&token=t&user=5ea4d000-0000-4000-8000-000000000001"
        assertEquals(Link.Result.Invalid(Link.Failure.NOT_ENCRYPTED), Link.parse(code, localHttp = false))
    }

    private val base = "url=https%3A%2F%2Fa.example&token=t&user=$user"
    private val code = PairingCode("https://a.example", "t", user)

    @Test
    fun `reads what a setup link asks for`() {
        val items = "$base&types=HKQuantityTypeIdentifierBodyMass,HKWorkoutTypeIdentifier,HKNothing," +
            "&daily=HKQuantityTypeIdentifierStepCount&workouts=enhanced,Routes&name=Sam%0A%E2%80%AE%20B&message=%20"
        val expected = Link.Setup(
            code, LinkRequest(
                setOf(RecordType.WEIGHT, RecordType.WORKOUT), maps = true, unavailable = 1, "Sam B", null,
                setOf(AggregateSeries("StepsRecord", "count", AggregateFunction.SUM, AggregateUnit.DAY)),
            ),
        )
        assertEquals(expected, valid("puls://pair?$items"))
        assertEquals(expected, valid(" https://pulshealth.com/setup/#$items\n"))
        assertEquals(Failure.NOT_A_LINK, failure("https://pulshealth.com.example/setup/#$items"))
        // Maps go with workouts only.
        val weight = valid("puls://pair?$base&types=HKQuantityTypeIdentifierBodyMass&workouts=routes") as Link.Setup
        assertFalse(weight.request.maps)
        assertEquals(60, Link.oneLine("é\u0301".repeat(50), 60)!!.length)
    }

    @Test
    fun `values are worked out, and never bring the records along`() {
        fun asked(link: String) = when (val it = valid(link)) {
            is Link.Setup -> it.request
            is Link.Once -> it.request
            else -> throw AssertionError(link)
        }
        fun leftOut(link: String) = asked(link).unavailable
        val steps = "HKQuantityTypeIdentifierStepCount"
        assertEquals(0, leftOut("puls://pair?$base&types=$steps&daily=$steps"))
        assertEquals(emptySet<AggregateSeries>(), asked("puls://pair?$base&types=$steps&daily=$steps").aggregates)
        val weight = asked("puls://pair?$base&daily=HKQuantityTypeIdentifierBodyMass&aggregates=$steps:sum:week,$steps:sum:week:watch,$steps:max:hour,no")
        assertEquals(3, weight.unavailable)
        assertEquals(emptySet<RecordType>(), weight.types)
        assertEquals(setOf(RecordType.STEPS, RecordType.WEIGHT), weight.all)
        assertEquals(
            setOf(
                AggregateSeries("WeightRecord", "weight", AggregateFunction.AVERAGE, AggregateUnit.DAY),
                AggregateSeries("StepsRecord", "count", AggregateFunction.SUM, AggregateUnit.WEEK),
            ),
            weight.aggregates,
        )
        assertEquals(1, leftOut("puls://once?$base&types=$steps&daily=$steps"))
    }

    @Test
    fun `a one-time link has whole days that are over`() {
        val today = LocalDate.of(2026, 3, 30)
        // The clocks change on March 29 there, so that day has 23 hours.
        val zone = ZoneId.of("Europe/Rome")
        fun days(rest: String): Pair<LocalDate, LocalDate>? {
            val link = valid("https://pulshealth.com/once/#$base&types=HKWorkoutTypeIdentifier$rest") as Link.Once
            val period = link.period(today, zone) ?: return null
            fun day(millis: Long) = Instant.ofEpochMilli(millis).atZone(zone).also { assertEquals(0, it.hour) }.toLocalDate()
            return day(period.first) to day(period.last + 1)
        }
        assertEquals(LocalDate.of(2026, 2, 28) to today, days(""))
        assertEquals(LocalDate.of(2026, 3, 29) to today, days("&from=2026-03-29&to=2026-12-31"))
        assertEquals(LocalDate.of(2025, 1, 1) to LocalDate.of(2025, 1, 3), days("&from=2025-01-01&to=2025-01-02"))
        assertEquals(null, days("&from=2026-03-30"))

        for (rest in listOf("", "&types=HKWorkoutTypeIdentifier&from=2026-02-30", "&types=HKWorkoutTypeIdentifier&from=2026-03-02&to=2026-03-01")) {
            assertEquals(rest, Failure.INCOMPLETE, failure("puls://once?$base$rest"))
        }
    }

    @Test
    fun `one phone is another device to every one-time link`() {
        assertEquals(OneCopy.deviceID("phone", "a"), OneCopy.deviceID("phone", "a"))
        assertNotEquals(OneCopy.deviceID("phone", "a"), OneCopy.deviceID("phone", "b"))
    }

    @Test
    fun `Apple's names lead to the Health Connect types this phone can read`() {
        val offered = RecordType.entries - RecordType.DISTANCE
        val names = "HKQuantityTypeIdentifierStepCount,HKQuantityTypeIdentifierDistanceWalkingRunning," +
            "HKCategoryTypeIdentifierSleepAnalysis,HKQuantityTypeIdentifierBloodPressureSystolic," +
            "HKQuantityTypeIdentifierBloodPressureDiastolic,HeightRecord"
        val link = Link.parse("puls://pair?$base&types=$names", offered = offered) as Link.Result.Valid
        val request = (link.link as Link.Setup).request
        val expected = setOf(RecordType.STEPS, RecordType.SLEEP_SESSION, RecordType.BLOOD_PRESSURE, RecordType.HEIGHT)
        assertEquals(expected, request.types)
        assertEquals(1, request.unavailable)
    }
}
