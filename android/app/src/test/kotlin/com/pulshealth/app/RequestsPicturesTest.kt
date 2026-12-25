package com.pulshealth.app

import android.graphics.Bitmap
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onRoot
import com.pulshealth.app.connections.pageToFix
import com.pulshealth.app.connections.ConnectForm
import com.pulshealth.app.connections.ConnectionsScreen
import com.pulshealth.app.connections.FILE_REQUEST
import com.pulshealth.app.export.Amount
import com.pulshealth.app.requests.AskDestination
import com.pulshealth.app.requests.AskLink
import com.pulshealth.app.requests.AskScreen
import com.pulshealth.app.requests.COLLECT
import com.pulshealth.app.requests.Destination
import com.pulshealth.app.requests.FileAnswer
import com.pulshealth.app.requests.FileAnswerScreen
import com.pulshealth.app.requests.JOIN
import com.pulshealth.app.requests.JoinPages
import com.pulshealth.app.requests.Joining
import com.pulshealth.app.requests.MemberPage
import com.pulshealth.app.requests.SharingPage
import com.pulshealth.app.requests.SharingReview
import com.pulshealth.app.requests.SharingReviewPage
import com.pulshealth.app.requests.appleName
import com.pulshealth.app.ui.PulsTheme
import com.pulshealth.core.Account
import com.pulshealth.core.Asked
import com.pulshealth.core.FileRequest
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.PairingCode
import com.pulshealth.core.RecordType
import com.pulshealth.core.RequestLink
import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.export.ExportDataset
import com.pulshealth.core.export.ExportFormat
import com.pulshealth.core.export.ExportIssue
import com.pulshealth.core.export.ExportResult
import com.pulshealth.core.member.Application
import com.pulshealth.core.member.Connection
import com.pulshealth.core.member.Invitation
import com.pulshealth.core.member.InvitationLink
import com.pulshealth.core.member.Item
import com.pulshealth.core.member.Membership
import com.pulshealth.core.sharing.Enrollment
import com.pulshealth.core.sharing.SharedLink
import com.pulshealth.core.sharing.SharedMetric
import com.pulshealth.core.sharing.SharedRequest
import com.pulshealth.core.sharing.Sharing
import com.pulshealth.sync.MemberState
import com.pulshealth.sync.Server
import com.pulshealth.sync.ServerState
import com.pulshealth.sync.SharingState
import com.pulshealth.sync.SyncController.CanAsk
import com.pulshealth.sync.SyncState
import java.io.File
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.ParameterizedRobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Opens the pages for asking and for answering without a phone, and draws them into `app/build/pictures`. */
@RunWith(ParameterizedRobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36])
class RequestsPicturesTest(private val look: String) {
    @get:Rule val screen = createComposeRule()

    private val app get() = RuntimeEnvironment.getApplication() as PulsHealthApp

    private fun picture(name: String, page: @Composable () -> Unit) {
        RuntimeEnvironment.setQualifiers("w412dp-h915dp-${if (look == "dark") "night" else "notnight"}-420dpi")
        screen.setContent { PulsTheme { Surface(Modifier.fillMaxSize()) { page() } } }
        screen.waitForIdle()
        val file = File("build/pictures", "$name-$look.png").apply { parentFile!!.mkdirs() }
        file.outputStream().use {
            screen.onRoot().captureToImage().asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it)
        }
    }

    private fun server(id: Long, url: String, name: String?) = Server(id, url, PairingCode.OWNER, name, emptySet(), maps = false, from = null, paused = false)
    private val home = server(1, "https://puls.home.example", "Home")
    private val servers = listOf(home, server(2, "https://coach.example.org", null))
    private val types = setOf(RecordType.STEPS, RecordType.HEART_RATE, RecordType.SLEEP_SESSION, RecordType.ELEVATION_GAINED)

    private fun choose() = app.ask.apply {
        answers = mapOf(1L to CanAsk.YES, 2L to CanAsk.NOT_OWNER)
        name.setTextAndPlaceCursorAtEnd("Sam")
        message.setTextAndPlaceCursorAtEnd("For your training plan")
    }

    private fun ask(name: String) = picture(name) { AskScreen(app, servers, {}, {}, {}, {}, {}) }

    @Test fun sync() {
        val ask = choose()
        ask.change(ask.draft.copy(types = types))
        assertEquals(Destination.Own(home), ask.destination(servers))
        assertNull(ask.misfit(Destination.Own(home)))
        assertNotNull(ask.misfit(Destination.PulsHealth))
        ask("41-request-data")
    }

    @Test fun once() {
        val ask = choose()
        ask.once = true
        ask.choose(Destination.AFile)
        ask.change(ask.draft.copy(types = types - RecordType.ELEVATION_GAINED, aggregates = mapOf(RecordType.STEPS to setOf(Amount.DAILY_SUM))))
        ask.change(ask.draft.copy(firstDay = LocalDate.of(2026, 11, 25), lastDay = LocalDate.of(2026, 12, 24)))
        ask("42-request-a-file")
        // A month counts from the first day, and these are one too few.
        val monthly = ask.draft.copy(aggregates = mapOf(RecordType.STEPS to setOf(Amount.MONTHLY_SUM)))
        ask.change(monthly.copy(lastDay = LocalDate.of(2026, 12, 23)))
        assertNotNull(ask.misfit(Destination.AFile))
        ask.change(monthly)
        assertNull(ask.misfit(Destination.AFile))
        ask.change(ask.draft.copy(types = RecordType.entries.toSet()))
        assertNotNull(ask.misfit(Destination.AFile))
    }

    @Test fun destination() {
        choose()
        picture("43-request-destination") { AskDestination(app, servers, {}, {}) }
    }

    @Test fun links() {
        val form = ConnectForm()
        assertEquals(JOIN, form.open(app, "https://app.pulshealth.com/join/7KQ2-M4XY"))
        assertNotNull(form.joining)
        assertNull(form.open(app, "puls://join?code=7KQ2M4XY&host=example.com"))
        assertEquals(R.string.join_link_untrusted, form.error)
        assertEquals(COLLECT, form.open(app, "https://app.pulshealth.com/collect/${request.id}#${"a".repeat(43)}"))
        assertEquals(COLLECT, form.open(app, "Hi! Tap this:\n<https://app.pulshealth.com/collect/${request.id}#${"a".repeat(43)}>. Thanks"))
        assertNull(form.open(app, "https://app.pulshealth.com/collect/${request.id}#short"))
        assertEquals(R.string.sharing_link_broken, form.error)
    }

    @Test fun link() {
        val code = PairingCode("https://puls.home.example", "0".repeat(64), PairingCode.OWNER)
        val link = RequestLink(code, types, emptyList(), false, "Sam", "For your training plan").setup()
        picture("44-request-link") { AskLink(link) {} }
    }

    private fun fileLink(to: String?) = FileRequest.link(
        Asked.records(RecordType.WEIGHT) + Asked.records(RecordType.SLEEP_SESSION) + Asked.records(RecordType.STEPS) +
            Asked.values(RecordType.STEPS, AggregateFunction.SUM, AggregateUnit.DAY) +
            Asked.values(RecordType.HEART_RATE, AggregateFunction.AVERAGE, AggregateUnit.HOUR),
        LocalDate.now().minusDays(30), LocalDate.now().minusDays(1), ExportFormat.CSV, to, "Sam", "For your training plan",
    )!!

    private fun answer(to: String? = null): FileAnswer {
        val form = ConnectForm()
        assertEquals(FILE_REQUEST, form.open(app, fileLink(to)))
        assertNull(form.open(app, "puls://request?data=x"))
        assertNotNull(form.error)
        return form.fileAnswer!!
    }

    private fun result(failures: List<ExportIssue> = emptyList()) = ExportResult(
        listOf(File("puls-export.zip")), listOf("a", "b"), mapOf(ExportDataset.SAMPLES to 4_213L), 52_000, 410_000, failures, emptyList(), null, 900,
    )

    private fun answer(name: String, to: String? = null, phase: FileAnswer.Phase = FileAnswer.Phase.Asking) {
        val answer = answer(to).also { it.phase = phase }
        picture(name) { FileAnswerScreen(answer) {} }
    }

    @Test fun file() = answer("45-file-request")
    @Test fun fileForAServer() = answer("46-file-request-to-a-server", "https://study.example.org/requests")
    @Test fun ready() = answer("47-file-ready", phase = FileAnswer.Phase.Ready(result()))
    @Test fun missing() = answer(
        "48-file-with-something-missing", "https://study.example.org/requests",
        FileAnswer.Phase.Ready(result(listOf(ExportIssue(ExportIssue.Kind.NO_ACCESS, RecordType.WEIGHT.wire)))),
    )
    @Test fun sent() = answer("49-file-sent", "https://study.example.org/requests", FileAnswer.Phase.Sent("R-2041"))

    private fun item(key: String, name: String, optional: Boolean = false) = Item(key, name, optional)

    private fun invitation(consent: String? = null) = Invitation(
        Invitation.Business("Northside Strength", verified = true),
        Invitation.Collection(
            "Share your training with your coach",
            listOf(
                item("HKWorkoutTypeIdentifier", "Workouts"), item("routes", "Workout routes", optional = true),
                item("HKQuantityTypeIdentifierBodyMass", "Weight", optional = true),
                item("HKQuantityTypeIdentifierRestingHeartRate", "Resting Heart Rate"),
                item("HKCategoryTypeIdentifierSleepAnalysis", "Sleep", optional = true),
                item("HKCategoryTypeIdentifierAppleStandHour", "Stand Hours"),
            ),
            "ongoing", historyStart = 1_766_361_600_000, server = "sync.example.com",
        ),
        known = "name", asksName = true, asksEmail = true, consentText = consent, consentVersion = "1",
    )

    private fun join(name: String, step: Joining.Step = Joining.Step.INVITATION, consent: String? = null) {
        val joining = Joining(app, InvitationLink("app.pulshealth.com", "7KQ2M4XY"))
        joining.invitation = invitation(consent)
        joining.step = step
        joining.set(joining.invitation!!.collection.items[2], on = false)
        assertEquals(4, joining.selection.size)
        assertEquals(false, joining.isIdentified)
        joining.knownAs.setTextAndPlaceCursorAtEnd("Rosa Klein")
        joining.email.setTextAndPlaceCursorAtEnd("rosa@example.com")
        assertEquals(true, joining.isIdentified)
        picture(name) { JoinPages(joining, {}, {}) }
    }

    @Test fun invited() = join("50-invitation")
    @Test fun consent() = join(
        "51-consent-form", Joining.Step.CONSENT,
        "Purpose\nWe study how strength training changes sleep.\n\nWhat you do\nWear your watch as usual for 12 weeks. You can stop at any time without giving a reason.",
    )
    @Test fun share() = join("52-share-after-consent", Joining.Step.SHARE, "Purpose")
    @Test fun identity() = join("53-who-you-are", Joining.Step.IDENTITY)

    private fun member(change: (Membership) -> Membership = { it }): MemberState {
        val invitation = invitation()
        val keys = invitation.collection.items.map { it.key }.dropLast(1)
        val now = System.currentTimeMillis()
        val membership = Membership(
            Application(host = "app.pulshealth.com", code = "7KQ2M4XY", invitation = invitation, knownAs = "Rosa Klein", email = "rosa@example.com", selection = keys),
            Connection(
                sending = true, selection = keys - "HKQuantityTypeIdentifierBodyMass", agreed = keys,
                server = Connection.Server("https://sync.example.com", PairingCode.OWNER),
            ),
            now - 9 * 86_400_000L,
        )
        return MemberState(7, change(membership.copy(sent = keys.associateWith { now - 25 * 60_000 })), emptyList(), syncing = false)
    }

    private val access = HealthAccess(RecordType.entries.mapTo(HashSet()) { it.wire }, background = true, history = true)

    private fun member(name: String, state: SyncState, member: MemberState) =
        picture(name) { MemberPage(state, member, problem = false, {}, {}, {}, {}, {}) }

    @Test
    fun `a business's link for missing data opens what needs access`() {
        val onlySleep = member { it.copy(connection = it.connection.copy(selection = listOf("HKCategoryTypeIdentifierSleepAnalysis"))) }
        val members = listOf(onlySleep.copy(id = 3), member())
        val withoutWorkouts = access.copy(types = access.types - "ExerciseSessionRecord")
        assertEquals("connections/member/7", pageToFix(SyncState(loaded = true, access = withoutWorkouts, members = members)))
        assertEquals("connections/member/3", pageToFix(SyncState(loaded = true, access = access, members = members)))
        assertEquals(Tab.CONNECTIONS.home, pageToFix(SyncState(loaded = true, access = access)))
    }

    @Test fun connected() = member("54-business", SyncState(loaded = true, access = access), member())
    @Test fun withoutAccess() = member(
        "55-business-without-access",
        SyncState(loaded = true, access = access.copy(types = access.types - RecordType.SLEEP_SESSION.wire, history = false)), member(),
    )
    @Test fun paused() = member(
        "56-business-paused", SyncState(loaded = true, access = access), member { it.copy(pausedAt = System.currentTimeMillis()) },
    )
    @Test fun list() = picture("57-connections-with-a-business") {
        val server = ServerState(home, emptyMap(), emptyList(), emptyList(), syncing = false)
        ConnectionsScreen(SyncState(loaded = true, access = access, servers = listOf(server), members = listOf(member())), {}, {}, {})
    }

    // Requests that the PulsHealth server collects

    private fun quantity(name: String, unit: String, function: String = "raw", required: Boolean = true, interval: String? = null) =
        SharedMetric("HKQuantityTypeIdentifier$name", function, required, unit, interval)

    private val request = SharedRequest(
        "0b2f8c1e-4d7a-4b7e-9a51-6f1f0f6c2d11", "Request from Riverside Sleep Group", "Riverside Sleep Group", "group",
        "To compare sleep before and after a change of shift.", "sleep@riverside.example",
        "Who can see your data: the two people who run the group. They use it to plan shifts that leave enough time to sleep, " +
            "and compare the weeks before the change with the weeks after it. Taking part is up to you, and nobody at work learns whether you do.",
        "ongoing", 30, 90, 90,
        listOf(
            SharedMetric("HKCategoryTypeIdentifierSleepAnalysis", "raw", required = true),
            quantity("RestingHeartRate", "count/min", "average"),
            quantity("StepCount", "count", "sum", required = false),
            quantity("RespiratoryRate", "count/min", "average", required = false, interval = "month"),
            quantity("AppleSleepingWristTemperature", "degC", required = false),
        ),
        1, startAt = LocalDate.of(2026, 11, 25).start(), endAt = LocalDate.of(2027, 3, 1).start(),
    )

    private fun LocalDate.start() = atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()

    private fun review(name: String, request: SharedRequest, isSignedIn: Boolean) {
        val review = SharingReview(app, SharedLink(request.id, null))
        review.request = request
        val needed = request.metrics.count { it.required }
        assertEquals(needed, review.metrics.size)
        request.metrics.find { review.isOn(it) != null }?.let { review.set(it, true) }
        picture(name) { SharingReviewPage(review, isSignedIn, {}, {}, {}) }
    }

    @Test fun names() {
        assertEquals("Blood pressure systolic", appleName("HKQuantityTypeIdentifierBloodPressureSystolic"))
        assertEquals("VO₂ max", appleName("HKQuantityTypeIdentifierVO2Max"))
        assertEquals("Six minute walk test distance", appleName("HKQuantityTypeIdentifierSixMinuteWalkTestDistance"))
        assertEquals("UV exposure", appleName("HKQuantityTypeIdentifierUVExposure"))
    }

    @Test fun shared() = review("58-request-from-a-group", request, isSignedIn = true)
    @Test fun signedOut() = review(
        "59-request-signed-out",
        request.copy(
            organizer = "No name given", kind = "general", purpose = "Not given", contact = "Not given", mode = "once",
            title = "Request for health data", retentionDays = Account.NO_RETENTION, consentText = "You share the data listed above.",
            metrics = listOf(quantity("BodyMass", "kg"), quantity("BloodPressureSystolic", "mmHg"), quantity("BloodPressureDiastolic", "mmHg")),
        ),
        isSignedIn = false,
    )

    private fun sharing(change: (Sharing) -> Sharing = { it }): SharingState {
        val sent = System.currentTimeMillis() - 25 * 60_000
        val enrollment = Enrollment("e", request, "active", request.metrics.take(3), request.startAt!!, request.endAt!!, 1)
        return SharingState(3, change(Sharing(enrollment, lastSent = sent)), syncing = false)
    }

    private fun sharing(name: String, sharing: SharingState) = picture(name) {
        SharingPage(SyncState(loaded = true, access = access), sharing, isSignedIn = true, problem = false, {}, {}, { _, _ -> }, {}, {})
    }

    @Test fun sharingNow() = sharing("60-sharing", sharing())
    @Test fun stopped() = sharing("61-sharing-stopped", sharing { it.copy(enrollment = it.enrollment.copy(status = "stopped")) })
    @Test fun everything() = picture("62-connections-with-a-request") {
        val server = ServerState(home, emptyMap(), emptyList(), emptyList(), syncing = false)
        ConnectionsScreen(
            SyncState(loaded = true, access = access, servers = listOf(server), members = listOf(member()), sharings = listOf(sharing())), {}, {}, {},
        )
    }

    companion object {
        @JvmStatic
        @ParameterizedRobolectricTestRunner.Parameters(name = "{0}")
        fun looks() = listOf("dark", "light")
    }
}
