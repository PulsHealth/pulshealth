package com.pulshealth.core

import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.member.Application
import com.pulshealth.core.member.HttpMemberClient
import com.pulshealth.core.member.MemberSync
import com.pulshealth.core.member.Membership
import com.pulshealth.core.member.MemoryMemberStore
import com.pulshealth.core.sharing.Enrollment
import com.pulshealth.core.sharing.MemorySentRows
import com.pulshealth.core.sharing.MemorySharingStore
import com.pulshealth.core.sharing.SharedLink
import com.pulshealth.core.sharing.SharedPost
import com.pulshealth.core.sharing.Sharing
import com.pulshealth.core.sharing.SharingAccount
import com.pulshealth.core.sharing.SharingSync
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test

private const val DAY = 86_400_000L

/** Asking and answering against the real website and upload server that `e2e/requests.sh` starts. Skipped without them. */
class RealServerTest {
    private fun given(name: String) = System.getenv("PULS_TEST_$name").orEmpty()
    private val site = given("SITE")
    private val business = given("BUSINESS")
    private val account = Account(site)
    private val source = FakeSource().apply {
        access = HealthAccess(RecordType.entries.mapTo(HashSet()) { it.wire }, background = true, history = true)
    }
    private val noon = LocalDate.now().minusDays(3).atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()

    @Before fun needsServers() = assumeTrue(site.isNotEmpty())

    /** What the person does in the browser, whose cookie says who they are. */
    private suspend fun signIn(who: String): String {
        val signIn = SignIn()
        val page = URI(signIn.page(site))
        fun open(path: String, form: String?): HttpResponse<Void> {
            // Unlike HttpURLConnection, it may say where a form comes from.
            val request = HttpRequest.newBuilder(URI(site + path)).header("Cookie", given(who)).header("Origin", "https://app.pulshealth.com")
            if (form != null) request.header("Content-Type", "application/x-www-form-urlencoded").POST(HttpRequest.BodyPublishers.ofString(form))
            return HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).build().send(request.build(), HttpResponse.BodyHandlers.discarding())
        }
        assertEquals(200, open("${page.path}?${page.rawQuery}", null).statusCode())
        val answer = open("/api/auth/connect-account", page.rawQuery).headers().firstValue("Location").get()
        return account.session(signIn, signIn.code(answer)!!)
    }

    private fun sql(query: String): List<String> {
        val run = ProcessBuilder(
            "docker", "exec", "-e", "PGPASSWORD=x", given("DATABASE"),
            "psql", "-qAt", "-h", "127.0.0.1", "-p", "55432", "-U", "postgres", "-c", query,
        ).redirectErrorStream(true).start()
        val lines = run.inputStream.bufferedReader().readLines()
        assertEquals(lines.toString(), 0, run.waitFor())
        return lines
    }

    @Test
    fun `asked and answered through the PulsHealth server`() = runBlocking {
        val asks = signIn("ASKS")
        val asked = Asked.records(RecordType.WEIGHT) + Asked.values(RecordType.STEPS, AggregateFunction.SUM, AggregateUnit.DAY) +
            Asked.records(RecordType.SLEEP_SESSION)
        val address = account.request(asks, asked, "Sam", "For your training plan", LocalDate.now().minusDays(10).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli())
        val link = SharedLink.parse(address.replace(site, "https://app.pulshealth.com"))!!
        assertNull(runCatching { account.open(link.copy(invite = "a".repeat(43))) }.getOrNull())

        val session = signIn("ANSWERS")
        val request = account.open(link)!!
        assertEquals("Sam", request.name)
        assertEquals("For your training plan", request.message)
        assertTrue(request.keepsForever && request.hasNoEnd)
        val granted = account.join(session, link, request, request.metrics)
        val store = MemorySharingStore(Sharing(granted.enrollment), granted.token)
        val signedIn = object : SharingAccount {
            override val session = session
            override suspend fun change(session: String, id: String, action: String) = account.change(session, id, action)
            override suspend fun requestDeletion(session: String, id: String): Enrollment = account.requestDeletion(session, id)
        }
        fun phone(store: MemorySharingStore) = SharingSync(
            store, signedIn, source, MemorySyncStore(), MemorySentRows(), MemoryAggregateStore(), values = { FakeExport(source) },
        ) { SharedPost.http(site, it) }
        val sync = phone(store)
        fun stored() = sql(
            "SELECT payload->>'type', payload->>'function', coalesce(payload->>'value', 'category ' || (payload->>'category')) " +
                "FROM collections.records WHERE enrollment_id = '${granted.enrollment.id}' ORDER BY 1, 2, 3",
        )

        source.put("w1", 71.5, noon)
        source.put("w2", 71.9, noon + 60_000)
        source.put("old", 80.0, noon - 30 * DAY)
        source.put("s1", 4000.0, noon, RecordType.STEPS.wire)
        source.put("s2", 2500.0, noon + 3_600_000, RecordType.STEPS.wire)
        source.put("night", 0.0, noon, RecordType.SLEEP_SESSION.wire)
        source.records["night"] = SourceRecord(
            HealthRecord(
                "night", RecordType.SLEEP_SESSION.wire, noon - 8 * 3_600_000, noon,
                readings = listOf(Reading("stage", noon - 8 * 3_600_000, noon - 3_600_000, ReadingValue.State("deep"))),
            ),
        )
        assertNull(sync.sync(SyncReason.MANUAL)!!.failure)
        val steps = "HKQuantityTypeIdentifierStepCount|sum|6500"
        assertEquals(
            listOf("HKCategoryTypeIdentifierSleepAnalysis|raw|category 4", "HKQuantityTypeIdentifierBodyMass|raw|71.5", "HKQuantityTypeIdentifierBodyMass|raw|71.9", steps),
            stored().filterNot { it.endsWith("|") },
        )

        // Corrected, deleted, and nothing twice.
        source.put("w1", 70.5, noon)
        source.delete("w2")
        assertNull(sync.sync(SyncReason.MANUAL)!!.failure)
        assertEquals(listOf("HKQuantityTypeIdentifierBodyMass|raw|70.5"), stored().filter { "BodyMass" in it })
        assertEquals(1, stored().count { it == steps })

        // Another phone goes on, and this one hears of it.
        val other = account.change(session, granted.enrollment.id, "credential")
        source.put("w3", 73.0, noon + 120_000)
        assertNotNull(sync.sync(SyncReason.MANUAL)!!.failure)
        sync.take(account.enrollments(session).single { it.id == granted.enrollment.id })
        assertTrue(sync.sharing.held)
        val second = phone(MemorySharingStore(Sharing(other.enrollment), other.token))
        assertNull(second.sync(SyncReason.MANUAL)!!.failure)

        second.pause()
        assertEquals("paused", second.sharing.enrollment.status)
        assertNull(second.sync(SyncReason.MANUAL))
        second.resume(session)
        assertEquals("active", second.sharing.enrollment.status)
        second.stop(delete = true)
        assertTrue(second.sharing.isOver)
        assertEquals("requested", second.sharing.enrollment.deletionStatus)
    }

    @Test
    fun `asked and answered with a server of one's own`() = runBlocking {
        val owner = HttpRecordsServer(business, System.getenv("PULS_TOKEN"), PairingCode.OWNER, Sender("owner", "1.0 (1)", "UTC"))
        assertTrue(owner.takesRequests())
        val code = owner.invite()
        assertFalse(code.userID == PairingCode.OWNER)
        val link = RequestLink(code, setOf(RecordType.WEIGHT), emptyList(), false, "Sam", "").setup()
        val opened = (Link.parse(link, true, RecordType.entries) as Link.Result.Valid).link as Link.Setup
        val server = HttpRecordsServer(opened.code.serverURL, opened.code.token, opened.code.userID, Sender("friend", "1.0 (1)", "UTC"))
        assertFalse(server.takesRequests())
        source.put(UUID.randomUUID().toString(), 64.25, noon)
        val sync = SyncEngine(source, MemorySyncStore(), server) { Choice(opened.request.types.mapTo(HashSet()) { it.wire }, maps = false) }
        assertNull(sync.sync(SyncReason.MANUAL).failure)
        assertEquals(listOf("64.25"), sql("SELECT value FROM readings WHERE user_id = '${code.userID}'"))
    }

    @Test
    fun `a business's invitation is joined, sent to and left`() = runBlocking {
        val host = URI(site).authority
        val client = HttpMemberClient(host)
        val code = given("INVITATION").replace("-", "")
        val invitation = client.invitation(code)
        val application = Application(
            host = host, code = code, invitation = invitation, knownAs = "Rosa Klein", email = null,
            selection = invitation.collection.items.filter { it.source(RecordType.entries) != null }.map { it.key },
        )
        val joined = MemberSync.join(application, client, RecordType.entries, System.currentTimeMillis())
        val store = MemoryMemberStore(joined.membership, joined.memberToken, joined.serverToken)
        val sync = MemberSync(
            store, client, source, MemorySyncStore(), MemoryDayTotalsStore(), MemoryAggregateStore(), "phone",
            MemberSync.Facts("1.0 (1)", "Android 16"), values = { FakeExport(source) },
        ) { server, device -> HttpRecordsServer(server.url, server.token, server.user, Sender(device, "1.0 (1)", "UTC")) }
        val weight = UUID.randomUUID().toString()
        source.put(weight, 58.5, noon)
        source.put(UUID.randomUUID().toString(), 9000.0, noon, RecordType.STEPS.wire)
        assertNull(sync.sync(SyncReason.MANUAL)!!.failure)
        val user = sync.membership.connection.server.user
        // Steps were agreed to as a daily number, so their records stay on the phone.
        assertEquals(listOf("58.5"), sql("SELECT value FROM readings WHERE user_id = '$user'"))
        assertEquals(listOf("9000"), sql("SELECT value FROM platform_aggregates WHERE user_id = '$user' AND value IS NOT NULL"))
        assertTrue(sql("SELECT external_id FROM records WHERE user_id = '$user'").none { it == weight })
        // PulsHealth hears how many, and never a reading.
        assertEquals(
            listOf("HKQuantityTypeIdentifierBodyMass|1", "daily:HKQuantityTypeIdentifierStepCount|1"),
            sql("SELECT type, sum(records) FROM business.member_days GROUP BY 1 HAVING sum(records) > 0 ORDER BY 1"),
        )

        source.delete(weight)
        assertNull(sync.sync(SyncReason.MANUAL)!!.failure)
        assertEquals(emptyList<String>(), sql("SELECT value FROM readings WHERE user_id = '$user'"))
        sync.leave()
        assertEquals(Membership.Phase.LEFT, sync.membership.phase)
        assertTrue(sync.hasLeft)
    }
}
