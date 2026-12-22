@testable import PulsHealthSync
import UserNotifications
import XCTest
@testable import PulsHealth

@MainActor
final class ReminderTests: XCTestCase {
    private final class Center: ReminderCenter {
        var current = UNAuthorizationStatus.notDetermined
        var asked: [Bool] = []
        var sets: [[ReminderNotice]] = []
        var kept: [Bool] = []
        func status() async -> UNAuthorizationStatus { current }
        func authorize(quietly: Bool) async {
            asked.append(quietly)
            current = quietly ? .provisional : .authorized
        }
        func replace(with notices: [ReminderNotice], keepingShown: Bool) async {
            sets.append(notices)
            kept.append(keepingShown)
        }
    }

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()
    private var suite = ""
    private var defaults: UserDefaults!
    private var clock = Date()
    private let center = Center()

    override func setUp() async throws {
        suite = "reminders-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        clock = date(12, 18, 15)
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func date(_ month: Int, _ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func source(
        _ policy: ReminderPolicy = .standard, since: Date? = nil, name: String? = "Home server", membership: Bool = false,
        until: Date? = nil
    ) -> ReminderSource {
        ReminderSource(
            id: UUID(), name: name, isMembership: membership, policy: policy, since: since ?? date(12, 18, 15), until: until)
    }

    private func plan(_ sources: [ReminderSource], now: Date? = nil) -> [ReminderNotice] {
        ReminderPlan.notices(for: sources, now: now ?? date(12, 18, 16), calendar: calendar)
    }

    private func model() -> ReminderModel {
        ReminderModel(center: center, defaults: defaults, now: { [unowned self] in clock })
    }

    // MARK: - The plan

    func testOneReminderInTheMorningAfterAWeek() {
        let notices = plan([source()])
        XCTAssertEqual(notices.map(\.date), [date(12, 26, 10)])
        XCTAssertEqual(notices.first?.title, "Home server stopped getting data")
        XCTAssertTrue(plan([source(.off)]).isEmpty)
    }

    func testRepeatsEnd() {
        let dates = plan([source(ReminderPolicy(afterDays: 3, repeatDays: 7))]).map(\.date)
        XCTAssertEqual(dates.count, 1 + ReminderPlan.repeats)
        XCTAssertEqual(dates.prefix(2), [date(12, 22, 10), date(12, 29, 10)])
    }

    func testAReminderThatWasShownDoesNotComeAgain() {
        XCTAssertTrue(plan([source()], now: date(12, 26, 11)).isEmpty)
    }

    func testConnectionsThatStoppedTogetherShareOne() {
        let notices = plan([source(), source(membership: true)])
        XCTAssertEqual(notices.map(\.title), ["2 connections stopped getting data"])
        XCTAssertNil(notices.first?.connection)
    }

    func testAStudyIsNotNamedAndNothingComesAfterTheEnd() {
        XCTAssertEqual(plan([source(name: nil, membership: true)]).first?.title, "A study isn’t getting your data")
        XCTAssertTrue(plan([source(membership: true, until: date(12, 20, 0))]).isEmpty)
    }

    // MARK: - What the connections say

    private func server(_ types: [ReminderSource.TypeRecord], isPulsHealth: Bool = false) -> ReminderSource? {
        .server(id: UUID(), name: "Home server", isPulsHealth: isPulsHealth, policy: .standard, types: types)
    }

    func testAServerThatRefusesIsNotHiddenByTypesWithNothingNew() {
        let healthy = ReminderSource.TypeRecord(lastSync: date(12, 18, 15))
        let stuck = ReminderSource.TypeRecord(lastSync: date(12, 10, 9), failedAt: date(12, 18, 15), isRefused: true)
        XCTAssertNil(server([.init()]), "Nothing was ever sent")
        XCTAssertEqual(server([healthy])?.since, date(12, 18, 15))
        XCTAssertEqual(server([healthy, stuck])?.since, date(12, 10, 9))
        XCTAssertEqual(server([healthy, stuck])?.reason, .refused)
    }

    func testAnOutageOfPulsHealthRemindsNobody() {
        var stuck = ReminderSource.TypeRecord(lastSync: date(12, 10, 9), failedAt: date(12, 18, 15))
        XCTAssertEqual(server([stuck], isPulsHealth: true)?.since, date(12, 18, 15))
        XCTAssertEqual(server([stuck])?.since, date(12, 10, 9))
        stuck.isRefused = true
        XCTAssertEqual(server([stuck], isPulsHealth: true)?.since, date(12, 10, 9), "A key that was replaced")
    }

    private func membership(_ change: (inout MemberRecord) -> Void) throws -> ReminderSource? {
        let json = """
            {"business":{"name":"Northside Strength","verified":true},"collection":{"id":"c","title":"t","items":[],
            "workouts":[],"cadence":"ongoing","server":"sync.example.test","reminders":{"afterDays":3,"repeatDays":7}},
            "known":"name","covered":true,"consentVersion":"v1"}
            """
        let invitation = try JSONDecoder.puls.decode(MemberInvitation.self, from: Data(json.utf8))
        var record = MemberRecord(
            MemberApplication(host: "h", code: "c", review: MemberReview(invitation), knownAs: "Rosa"),
            joinedAt: date(12, 10, 9),
            connection: MemberConnection(
                status: "active", sending: true, covered: true, selection: [], agreed: [],
                server: .init(url: URL(string: "https://sync.example.test")!, user: "u", token: "t")))
        record.connection.reminders = invitation.collection.reminders
        change(&record)
        return .membership(record, isOverPlan: false)
    }

    func testABusinessThatNeverGotAnything() throws {
        let checkedIn = date(12, 18, 9)
        let refused = try membership { $0.hasCaughtUp = true; $0.lastCheckIn = checkedIn }
        XCTAssertEqual(refused?.since, date(12, 10, 9), "Checking in does not hide that Health gave nothing")
        XCTAssertEqual(refused?.reason, .healthAccess)
        XCTAssertEqual(refused?.policy, ReminderPolicy(afterDays: 3, repeatDays: 7))
        let failing = try membership { $0.serverError = "unreachable"; $0.lastCheckIn = checkedIn }
        XCTAssertEqual(failing?.since, checkedIn, "The business has to fix that")
        XCTAssertEqual(try membership { _ in }?.since, date(12, 10, 9))
        XCTAssertNil(try membership { $0.pausedAt = checkedIn })
    }

    // MARK: - The model

    func testNothingIsSetUntilEverythingWasRead() async {
        let model = model()
        model.update(servers: [source()])
        await model.work?.value
        XCTAssertTrue(center.sets.isEmpty)
        model.update(memberships: [])
        await model.work?.value
        XCTAssertEqual(center.sets.count, 1)
        XCTAssertEqual(center.asked, [true], "The default asks for nothing on screen")
    }

    func testAShownReminderStaysUntilDataArrives() async {
        let stuck = source(since: date(12, 10, 9))
        let model = model()
        model.update(memberships: [])
        model.update(servers: [stuck])
        await model.work?.value
        XCTAssertEqual(center.sets.last, [])
        XCTAssertEqual(center.kept, [true])
        model.update(servers: [source()])
        await model.work?.value
        XCTAssertEqual(center.kept, [true, false])
    }

    func testAPersonsSettingsLeaveABusinessAlone() async {
        let model = model()
        let gym = source(ReminderPolicy(afterDays: 2), name: "Northside Strength", membership: true)
        model.update(servers: [source()])
        model.update(memberships: [gym])
        model.settings.isOn = false
        await model.work?.value
        XCTAssertEqual(center.sets.last?.map(\.connection), [gym.id])
        model.setMuted(true, gym.id)
        await model.work?.value
        XCTAssertEqual(center.sets.last, [])
        XCTAssertEqual(self.model().muted, [gym.id])
        XCTAssertFalse(self.model().settings.isOn)
    }

    func testComingBackIsAskedOnce() async {
        let model = model()
        model.update(memberships: [])
        model.update(servers: [source()])
        await model.work?.value
        XCTAssertFalse(model.cameDue)
        clock = date(12, 27, 9)
        XCTAssertTrue(model.cameDue)
        model.offerMore()
        XCTAssertTrue(model.offersMore)
        await model.acceptMore()
        XCTAssertEqual(model.settings, ReminderSettings(isOn: true, days: 3, repeatsWeekly: true))
        XCTAssertEqual(center.asked.last, false)
        model.settings.repeatsWeekly = false
        model.offerMore()
        XCTAssertFalse(model.offersMore)
    }

    func testJoiningAsksOnlyWhenItWouldHelp() async {
        let model = model()
        XCTAssertTrue(model.shouldAsk(for: .standard))
        XCTAssertFalse(model.shouldAsk(for: .off))
        await model.allowAlerts()
        XCTAssertFalse(model.shouldAsk(for: .standard))
    }
}
