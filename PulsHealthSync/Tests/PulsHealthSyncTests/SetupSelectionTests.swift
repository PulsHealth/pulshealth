import Foundation
import Testing
@testable import PulsHealthSync

/// The part of a setup link that names the data to send. Like the rest of a
/// pairing link it is untrusted, so what cannot be sent is dropped and counted,
/// and nothing sensitive comes along unless it is named.
@Suite struct SetupSelectionTests {
    private let user = "5ea4d000-0000-4000-8000-000000000001"
    private let steps = "HKQuantityTypeIdentifierStepCount"
    private let weight = "HKQuantityTypeIdentifierBodyMass"
    private let sleep = "HKCategoryTypeIdentifierSleepAnalysis"
    private let workouts = HealthTypeCatalog.workoutIdentifier

    private func selection(_ items: String) throws -> SetupSelection? {
        let link = "puls://pair?url=https%3A%2F%2Fpuls.example.test&token=t&user=\(user)\(items)"
        return try PairingPayload.parse(link).get().selection
    }

    @Test func readsTypesDailyValuesAndWorkoutOptions() throws {
        let selection = try #require(try selection(
            "&types=\(workouts),\(weight)&daily=\(steps)&workouts=enhanced,routes"))
        #expect(selection.rawTypes == [workouts, weight])
        #expect(selection.dailyTypes == [steps])
        #expect(selection.includesEnhancedWorkouts)
        #expect(selection.includesRoutes)
        #expect(selection.unavailableCount == 0)
        #expect(selection.typeIdentifiers == [workouts, weight, steps])
    }

    /// The code `scripts/bootstrap.sh` prints, and any code whose items are
    /// there but empty: nothing to review, so it pairs the way it always has.
    @Test func aPairingCodeHasNoSelection() throws {
        #expect(try selection("") == nil)
        #expect(try selection("&types=&daily=%20,") == nil)
        #expect(try selection("&workouts=routes") == nil, "options alone name no data")
    }

    @Test func routesAndWorkoutDetailHaveToBeAskedFor() throws {
        let plain = try #require(try selection("&types=\(workouts)"))
        #expect(!plain.includesRoutes)
        #expect(!plain.includesEnhancedWorkouts)

        let unknownOption = try #require(try selection("&types=\(workouts)&workouts=everything"))
        #expect(!unknownOption.includesRoutes)

        let withoutWorkouts = try #require(try selection("&types=\(weight)&workouts=enhanced,routes"))
        #expect(!withoutWorkouts.includesRoutes)
        #expect(!withoutWorkouts.includesEnhancedWorkouts)
    }

    /// A misspelled or newer type, and a daily value of a type that has none.
    @Test func whatCannotBeSentIsCountedAndDropped() throws {
        let mixed = try #require(try selection("&types=\(weight),HKNotAType&daily=\(sleep)"))
        #expect(mixed.typeIdentifiers == [weight])
        #expect(mixed.unavailableCount == 2)

        let nothingLeft = try #require(try selection("&types=bodyMass"), "still a setup link, and says so")
        #expect(nothingLeft.typeIdentifiers.isEmpty)
        #expect(nothingLeft.unavailableCount == 1)
    }

    @Test func readsTheKindAndPeriodOfAnAggregate() throws {
        let selection = try #require(try selection(
            "&aggregates=\(weight):max:week,\(steps):sum:hour:watch,\(steps):sum:day"))
        #expect(selection.dailyTypes == [steps], "a daily default is the same however it is written")
        #expect(selection.aggregates.map(\.text).sorted() == ["\(weight):max:week", "\(steps):sum:hour:watch"])
        #expect(selection.typeIdentifiers == [weight, steps])
        #expect(selection.detail(for: weight) == "The highest of each week")
        #expect(selection.detail(for: steps) == "One total a day, and one total an hour from Apple Watch")

        var configuration = SyncConfiguration()
        selection.apply(to: &configuration, keepingSeries: false)
        #expect(configuration.aggregates.count == 3)
        let ids = Set(configuration.aggregates.map(\.id))
        selection.apply(to: &configuration, keepingSeries: true)
        #expect(Set(configuration.aggregates.map(\.id)) == ids)
    }

    /// HealthKit crashes on a sum of weights, and a value a minute never ends.
    @Test(arguments: ["sum:day", "max:minute", "max", "max:day:ipad", "max:day:watch:x", "max:5day", ":", "duration:day"])
    func anAggregateTheAppDoesNotOfferIsDropped(_ rest: String) throws {
        let selection = try #require(try selection("&aggregates=\(weight):\(rest)"))
        #expect(selection.typeIdentifiers.isEmpty)
        #expect(selection.unavailableCount == 1)
    }

    @Test func entriesAreTrimmedAndCountedOnce() throws {
        let selection = try #require(try selection("&types=%20\(weight)%20,,\(weight)&daily=\(weight)"))
        #expect(selection.rawTypes == [weight])
        #expect(selection.typeIdentifiers.count == 1)
        #expect(selection.unavailableCount == 0)
    }

    /// Every type the app syncs can be asked for by the identifier published
    /// in `docs/protocol/catalog.json`.
    @Test func everyCatalogTypeCanBeAskedFor() throws {
        let all = Set(HealthTypeCatalog.all.map(\.identifier))
        let selection = try #require(try selection("&types=\(all.sorted().joined(separator: ","))"))
        #expect(selection.rawTypes == all)
        #expect(selection.unavailableCount == 0)
    }

    // MARK: - Writing it into a configuration

    @Test func replacesTheSelectionThatWasThere() throws {
        let average = try #require(AggregateConfig.dailyDefault(for: weight))
        var configuration = SyncConfiguration(enabledTypes: [sleep], aggregates: [average])
        SetupSelection(rawTypes: [workouts], dailyTypes: [steps], includesEnhancedWorkouts: true)
            .apply(to: &configuration, keepingSeries: false)
        #expect(configuration.enabledTypes == [workouts])
        #expect(configuration.aggregates.map(\.typeIdentifier) == [steps])
        #expect(configuration.aggregates.first?.function == .sum)
        #expect(configuration.includeWorkoutEnhancedData)
        #expect(!configuration.includeWorkoutRoutes)
    }

    /// Opening the same business's link a second time must not send a year of
    /// daily totals again: progress is keyed by the series' id.
    @Test func aSeriesInUseKeepsItsProgress() throws {
        var existing = try #require(AggregateConfig.dailyDefault(for: steps))
        existing.enabled = false
        let request = SetupSelection(dailyTypes: [steps])

        var sameDatabase = SyncConfiguration(aggregates: [existing])
        request.apply(to: &sameDatabase, keepingSeries: true)
        #expect(sameDatabase.aggregates.map(\.id) == [existing.id])
        #expect(sameDatabase.aggregates.first?.enabled == true)

        var otherDatabase = SyncConfiguration(aggregates: [existing])
        request.apply(to: &otherDatabase, keepingSeries: false)
        #expect(otherDatabase.aggregates.count == 1)
        #expect(otherDatabase.aggregates.first?.id != existing.id)
    }

    @Test func workoutOptionsStayWithoutWorkouts() {
        var configuration = SyncConfiguration()
        configuration.includeWorkoutRoutes = true
        SetupSelection(rawTypes: [weight]).apply(to: &configuration, keepingSeries: false)
        #expect(configuration.includeWorkoutRoutes)
    }
}
