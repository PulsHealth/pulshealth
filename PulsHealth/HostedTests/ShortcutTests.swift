import AppIntents
import Foundation
import PulsHealthSync
import Testing
@testable import PulsHealth

@MainActor
struct ShortcutTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.firstWeekday = 2
        return calendar
    }

    private func day(_ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    @Test func rangesAreWholeLocalDays() throws {
        // A Wednesday.
        let now = day(12, 16, hour: 15)
        func dates(_ range: ShortcutRange) throws -> [Date?] {
            let dates = try range.dates(from: nil, to: nil, now: now, calendar: calendar)
            return [dates.start, dates.end]
        }
        #expect(try dates(.today) == [day(12, 16), nil])
        #expect(try dates(.yesterday) == [day(12, 15), day(12, 16)])
        #expect(try dates(.last7Days) == [day(12, 9), nil])
        #expect(try dates(.lastWeek) == [day(12, 7), day(12, 14)])
        #expect(try dates(.lastMonth) == [day(11, 1), day(12, 1)])
        #expect(try dates(.allTime) == [nil, nil])
    }

    @Test func customDatesNeedAStartBeforeTheEnd() throws {
        let now = day(12, 16, hour: 15)
        #expect(throws: ShortcutProblem.self) { try ShortcutRange.custom.dates(from: nil, to: nil, now: now) }
        #expect(throws: ShortcutProblem.self) { try ShortcutRange.custom.dates(from: day(12, 2), to: day(12, 1), now: now) }
        let dates = try ShortcutRange.custom.dates(from: day(12, 1, hour: 6), to: day(12, 20), now: now)
        #expect(dates.start == day(12, 1, hour: 6))
        #expect(dates.end == nil)
    }

    @Test func everyChoiceIsFoundAgainByItsID() async throws {
        for type in HealthTypeCatalog.all {
            let entity = RawSamplesEntity(type: type)
            #expect(RawSamplesEntity(id: entity.id)?.types.map(\.identifier) == [type.identifier])
        }
        for group in HealthTypeDescriptor.Group.allCases {
            let types = HealthTypeCatalog.all.filter { $0.group == group }
            #expect(RawSamplesEntity(id: RawSamplesEntity(group: group).id)?.types.count ?? 0 == types.count)
        }
        #expect(RawSamplesEntity(id: "HKNoSuchType") == nil)
    }

    /// A calculation HealthKit doesn't allow ends the app.
    @Test func onlyAllowedAggregatesAreOffered() throws {
        for type in AggregateList.measurementTypes {
            for choice in AggregateEntity.choices(for: type) {
                let config = try #require(AggregateEntity(id: choice.id)?.configs(every: .day, from: .all).first)
                #expect(HealthTypeCatalog.allowedAggregateFunctions(for: type.identifier).contains(config.function))
            }
        }
        #expect(AggregateEntity(id: "HKQuantityTypeIdentifierHeartRate.sum") == nil)
        #expect(AggregateEntity(id: "HKQuantityTypeIdentifierStepCount.average") == nil)
    }

    @Test func theActionAsksForWhatWasChosen() throws {
        let intent = ExportHealthDataIntent()
        let heart = "HKQuantityTypeIdentifierHeartRate", steps = "HKQuantityTypeIdentifierStepCount"
        intent.rawSamples = [heart, heart].compactMap(RawSamplesEntity.init(id:))
        intent.aggregates = [AggregateEntity(steps, .sum), AggregateEntity(steps, .sum), AggregateEntity(heart, .max)]
        intent.interval = .hour
        intent.devices = .watch
        intent.split = .rows100k
        let selection = intent.selection
        #expect(selection.types == [heart])
        #expect(selection.aggregates.count == 2)
        #expect(selection.aggregates.allSatisfy { $0.intervalUnit == .hour && $0.deviceFilter == .watch })
        #expect(intent.csvOptions.rowsPerFile == 100_000)
        #expect(intent.csvOptions.dateFormat == .dateTime)
        #expect(intent.csvOptions.readableTypeNames)
    }

    @Test func aLongExportKeepsMovingAndIsNeverFull() {
        let progress = Progress()
        let steps = ShortcutProgress(progress)
        var last = 0.0
        for _ in 0..<20_000 {
            steps.advance()
            #expect(progress.fractionCompleted > last)
            last = progress.fractionCompleted
        }
        #expect(last < 1)
        #expect(progress.localizedAdditionalDescription == "")
    }

    @Test func oldFilesGoAndNewOnesStay() throws {
        let folder = try ShortcutFiles.makeFolder()
        ShortcutFiles.removeOld()
        #expect(FileManager.default.fileExists(atPath: folder.path))
        ShortcutFiles.removeOld(now: Date().addingTimeInterval(3_700))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }
}
