package com.pulshealth.app

import com.pulshealth.core.PairingCode
import com.pulshealth.core.RecordType
import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.member.Application
import com.pulshealth.core.member.Connection
import com.pulshealth.core.member.Invitation
import com.pulshealth.core.member.Membership
import com.pulshealth.core.sharing.Enrollment
import com.pulshealth.core.sharing.SentRows
import com.pulshealth.core.sharing.SharedMetric
import com.pulshealth.core.sharing.SharedRequest
import com.pulshealth.core.sharing.Sharing
import com.pulshealth.sync.SyncDatabase
import java.io.InputStream
import java.io.OutputStream
import java.security.Key
import java.security.KeyStoreSpi
import java.security.Provider
import java.security.SecureRandom
import java.security.Security
import java.security.cert.Certificate
import java.security.spec.AlgorithmParameterSpec
import java.util.Collections
import java.util.Date
import java.util.Enumeration
import javax.crypto.KeyGeneratorSpi
import javax.crypto.SecretKey
import javax.crypto.spec.SecretKeySpec
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** What is kept for a business and for a request, next to the person's own servers. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class ConnectionStorageTest {
    private lateinit var database: SyncDatabase

    @Before fun open() {
        Security.addProvider(TestKeys())
        database = SyncDatabase(RuntimeEnvironment.getApplication())
    }

    @After fun close() {
        database.close()
        Security.removeProvider(TestKeys.NAME)
    }

    private fun sharing(id: String = "e1"): Sharing {
        val metrics = listOf(SharedMetric("HKQuantityTypeIdentifierStepCount", "raw", required = true, unit = "count"))
        val request = SharedRequest("r1", "Steps", "Riverside", "group", "", "", "", "ongoing", 30, 90, 90, metrics, 1)
        return Sharing(Enrollment(id, request, "active", metrics, start = 1, end = 2, generation = 1))
    }

    private fun membership() = Membership(
        Application(
            host = "app.pulshealth.com", code = "7KQ2M4XY", knownAs = "Rosa", email = null, selection = emptyList(),
            invitation = Invitation(Invitation.Business("Northside", verified = true), Invitation.Collection("Training", emptyList(), "ongoing", server = "sync.example.com"), known = "name", consentVersion = "1"),
        ),
        Connection(sending = true, selection = emptyList(), agreed = emptyList(), server = Connection.Server("https://sync.example.com", PairingCode.OWNER)), 5,
    )

    @Test
    fun `neither is one of the person's servers, and each keeps its own tokens`() {
        val own = database.save(PairingCode("https://home.example", "mine", PairingCode.OWNER), setOf(RecordType.STEPS), maps = false, from = null)
        val member = database.addMember(membership(), "member-token", "server-token")
        val shared = database.addSharing(sharing(), "https://app.pulshealth.com", "credential")
        assertEquals(listOf(own), database.servers().map { it.id })
        assertEquals(mapOf(shared to sharing()), database.sharings())
        assertEquals(setOf(member), database.members().keys)
        assertEquals("credential", database.serverToken(shared))
        assertEquals("server-token", database.serverToken(member))
        // A server that isn't a request stays, whatever ID comes.
        database.removeSharing(own)
        assertEquals(listOf(own), database.servers().map { it.id })
        database.removeSharing(shared)
        assertNull(database.sharing(shared))
        assertFalse(database.isUnused())
    }

    @Test
    fun `saying yes again starts with nothing sent`() = runBlocking {
        val first = database.addSharing(sharing(), "https://app.pulshealth.com", "one")
        val rows = database.sentRows(first)
        rows.put(List(1200) { SentRows.Entry("id$it", "StepsRecord", it.toLong(), null, 1) })
        rows.put(listOf(SentRows.Entry("id0", "StepsRecord", 0, 9, 3)))
        assertEquals(1200, rows.get(List(1300) { "id$it" }).size)
        assertEquals(SentRows.Entry("id0", "StepsRecord", 0, 9, 3), rows.get(listOf("id0")).values.single())
        assertEquals(setOf("id5", "id6"), rows.ids("StepsRecord", 5, 7))
        rows.remove(listOf("id5"))
        assertEquals(setOf("id6"), rows.ids("StepsRecord", 5, 7))
        val series = AggregateSeries("StepsRecord", "count", AggregateFunction.SUM, AggregateUnit.DAY)
        assertNull(database.aggregates(first).progress(series).through)

        val second = database.addSharing(sharing(), "https://app.pulshealth.com", "two")
        assertEquals(setOf(second), database.sharings().keys)
        assertTrue(database.sentRows(second).ids("StepsRecord", 0, 2000).isEmpty())
        // An upload that was under way when its request was removed leaves nothing behind.
        rows.put(listOf(SentRows.Entry("late", "StepsRecord", 0, null, 1)))
        assertTrue(rows.get(listOf("late")).isEmpty())
    }
}

/** Stands in for Android's own key store, which only a phone has. */
@Suppress("DEPRECATION")
private class TestKeys : Provider(NAME, 1.0, "") {
    init {
        put("KeyStore.$NAME", Store::class.java.name)
        put("KeyGenerator.AES", Generator::class.java.name)
    }

    class Generator : KeyGeneratorSpi() {
        override fun engineInit(random: SecureRandom?) = Unit
        override fun engineInit(params: AlgorithmParameterSpec?, random: SecureRandom?) = Unit
        override fun engineInit(size: Int, random: SecureRandom?) = Unit
        override fun engineGenerateKey(): SecretKey = SecretKeySpec(ByteArray(32) { 7 }, "AES").also { key = it }
    }

    class Store : KeyStoreSpi() {
        override fun engineGetKey(alias: String?, password: CharArray?): Key? = key
        override fun engineGetCertificateChain(alias: String?): Array<Certificate>? = null
        override fun engineGetCertificate(alias: String?): Certificate? = null
        override fun engineGetCreationDate(alias: String?): Date? = null
        override fun engineSetKeyEntry(alias: String?, key: Key?, password: CharArray?, chain: Array<out Certificate>?) = Unit
        override fun engineSetKeyEntry(alias: String?, key: ByteArray?, chain: Array<out Certificate>?) = Unit
        override fun engineSetCertificateEntry(alias: String?, cert: Certificate?) = Unit
        override fun engineDeleteEntry(alias: String?) = Unit
        override fun engineAliases(): Enumeration<String> = Collections.emptyEnumeration()
        override fun engineContainsAlias(alias: String?) = key != null
        override fun engineSize() = 1
        override fun engineIsKeyEntry(alias: String?) = true
        override fun engineIsCertificateEntry(alias: String?) = false
        override fun engineGetCertificateAlias(cert: Certificate?): String? = null
        override fun engineStore(stream: OutputStream?, password: CharArray?) = Unit
        override fun engineLoad(stream: InputStream?, password: CharArray?) = Unit
    }

    companion object {
        const val NAME = "AndroidKeyStore"
        private var key: SecretKey? = null
    }
}
