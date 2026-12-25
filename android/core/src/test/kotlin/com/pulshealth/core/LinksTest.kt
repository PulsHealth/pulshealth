package com.pulshealth.core

import com.pulshealth.core.PairingCode.Failure
import com.pulshealth.core.ServerAddress.Reason
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LinksTest {
    private val user = "5ea4d000-0000-4000-8000-000000000001"

    private fun valid(text: String) = (PairingCode.parse(text) as PairingCode.Result.Valid).code
    private fun failure(text: String) = (PairingCode.parse(text) as PairingCode.Result.Invalid).failure

    @Test
    fun `reads a pairing code, alone or pasted with other text`() {
        val code = "puls://pair?url=https%3A%2F%2Fhost.example%3A8080%2Fputs%2F&token=a%2Bb+c&user=${user.uppercase()}"
        val expected = PairingCode("https://host.example:8080/puts", "a+b+c", user)
        for (text in listOf(code, "  $code\n", "<$code>", "Pairing payload:\n  $code\nScan it.", "“$code”")) {
            assertEquals(expected, valid(text))
        }
        assertFalse(expected.toString().contains("a+b+c"))
    }

    @Test
    fun `refuses everything else with its own reason`() {
        val rest = "&token=t&user=$user"
        assertEquals(Failure.NOT_A_PAIRING_CODE, failure("https://example.com/?x=puls://pair?url=https://a$rest"))
        assertEquals(Failure.NOT_A_PAIRING_CODE, failure("puls://other?url=https%3A%2F%2Fa$rest"))
        assertEquals(Failure.ONE_TIME_LINK, failure("puls://once?url=https%3A%2F%2Fa$rest"))
        assertEquals(Failure.SETUP_LINK, failure("puls://pair?url=https%3A%2F%2Fa$rest&types=HKQuantityTypeIdentifierBodyMass"))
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
        assertEquals(PairingCode.Result.Invalid(PairingCode.Failure.NOT_ENCRYPTED), PairingCode.parse(code, localHttp = false))
    }
}
