@testable import PulsHealthShare
import PulsHealthSync
import XCTest

/// The app from a typed code to its answers, against `PreviewBusiness`.
@MainActor
final class ShareTests: XCTestCase {
    private let directory = URL.temporaryDirectory.appending(path: "Share-\(UUID().uuidString)", directoryHint: .isDirectory)
    private var models: [MembershipModel] = []

    override func setUp() async throws { PreviewBusiness.reset() }

    override func tearDown() async throws {
        for _ in 0..<1_200 where models.contains(where: { !$0.syncing.isEmpty }) { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(models.allSatisfy(\.syncing.isEmpty), "Every sync ends")
        models = []
        try? FileManager.default.removeItem(at: directory)
    }

    private func model() -> MembershipModel {
        let model = MembershipModel(
            directory: directory, tokens: PreviewBusiness.tokens, client: PreviewBusiness.client, receivesInbox: true,
            recentHealth: PreviewBusiness.recentHealth)
        models.append(model)
        return model
    }

    private func wait(_ what: String, until condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(condition(), what)
    }

    private func joined(_ model: MembershipModel) async throws -> UUID {
        guard case .member(let link) = try IncomingCode("preview-gym") else { throw CancellationError() }
        model.open(link)
        try await wait("The invitation is read") { model.offer?.state != .loading }
        let hasJoined = await model.join(as: "Rosa Klein") { _ in }
        XCTAssertTrue(hasJoined)
        let id = try XCTUnwrap(model.connections.first?.id)
        try await wait("The inbox is there") { model.connections.first?.openRounds().count == 2 }
        return id
    }

    func testEveryWayToWriteAnInvitation() throws {
        let link = MemberLink.join(host: "app.pulshealth.com", code: "7KQ2M4XY")
        for text in [
            "7KQ2M4XY", " 7kq2-m4xy ", "pulsshare://join?code=7KQ2M4XY&host=app.pulshealth.com",
            "puls://join?code=7KQ2M4XY&host=app.pulshealth.com",
            "Hi Rosa, join here:\nhttps://app.pulshealth.com/join/7KQ2M4XY",
        ] {
            XCTAssertEqual(try IncomingCode(text), .member(link), text)
        }
        for text in ["", "7KQ2", "https://example.com/join/7KQ2M4XY", "puls://pair?url=https://example.com&token=x"] {
            XCTAssertThrowsError(try IncomingCode(text), text)
        }
        XCTAssertThrowsError(try IncomingCode("pulsshare://join?code=7KQ2M4XY&host=example.com")) {
            guard case .unusable? = $0 as? IncomingCode.Failure else { return XCTFail("\($0)") }
        }
    }

    /// With the app installed, iOS hands it the web address itself
    /// (`associated-domains` in project.yml), not the `pulsshare://` link.
    func testAWebAddressOpensWhatItsLinkWould() async throws {
        let app = AppModel(memberships: model(), directory: directory.appending(path: "HealthAccess"))
        for other in ["https://example.com/join/7KQ2M4XY", "https://app.pulshealth.com/account"] {
            await app.open(try XCTUnwrap(URL(string: other)))
        }
        XCTAssertNil(app.memberships.offer)
        XCTAssertNil(app.linkProblem)
        await app.open(try XCTUnwrap(URL(string: "https://app.pulshealth.com/join/7KQ2M4XY")))
        XCTAssertEqual(app.memberships.offer?.code, "7KQ2M4XY")
        app.memberships.close()
    }

    /// A help link opens the app that checked in like this.
    func testItChecksInAsShare() throws {
        let version = try XCTUnwrap(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
        XCTAssertEqual(MembershipModel.appVersion(ofShare: true), "Share \(version)")
        XCTAssertEqual(MembershipModel.appVersion(ofShare: false), version)
    }

    func testTheSchemeIsRegistered() throws {
        let types = try XCTUnwrap(Bundle.main.infoDictionary?["CFBundleURLTypes"] as? [[String: Any]])
        XCTAssertEqual(types.compactMap { $0["CFBundleURLSchemes"] as? [String] }, [[MemberLink.shareScheme]])
        XCTAssertEqual(AppName.current, "PulsHealth Share")
    }

    func testMessagesAnswersAndARequest() async throws {
        let model = model()
        let id = try await joined(model)
        func record() throws -> MemberRecord { try XCTUnwrap(model.connections.first { $0.id == id }) }
        XCTAssertEqual(try record().unreadMessages.count, 2)
        XCTAssertEqual(try record().newInInbox, 5, "With two surveys and a request")
        await model.markMessagesRead(id)
        try await wait("Read") { model.connections.first?.unreadMessages.isEmpty == true }

        let round = try XCTUnwrap(try record().openRounds().first { $0.about == nil })
        var draft = SurveyDraft(questions: round.survey.questions)
        draft.choose("7", round.survey.questions[0])
        draft.choose("OK", round.survey.questions[3])
        await model.send(SurveyAnswers(round, person: "Rosa Klein", answers: draft.answers), in: id)
        XCTAssertEqual(PreviewBusiness.surveyAnswers.count, 1)
        try await wait("Answered") { model.connections.first?.openRounds().count == 1 }
        XCTAssertEqual(try record().doneRounds.map(\.title), ["Weekly reflection"])

        let request = try XCTUnwrap(try record().openRequest)
        await model.answer(request, selection: request.items.map(\.key), in: id)
        XCTAssertNil(model.problem)
        try await wait("Shared") { model.connections.first?.openRequest == nil }
        XCTAssertTrue(try record().selection.rawTypes.contains("HKCategoryTypeIdentifierSleepAnalysis"))
    }

    func testAnAnswerFromTheLockedScreen() async throws {
        let model = model()
        let id = try await joined(model)
        let app = AppModel(
            memberships: model, directory: directory.appending(path: "access"),
            defaults: try XCTUnwrap(UserDefaults(suiteName: "ShareTests-lock")))
        defer { UserDefaults().removePersistentDomain(forName: "ShareTests-lock") }
        let round = try XCTUnwrap(model.connections.first?.openRounds().first { $0.about != nil })
        let about = String(decoding: try JSONEncoder().encode(round.about), as: UTF8.self)
        let info = ["membership": id.uuidString, "survey": round.survey.id, "round": round.name, "about": about]
        await app.answer("Terrible", info: info)
        XCTAssertTrue(PreviewBusiness.surveyAnswers.isEmpty, "Not one of the answers")
        await app.answer("Good", info: info)
        await app.answer("Hard", info: info)
        XCTAssertEqual(PreviewBusiness.surveyAnswers.count, 1, "Once is enough")
        let sent = try XCTUnwrap(PreviewBusiness.surveyAnswers.first)
        XCTAssertEqual((sent["about"] as? [String: Any])?["name"] as? String, "running")
        XCTAssertFalse(PreviewBusiness.requests.contains { $0.hasSuffix("/done") }, "PulsHealth is not told")
    }

    func testOneTapIsOfferedOnlyWhenItIsEnough() async throws {
        let model = model()
        _ = try await joined(model)
        let record = try XCTUnwrap(model.connections.first)
        let run = try XCTUnwrap(record.openRounds().first { $0.about != nil })
        XCTAssertEqual(run.survey.quickOptions, ["Easy", "Good", "Hard"])
        XCTAssertNil(record.openRounds().first { $0.about == nil }?.survey.quickOptions, "It needs a scale and a choice")
        XCTAssertEqual(record.logCards.map(\.title), ["Pain or injury", "Energy today"])
        XCTAssertNil(record.logCards[0].quickOptions)
        XCTAssertNotEqual(SurveyRound(logging: record.logCards[0]).name, SurveyRound(logging: record.logCards[0]).name)
        XCTAssertEqual(SurveyOccasion.activity("traditionalStrengthTraining"), "Traditional strength training")
        XCTAssertEqual(run.about?.words?.hasPrefix("Running, "), true)
    }

    func testHomeSaysSoWhenSendingEndedWithNothing() async throws {
        let model = model()
        let id = try await joined(model)
        try await wait("The first try ends") { model.tried.contains(id) && model.syncing.isEmpty }
        let record = try XCTUnwrap(model.connections.first)
        func status(isSyncing: Bool, hasTried: Bool) -> StatusCard.Status {
            StatusCard.status(record, isSyncing: isSyncing, hasTried: hasTried, policy: .free)
        }
        XCTAssertNil(record.lastSent)
        XCTAssertTrue([.stuck, .nothing].contains(status(isSyncing: false, hasTried: true)))
        XCTAssertFalse(record.itemsToCheck.isEmpty, "The guide has something to say")
        if !record.hasCaughtUp { XCTAssertEqual(status(isSyncing: false, hasTried: false), .waiting) }
    }

    func testNotificationsNameNothingAndComeOnce() async throws {
        @MainActor final class Center: NewsCenter {
            var shown: [News] = [], coming: [News] = []
            func show(_ news: [News]) async { shown += news }
            func replaceComing(with news: [News]) async { coming = news }
        }
        let model = model()
        _ = try await joined(model)
        let center = Center()
        let name = "ShareTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let news = InboxNews(center: center, defaults: defaults)
        news.update(model.connections, isActive: false)
        news.update(model.connections, isActive: false)
        await news.work?.value
        XCTAssertEqual(center.shown.map(\.body), [
            "You have a new message.", "You’re asked to share something more.", "How did it feel?", "You have questions to answer.",
        ], "Only a question that the business allows there is shown")
        let question = try XCTUnwrap(center.shown.compactMap(\.question).first)
        XCTAssertEqual(question.options, ["Easy", "Good", "Hard"])
        XCTAssertEqual(center.shown.filter { $0.question != nil }.count, 1)
        XCTAssertEqual(Set(center.shown.map(\.title)), ["Northside Strength"])
        XCTAssertEqual(center.coming.count, 1)
        // The coming round opens: iOS shows what was set, and the app adds nothing.
        let later = InboxNewsPlan.news(for: model.connections, now: Date().addingTimeInterval(8 * 86_400))
        XCTAssertTrue(later.contains { $0.id == center.coming[0].id && $0.date == nil })
        news.update(model.connections, isActive: false, now: Date().addingTimeInterval(8 * 86_400))
        await news.work?.value
        XCTAssertEqual(center.shown.count, 4)
    }

    func testANumberIsReadAsThePersonWritesIt() {
        let german = Locale(identifier: "de_DE"), english = Locale(identifier: "en_US")
        XCTAssertEqual(SurveyDraft.number("82,5", locale: german), 82.5)
        XCTAssertEqual(SurveyDraft.number("82.5", locale: english), 82.5)
        XCTAssertNil(SurveyDraft.number("1.082,5", locale: german), "Rather asked again than read wrong")
        XCTAssertNil(SurveyDraft.number("", locale: english))
        // Arabic digits, whatever the iPhone is set to.
        for region in ["ar_SA", "ar_AE", "en_US"] {
            XCTAssertEqual(SurveyDraft.number("٨٢٫٥", locale: Locale(identifier: region)), 82.5, region)
            XCTAssertEqual(SurveyDraft.number("٨٢", locale: Locale(identifier: region)), 82, region)
        }
    }

    func testThisAppNeverMentionsAPlan() {
        for text in [
            MemberPlan.tooMany(limit: 5, excess: 2), MemberPlan.uncovered("Northside", limit: 5),
        ] {
            XCTAssertFalse(text.localizedCaseInsensitiveContains("plan") || text.contains("Pro"), text)
        }
    }
}
