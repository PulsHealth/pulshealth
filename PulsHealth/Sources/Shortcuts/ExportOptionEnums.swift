import AppIntents
import Foundation
import PulsHealthSync

// The choices of the export actions. Shortcuts needs them in the app itself and
// their texts written out, so they repeat the package's own.

/// The Export tab's ranges, and those a shortcut that runs by itself needs.
enum ShortcutRange: String, AppEnum {
    case today, yesterday, last7Days, last30Days, last90Days, lastYear, lastWeek, lastMonth, allTime, custom

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Date Range"
    static let caseDisplayRepresentations: [ShortcutRange: DisplayRepresentation] = [
        .today: "Today",
        .yesterday: "Yesterday",
        .last7Days: "Last 7 days",
        .last30Days: "Last 30 days",
        .last90Days: "Last 90 days",
        .lastYear: "Last 12 months",
        .lastWeek: "Last calendar week",
        .lastMonth: "Last calendar month",
        .allTime: "All time",
        .custom: "Custom dates",
    ]

    /// Earliest start and exclusive end; nil is all time and now. Whole local
    /// days, as on the Export tab (`ExportRange.startDate`); custom dates count
    /// to the minute.
    func dates(
        from start: Date?, to end: Date?, now: Date = Date(), calendar: Calendar = .current
    ) throws -> (start: Date?, end: Date?) {
        let today = calendar.startOfDay(for: now)
        func daysAgo(_ days: Int) -> Date? { calendar.date(byAdding: .day, value: -days, to: today) }
        func previous(_ unit: Calendar.Component) -> (Date?, Date?) {
            guard let current = calendar.dateInterval(of: unit, for: now)?.start else { return (nil, nil) }
            return (calendar.date(byAdding: unit, value: -1, to: current), current)
        }
        switch self {
        case .today: return (today, nil)
        case .yesterday: return (daysAgo(1), today)
        case .last7Days: return (daysAgo(7), nil)
        case .last30Days: return (ExportRange.last30Days.startDate(now: now, calendar: calendar), nil)
        case .last90Days: return (ExportRange.last90Days.startDate(now: now, calendar: calendar), nil)
        case .lastYear: return (ExportRange.lastYear.startDate(now: now, calendar: calendar), nil)
        case .lastWeek: return previous(.weekOfYear)
        case .lastMonth: return previous(.month)
        case .allTime: return (nil, nil)
        case .custom:
            guard let start else { throw ShortcutProblem(String(localized: "Choose a start date.")) }
            guard start < end ?? now else { throw ShortcutProblem(String(localized: "The start date has to be before the end date.")) }
            return (start, end.flatMap { $0 < now ? $0 : nil })
        }
    }
}

enum ShortcutFormat: String, AppEnum {
    case csv, json, jsonl

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "File Format"
    static let caseDisplayRepresentations: [ShortcutFormat: DisplayRepresentation] = [
        .csv: "CSV", .json: "JSON", .jsonl: "JSONL",
    ]

    var format: ExportFormat {
        switch self {
        case .csv: .csv
        case .json: .json
        case .jsonl: .jsonl
        }
    }
}

enum ShortcutInterval: String, AppEnum {
    case hour, day, week, month

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Interval"
    static let caseDisplayRepresentations: [ShortcutInterval: DisplayRepresentation] = [
        .hour: "Hourly", .day: "Daily", .week: "Weekly", .month: "Monthly",
    ]

    var unit: AggregateIntervalUnit {
        switch self {
        case .hour: .hour
        case .day: .day
        case .week: .week
        case .month: .month
        }
    }
}

enum ShortcutDevices: String, AppEnum {
    case all, watch, iphone

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Devices"
    static let caseDisplayRepresentations: [ShortcutDevices: DisplayRepresentation] = [
        .all: "All Devices", .watch: "Apple Watch Only", .iphone: "iPhone Only",
    ]

    var filter: AggregateDeviceFilter {
        switch self {
        case .all: .all
        case .watch: .watch
        case .iphone: .iphone
        }
    }
}

enum ShortcutLayout: String, AppEnum {
    case datasets, dataTypes, combined, dailySummary

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Layout"
    static let caseDisplayRepresentations: [ShortcutLayout: DisplayRepresentation] = [
        .datasets: "Separate datasets",
        .dataTypes: "One file per data type",
        .combined: "One combined table",
        .dailySummary: "Daily summary",
    ]

    var layout: ExportCSVLayout {
        switch self {
        case .datasets: .datasets
        case .dataTypes: .dataTypes
        case .combined: .combined
        case .dailySummary: .dailySummary
        }
    }
}

enum ShortcutDateFormat: String, AppEnum {
    case dateTime, unixMilliseconds, iso8601

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Dates"
    static let caseDisplayRepresentations: [ShortcutDateFormat: DisplayRepresentation] = [
        .dateTime: "Date and time", .unixMilliseconds: "Unix timestamp", .iso8601: "ISO 8601",
    ]

    var format: ExportCSVDateFormat {
        switch self {
        case .dateTime: .dateTime
        case .unixMilliseconds: .unixMilliseconds
        case .iso8601: .iso8601
        }
    }
}

enum ShortcutSplit: String, AppEnum {
    case off, rows100k, rows1M

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Split Large Tables"
    static let caseDisplayRepresentations: [ShortcutSplit: DisplayRepresentation] = [
        .off: "Off", .rows100k: "100,000 rows", .rows1M: "1,000,000 rows",
    ]

    var rows: Int? {
        switch self {
        case .off: nil
        case .rows100k: 100_000
        case .rows1M: 1_000_000
        }
    }
}

enum ShortcutWorkouts: String, AppEnum {
    case latest, range

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Workouts"
    static let caseDisplayRepresentations: [ShortcutWorkouts: DisplayRepresentation] = [
        .latest: "Latest workout", .range: "All workouts",
    ]
}

enum ShortcutWorkoutFormat: String, AppEnum {
    case activityFile, allData

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Workout Format"
    static let caseDisplayRepresentations: [ShortcutWorkoutFormat: DisplayRepresentation] = [
        .activityFile: DisplayRepresentation(title: "GPX file", subtitle: "TCX without a route. For Strava, Garmin and others."),
        .allData: DisplayRepresentation(title: "All workout data", subtitle: "ZIP with CSV and JSON"),
    ]
}
