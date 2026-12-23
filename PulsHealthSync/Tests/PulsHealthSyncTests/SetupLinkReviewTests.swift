import Foundation
import Testing
@testable import PulsHealthSync

/// The review a setup link has to get through. Continue applies the link and
/// starts sending, so what the screen says about it, and what it writes, is
/// the security boundary, and it is decided here rather than in a view.
@Suite struct SetupLinkReviewTests {
    private let user = "5ea4d000-0000-4000-8000-000000000001"
    private let otherUser = "5ea4d000-0000-4000-8000-000000000002"
    private let steps = "HKQuantityTypeIdentifierStepCount"
    private let weight = "HKQuantityTypeIdentifierBodyMass"
    private let bodyFat = "HKQuantityTypeIdentifierBodyFatPercentage"
    private let workouts = HealthTypeCatalog.workoutIdentifier

    /// Weight, body fat, workouts with everything, and daily steps.
    private var everything: SetupSelection {
        SetupSelection(
            rawTypes: [weight, bodyFat, workouts], dailyTypes: [steps],
            includesEnhancedWorkouts: true, includesRoutes: true)
    }

    private func review(
        _ selection: SetupSelection? = nil, url: String = "https://sync.example.test",
        connections: [SyncConfiguration] = []
    ) throws -> SetupLinkReview {
        let payload = PairingPayload(
            serverURL: URL(string: url)!, token: "s3cr3t-t0ken", userID: user,
            selection: selection ?? everything)
        return try #require(SetupLinkReview(payload: payload, connections: connections))
    }

    /// Everything the screen puts into words.
    private func words(_ review: SetupLinkReview) -> String {
        ([review.serverLabel] + review.privacyNotes + review.notices
            + review.items.flatMap { [$0.name, $0.detail] }).joined(separator: "\n")
    }

    @Test func aPairingCodeHasNothingToReview() {
        let payload = PairingPayload(
            serverURL: URL(string: "https://sync.example.test")!, token: "t", userID: user)
        #expect(SetupLinkReview(payload: payload, connections: []) == nil)
    }

    // MARK: - What it says

    @Test func listsEachTypeWithHowMuchOfItIsSent() throws {
        let review = try review()
        #expect(review.items.map(\.id) == [workouts, bodyFat, weight, steps])
        #expect(review.items.map(\.detail) == [
            "Each workout, with heart rate, pace and splits", "Every reading", "Every reading",
            "One total a day",
        ])
        #expect(review.serverLabel == "sync.example.test")
        #expect(review.notices.isEmpty, "a first, encrypted database is the ordinary case")
    }

    @Test func aTypeSentBothWaysIsOneRow() throws {
        let review = try review(SetupSelection(rawTypes: [weight], dailyTypes: [weight]))
        #expect(review.items.map(\.detail) == ["Every reading, and one average a day"])
    }

    /// The link's words are not the app's: its token and its made-up types
    /// never appear, only how many of them there were.
    @Test func neverRepeatsTheLinksOwnText() throws {
        let link = "puls://pair?url=https://sync.example.test&token=s3cr3t-t0ken&user=\(user)"
            + "&types=\(weight),Verified%20by%20Apple&daily=AlsoNotAType"
        let payload = try PairingPayload.parse(link).get()
        let review = try #require(SetupLinkReview(payload: payload, connections: []))
        #expect(!words(review).contains("Verified"))
        #expect(!words(review).contains("s3cr3t"))
        #expect(review.notices == ["2 items in this link can’t be sent from this iPhone and are left out."])
    }

    @Test func oneMoreServerIsNothingToWarnAbout() throws {
        let review = try review(connections: ["mine", "work"].map {
            SyncConfiguration(serverURL: URL(string: "https://\($0).example.test"), userID: otherUser)
        })
        #expect(!review.keepsConnection)
        #expect(!review.isSecondUser)
        #expect(review.notices.isEmpty)
    }

    @Test func tellsTheSameServerFromAnotherUserOnIt() throws {
        let url = URL(string: "https://sync.example.test")
        let mine = SyncConfiguration(serverURL: URL(string: "https://mine.example.test"), userID: user)
        let same = try review(connections: [
            mine, SyncConfiguration(serverURL: url, userID: otherUser), SyncConfiguration(serverURL: url, userID: user),
        ])
        #expect(same.keepsConnection)
        #expect(!same.isSecondUser)
        #expect(same.notices.first?.contains("replaces its saved token") == true)

        let other = try review(connections: [mine, SyncConfiguration(serverURL: url, userID: otherUser)])
        #expect(!other.keepsConnection)
        #expect(other.isSecondUser)
        #expect(other.notices.first?.contains("as a different user") == true)
        #expect(other.notices.first?.contains(PairingConfirmation.storedOnce) == true)
    }

    @Test func saysWhenTheConnectionIsNotEncrypted() throws {
        let review = try review(url: "http://192.168.1.20:8080")
        #expect(review.isUnencrypted)
        #expect(review.notices.contains { $0.contains("not encrypted") })
    }

    // MARK: - What can be switched off

    @Test func aTypeSwitchedOffIsNotSent() throws {
        var review = try review()
        review.set(bodyFat, included: false)
        review.set("HKQuantityTypeIdentifierHeartRate", included: true)
        #expect(!review.includes(bodyFat))
        #expect(review.selection.typeIdentifiers == [weight, workouts, steps], "and nothing can be added")
        review.set(bodyFat, included: true)
        #expect(review.selection == everything)
    }

    @Test func routesGoWithoutTheWorkoutsButNotTheOtherWayRound() throws {
        var review = try review()
        #expect(review.offersRoutes)
        review.includesRoutes = false
        #expect(review.selection.rawTypes.contains(workouts))
        #expect(review.selection.includesEnhancedWorkouts)
        #expect(!review.selection.includesRoutes)

        review.includesRoutes = true
        review.set(workouts, included: false)
        #expect(!review.offersRoutes)
        #expect(!review.selection.includesRoutes)
    }

    @Test func routesTheLinkDidNotAskForCannotBeSwitchedOn() throws {
        var review = try review(SetupSelection(rawTypes: [workouts]))
        #expect(!review.offersRoutes)
        review.includesRoutes = true
        #expect(!review.selection.includesRoutes)
    }

    @Test func theFreePlanLimitsHowManyTypesContinue() throws {
        let types = Set(HealthTypeCatalog.all.prefix(7).map(\.identifier))
        var review = try review(SetupSelection(rawTypes: types))
        #expect(review.typesOverLimit(.free) == 2)
        #expect(!review.canContinue(.free))
        #expect(review.canContinue(.unrestricted))
        for type in types.sorted().prefix(2) { review.set(type, included: false) }
        #expect(review.canContinue(.free))

        // Five in all, whichever server they go to.
        var policy = SyncAccessPolicy.free
        policy.typesElsewhere = [types.sorted()[2], "HKQuantityTypeIdentifierUVExposure"]
        #expect(review.typesOverLimit(policy) == 1)
        #expect(!review.canContinue(policy))
    }

    /// The person can only do something about it here if it is something the
    /// link adds, so that is all it asks to switch off.
    @Test func saysWhatToSwitchOffForTheFreePlan() throws {
        let six = HealthTypeCatalog.all.prefix(6).map(\.identifier)
        #expect(try review().limitNotice(.free) == nil)
        #expect(try review(SetupSelection(rawTypes: Set(six))).limitNotice(.unrestricted) == nil)
        #expect(try review(SetupSelection(rawTypes: Set(six))).limitNotice(.free)
            == "The Free plan sends up to 5 types. Switch off 1 to continue.")

        let two = try review(SetupSelection(rawTypes: Set(six.prefix(2))))
        var policy = SyncAccessPolicy.free
        policy.typesElsewhere = Set(six.suffix(4))
        #expect(two.limitNotice(policy)
            == "The Free plan sends up to 5 types across all your servers. Switch off 1 to continue.")
        policy.typesElsewhere = Set(six.suffix(5))
        #expect(two.limitNotice(policy)
            == "The Free plan sends up to 5 types across all your servers. Switch off 1 that your other servers don’t send.")
        policy.typesElsewhere = Set(six)
        #expect(two.limitNotice(policy)
            == "The Free plan sends up to 5 types across all your servers, and your other servers already send 6.")
    }

    /// On Free the review opens with five that can continue. The person may
    /// swap them, and gets the rest with Pro without losing a choice of theirs.
    @Test func startsWithWhatThePlanAllows() throws {
        let heart = "HKQuantityTypeIdentifierHeartRate", sleep = "HKCategoryTypeIdentifierSleepAnalysis"
        let height = "HKQuantityTypeIdentifierHeight", flights = "HKQuantityTypeIdentifierFlightsClimbed"
        let asked: Set<String> = [workouts, steps, heart, sleep, weight, height, flights]
        let started = try review(SetupSelection(rawTypes: asked))
        var fitted = started
        fitted.fit(to: .free)
        #expect(fitted.selection.typeIdentifiers == [workouts, steps, heart, sleep, weight])
        #expect(fitted.canContinue(.free))
        #expect(fitted.planNotice == "Free sends 5 of these 7")
        #expect(Set(fitted.items.prefix(5).map(\.id)) == fitted.selection.typeIdentifiers)

        fitted.set(weight, included: false)
        fitted.set(height, included: true)
        #expect(fitted.canContinue(.free))
        fitted.fit(to: .unrestricted)
        #expect(fitted.selection.typeIdentifiers == asked.subtracting([weight]))
        #expect(fitted.planNotice == nil)

        // Within the plan, nothing is chosen for the person.
        let within = try review()
        fitted = within
        fitted.fit(to: .free)
        #expect(fitted == within)

        // A type another server gets already is not one more.
        var policy = SyncAccessPolicy.free
        policy.typesElsewhere = [height, flights, bodyFat]
        fitted = started
        fitted.fit(to: policy)
        #expect(fitted.selection.typeIdentifiers == [height, flights, workouts, steps])
        #expect(fitted.canContinue(policy))

        // No room at all: nothing to start with, and no advice that cannot help.
        policy.typesElsewhere = Set(HealthTypeCatalog.all.map(\.identifier).filter { !asked.contains($0) }.prefix(5))
        fitted = started
        fitted.fit(to: policy)
        #expect(fitted == started)
        #expect(fitted.limitNotice(policy)
            == "The Free plan sends up to 5 types across all your servers, and your other servers already send 5.")
    }

    @Test func nothingLeftToSendCannotContinue() throws {
        var review = try review(SetupSelection(rawTypes: [weight]))
        review.set(weight, included: false)
        #expect(!review.canContinue(.unrestricted))
        #expect(!(try self.review(SetupSelection(unavailableCount: 3)).canContinue(.unrestricted)))
    }

    /// The configuration can change under a review that is waiting its turn.
    @Test func followsTheConfigurationAndKeepsTheChoices() throws {
        var waiting = try review()
        waiting.set(weight, included: false)
        waiting.includesRoutes = false
        let updated = waiting.updated(connections: [SyncConfiguration(
            serverURL: URL(string: "https://sync.example.test"), userID: user)])
        #expect(updated.id == waiting.id)
        #expect(updated.keepsConnection)
        #expect(updated.selection == waiting.selection)
    }

    // MARK: - Continue

    /// The profile was entered for another database. A link must not carry
    /// someone's name, e-mail or date of birth to a server that never asked.
    @Test func aNewServerGetsTheRequestAndNotTheProfile() throws {
        var configuration = SyncConfiguration(
            enabledTypes: ["HKQuantityTypeIdentifierHeartRate"],
            startDate: Date(timeIntervalSince1970: 1_500_000_000),
            serverURL: URL(string: "https://mine.example.test"), authToken: "mine", userID: otherUser)
        configuration.userName = "Test Person"
        configuration.userEmail = "person@example.test"
        configuration.batchSize = 321
        let review = try review(connections: [configuration])
        review.commit(to: &configuration)

        #expect(configuration.isSetUpByLink)
        #expect(configuration.serverURL == URL(string: "https://sync.example.test"))
        #expect(configuration.authToken == "s3cr3t-t0ken")
        #expect(configuration.userID == user)
        #expect(configuration.enabledTypes == [weight, bodyFat, workouts])
        #expect(configuration.aggregates.map(\.typeIdentifier) == [steps])
        #expect(configuration.includeWorkoutEnhancedData)
        #expect(configuration.includeWorkoutRoutes)
        #expect(configuration.startDate == review.startDate, "the date on screen, not the old database's")
        #expect(configuration.userProfilePayload.isEmpty)
        #expect(configuration.batchSize == 321, "settings that are not the link's stay")
    }

    @Test func theDatabaseInUseKeepsItsProfileAndStartDate() throws {
        let start = Date(timeIntervalSince1970: 1_500_000_000)
        var configuration = SyncConfiguration(
            startDate: start, serverURL: URL(string: "https://sync.example.test"),
            authToken: "old", userID: user)
        configuration.userName = "Test Person"
        let review = try review(connections: [configuration])
        review.commit(to: &configuration)
        #expect(!configuration.isSetUpByLink, "the person set this one up")
        #expect(configuration.authToken == "s3cr3t-t0ken")
        #expect(configuration.startDate == start)
        #expect(configuration.userName == "Test Person")
        #expect(!review.privacyNotes.contains { $0.contains("not sent") }, "it may have been sent before")
    }

    @Test func onlyAFailedTestIsAProblem() {
        #expect(SetupLinkReview.problem(for: .okNoCapabilities) == nil)
        let failures: [ConnectionTestResult] = [
            .tokenRejected, .userMismatch(userID: user), .unsupportedProtocol(supportedVersions: [9]),
            .unreachable("offline"), .serverError(status: 500),
        ]
        for failure in failures {
            let problem = SetupLinkReview.problem(for: failure)
            #expect(problem != nil)
            #expect(problem?.contains(user) != true)
        }
    }
}
