import Foundation

// What an aggregate is called. Every phrase is written out whole, since a
// language may need another word order or ending for each function and unit;
// a new function or unit adds its own.

public extension AggregateConfig {
    /// The config in plain words: "Daily total", "Hourly average", "Daily
    /// maximum · Apple Watch", "Latest each day", "Average every 5 minutes".
    var label: String { onDevice(String(localized: name)) }

    /// `label` in English, for a log.
    var logLabel: String { onDevice(name.english) }

    /// How much of a type this is, to someone asked for it: "one total a day",
    /// "the highest of each hour from Apple Watch".
    var amount: String {
        let base = String(localized: baseAmount)
        return switch deviceFilter {
        case .all: base
        case .watch:
            String(
                localized: "\(base) from Apple Watch", bundle: .module,
                comment: "The placeholder is an amount of data, such as: one total a day")
        case .iphone:
            String(
                localized: "\(base) from iPhone", bundle: .module,
                comment: "The placeholder is an amount of data, such as: one total a day")
        }
    }

    /// Product names, so the same in every language.
    private func onDevice(_ name: String) -> String {
        switch deviceFilter {
        case .all: name
        case .watch: "\(name) · Apple Watch"
        case .iphone: "\(name) · iPhone"
        }
    }

    private var name: LocalizedStringResource {
        switch (function, intervalUnit, intervalValue == 1) {
        case (.sum, .minute, true):
            LocalizedStringResource("Total every minute", bundle: .package, comment: "Name of an aggregate: the total of the readings of each interval")
        case (.sum, .minute, false):
            LocalizedStringResource("Total every \(intervalValue) minutes", bundle: .package, comment: "Name of an aggregate: the total of the readings of each interval")
        case (.sum, .hour, true):
            LocalizedStringResource("Hourly total", bundle: .package, comment: "Name of an aggregate: the total of the readings of each interval")
        case (.sum, .hour, false):
            LocalizedStringResource("Total every \(intervalValue) hours", bundle: .package, comment: "Name of an aggregate: the total of the readings of each interval")
        case (.sum, .day, true):
            LocalizedStringResource("Daily total", bundle: .package, comment: "Name of an aggregate: the total of the readings of each interval")
        case (.sum, .day, false):
            LocalizedStringResource("Total every \(intervalValue) days", bundle: .package, comment: "Name of an aggregate: the total of the readings of each interval")
        case (.sum, .week, true):
            LocalizedStringResource("Weekly total", bundle: .package, comment: "Name of an aggregate: the total of the readings of each interval")
        case (.sum, .week, false):
            LocalizedStringResource("Total every \(intervalValue) weeks", bundle: .package, comment: "Name of an aggregate: the total of the readings of each interval")
        case (.sum, .month, true):
            LocalizedStringResource("Monthly total", bundle: .package, comment: "Name of an aggregate: the total of the readings of each interval")
        case (.sum, .month, false):
            LocalizedStringResource("Total every \(intervalValue) months", bundle: .package, comment: "Name of an aggregate: the total of the readings of each interval")
        case (.average, .minute, true):
            LocalizedStringResource("Average every minute", bundle: .package, comment: "Name of an aggregate: the average of the readings of each interval")
        case (.average, .minute, false):
            LocalizedStringResource("Average every \(intervalValue) minutes", bundle: .package, comment: "Name of an aggregate: the average of the readings of each interval")
        case (.average, .hour, true):
            LocalizedStringResource("Hourly average", bundle: .package, comment: "Name of an aggregate: the average of the readings of each interval")
        case (.average, .hour, false):
            LocalizedStringResource("Average every \(intervalValue) hours", bundle: .package, comment: "Name of an aggregate: the average of the readings of each interval")
        case (.average, .day, true):
            LocalizedStringResource("Daily average", bundle: .package, comment: "Name of an aggregate: the average of the readings of each interval")
        case (.average, .day, false):
            LocalizedStringResource("Average every \(intervalValue) days", bundle: .package, comment: "Name of an aggregate: the average of the readings of each interval")
        case (.average, .week, true):
            LocalizedStringResource("Weekly average", bundle: .package, comment: "Name of an aggregate: the average of the readings of each interval")
        case (.average, .week, false):
            LocalizedStringResource("Average every \(intervalValue) weeks", bundle: .package, comment: "Name of an aggregate: the average of the readings of each interval")
        case (.average, .month, true):
            LocalizedStringResource("Monthly average", bundle: .package, comment: "Name of an aggregate: the average of the readings of each interval")
        case (.average, .month, false):
            LocalizedStringResource("Average every \(intervalValue) months", bundle: .package, comment: "Name of an aggregate: the average of the readings of each interval")
        case (.min, .minute, true):
            LocalizedStringResource("Minimum every minute", bundle: .package, comment: "Name of an aggregate: the lowest reading of each interval")
        case (.min, .minute, false):
            LocalizedStringResource("Minimum every \(intervalValue) minutes", bundle: .package, comment: "Name of an aggregate: the lowest reading of each interval")
        case (.min, .hour, true):
            LocalizedStringResource("Hourly minimum", bundle: .package, comment: "Name of an aggregate: the lowest reading of each interval")
        case (.min, .hour, false):
            LocalizedStringResource("Minimum every \(intervalValue) hours", bundle: .package, comment: "Name of an aggregate: the lowest reading of each interval")
        case (.min, .day, true):
            LocalizedStringResource("Daily minimum", bundle: .package, comment: "Name of an aggregate: the lowest reading of each interval")
        case (.min, .day, false):
            LocalizedStringResource("Minimum every \(intervalValue) days", bundle: .package, comment: "Name of an aggregate: the lowest reading of each interval")
        case (.min, .week, true):
            LocalizedStringResource("Weekly minimum", bundle: .package, comment: "Name of an aggregate: the lowest reading of each interval")
        case (.min, .week, false):
            LocalizedStringResource("Minimum every \(intervalValue) weeks", bundle: .package, comment: "Name of an aggregate: the lowest reading of each interval")
        case (.min, .month, true):
            LocalizedStringResource("Monthly minimum", bundle: .package, comment: "Name of an aggregate: the lowest reading of each interval")
        case (.min, .month, false):
            LocalizedStringResource("Minimum every \(intervalValue) months", bundle: .package, comment: "Name of an aggregate: the lowest reading of each interval")
        case (.max, .minute, true):
            LocalizedStringResource("Maximum every minute", bundle: .package, comment: "Name of an aggregate: the highest reading of each interval")
        case (.max, .minute, false):
            LocalizedStringResource("Maximum every \(intervalValue) minutes", bundle: .package, comment: "Name of an aggregate: the highest reading of each interval")
        case (.max, .hour, true):
            LocalizedStringResource("Hourly maximum", bundle: .package, comment: "Name of an aggregate: the highest reading of each interval")
        case (.max, .hour, false):
            LocalizedStringResource("Maximum every \(intervalValue) hours", bundle: .package, comment: "Name of an aggregate: the highest reading of each interval")
        case (.max, .day, true):
            LocalizedStringResource("Daily maximum", bundle: .package, comment: "Name of an aggregate: the highest reading of each interval")
        case (.max, .day, false):
            LocalizedStringResource("Maximum every \(intervalValue) days", bundle: .package, comment: "Name of an aggregate: the highest reading of each interval")
        case (.max, .week, true):
            LocalizedStringResource("Weekly maximum", bundle: .package, comment: "Name of an aggregate: the highest reading of each interval")
        case (.max, .week, false):
            LocalizedStringResource("Maximum every \(intervalValue) weeks", bundle: .package, comment: "Name of an aggregate: the highest reading of each interval")
        case (.max, .month, true):
            LocalizedStringResource("Monthly maximum", bundle: .package, comment: "Name of an aggregate: the highest reading of each interval")
        case (.max, .month, false):
            LocalizedStringResource("Maximum every \(intervalValue) months", bundle: .package, comment: "Name of an aggregate: the highest reading of each interval")
        case (.mostRecent, .minute, true):
            LocalizedStringResource("Latest each minute", bundle: .package, comment: "Name of an aggregate: the last reading of each interval")
        case (.mostRecent, .minute, false):
            LocalizedStringResource("Latest every \(intervalValue) minutes", bundle: .package, comment: "Name of an aggregate: the last reading of each interval")
        case (.mostRecent, .hour, true):
            LocalizedStringResource("Latest each hour", bundle: .package, comment: "Name of an aggregate: the last reading of each interval")
        case (.mostRecent, .hour, false):
            LocalizedStringResource("Latest every \(intervalValue) hours", bundle: .package, comment: "Name of an aggregate: the last reading of each interval")
        case (.mostRecent, .day, true):
            LocalizedStringResource("Latest each day", bundle: .package, comment: "Name of an aggregate: the last reading of each interval")
        case (.mostRecent, .day, false):
            LocalizedStringResource("Latest every \(intervalValue) days", bundle: .package, comment: "Name of an aggregate: the last reading of each interval")
        case (.mostRecent, .week, true):
            LocalizedStringResource("Latest each week", bundle: .package, comment: "Name of an aggregate: the last reading of each interval")
        case (.mostRecent, .week, false):
            LocalizedStringResource("Latest every \(intervalValue) weeks", bundle: .package, comment: "Name of an aggregate: the last reading of each interval")
        case (.mostRecent, .month, true):
            LocalizedStringResource("Latest each month", bundle: .package, comment: "Name of an aggregate: the last reading of each interval")
        case (.mostRecent, .month, false):
            LocalizedStringResource("Latest every \(intervalValue) months", bundle: .package, comment: "Name of an aggregate: the last reading of each interval")
        case (.duration, .minute, true):
            LocalizedStringResource("Duration every minute", bundle: .package, comment: "Name of an aggregate: how much time the readings of each interval cover")
        case (.duration, .minute, false):
            LocalizedStringResource("Duration every \(intervalValue) minutes", bundle: .package, comment: "Name of an aggregate: how much time the readings of each interval cover")
        case (.duration, .hour, true):
            LocalizedStringResource("Hourly duration", bundle: .package, comment: "Name of an aggregate: how much time the readings of each interval cover")
        case (.duration, .hour, false):
            LocalizedStringResource("Duration every \(intervalValue) hours", bundle: .package, comment: "Name of an aggregate: how much time the readings of each interval cover")
        case (.duration, .day, true):
            LocalizedStringResource("Daily duration", bundle: .package, comment: "Name of an aggregate: how much time the readings of each interval cover")
        case (.duration, .day, false):
            LocalizedStringResource("Duration every \(intervalValue) days", bundle: .package, comment: "Name of an aggregate: how much time the readings of each interval cover")
        case (.duration, .week, true):
            LocalizedStringResource("Weekly duration", bundle: .package, comment: "Name of an aggregate: how much time the readings of each interval cover")
        case (.duration, .week, false):
            LocalizedStringResource("Duration every \(intervalValue) weeks", bundle: .package, comment: "Name of an aggregate: how much time the readings of each interval cover")
        case (.duration, .month, true):
            LocalizedStringResource("Monthly duration", bundle: .package, comment: "Name of an aggregate: how much time the readings of each interval cover")
        case (.duration, .month, false):
            LocalizedStringResource("Duration every \(intervalValue) months", bundle: .package, comment: "Name of an aggregate: how much time the readings of each interval cover")
        }
    }

    private var baseAmount: LocalizedStringResource {
        switch (function, intervalUnit, intervalValue == 1) {
        case (.sum, .minute, true):
            LocalizedStringResource("one total a minute", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.sum, .minute, false):
            LocalizedStringResource("one total every \(intervalValue) minutes", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.sum, .hour, true):
            LocalizedStringResource("one total an hour", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.sum, .hour, false):
            LocalizedStringResource("one total every \(intervalValue) hours", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.sum, .day, true):
            LocalizedStringResource("one total a day", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.sum, .day, false):
            LocalizedStringResource("one total every \(intervalValue) days", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.sum, .week, true):
            LocalizedStringResource("one total a week", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.sum, .week, false):
            LocalizedStringResource("one total every \(intervalValue) weeks", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.sum, .month, true):
            LocalizedStringResource("one total a month", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.sum, .month, false):
            LocalizedStringResource("one total every \(intervalValue) months", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.average, .minute, true):
            LocalizedStringResource("one average a minute", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.average, .minute, false):
            LocalizedStringResource("one average every \(intervalValue) minutes", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.average, .hour, true):
            LocalizedStringResource("one average an hour", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.average, .hour, false):
            LocalizedStringResource("one average every \(intervalValue) hours", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.average, .day, true):
            LocalizedStringResource("one average a day", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.average, .day, false):
            LocalizedStringResource("one average every \(intervalValue) days", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.average, .week, true):
            LocalizedStringResource("one average a week", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.average, .week, false):
            LocalizedStringResource("one average every \(intervalValue) weeks", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.average, .month, true):
            LocalizedStringResource("one average a month", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.average, .month, false):
            LocalizedStringResource("one average every \(intervalValue) months", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.min, .minute, true):
            LocalizedStringResource("the lowest of each minute", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.min, .minute, false):
            LocalizedStringResource("the lowest of every \(intervalValue) minutes", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.min, .hour, true):
            LocalizedStringResource("the lowest of each hour", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.min, .hour, false):
            LocalizedStringResource("the lowest of every \(intervalValue) hours", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.min, .day, true):
            LocalizedStringResource("the lowest of each day", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.min, .day, false):
            LocalizedStringResource("the lowest of every \(intervalValue) days", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.min, .week, true):
            LocalizedStringResource("the lowest of each week", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.min, .week, false):
            LocalizedStringResource("the lowest of every \(intervalValue) weeks", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.min, .month, true):
            LocalizedStringResource("the lowest of each month", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.min, .month, false):
            LocalizedStringResource("the lowest of every \(intervalValue) months", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.max, .minute, true):
            LocalizedStringResource("the highest of each minute", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.max, .minute, false):
            LocalizedStringResource("the highest of every \(intervalValue) minutes", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.max, .hour, true):
            LocalizedStringResource("the highest of each hour", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.max, .hour, false):
            LocalizedStringResource("the highest of every \(intervalValue) hours", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.max, .day, true):
            LocalizedStringResource("the highest of each day", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.max, .day, false):
            LocalizedStringResource("the highest of every \(intervalValue) days", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.max, .week, true):
            LocalizedStringResource("the highest of each week", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.max, .week, false):
            LocalizedStringResource("the highest of every \(intervalValue) weeks", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.max, .month, true):
            LocalizedStringResource("the highest of each month", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.max, .month, false):
            LocalizedStringResource("the highest of every \(intervalValue) months", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.mostRecent, .minute, true):
            LocalizedStringResource("the latest of each minute", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.mostRecent, .minute, false):
            LocalizedStringResource("the latest of every \(intervalValue) minutes", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.mostRecent, .hour, true):
            LocalizedStringResource("the latest of each hour", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.mostRecent, .hour, false):
            LocalizedStringResource("the latest of every \(intervalValue) hours", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.mostRecent, .day, true):
            LocalizedStringResource("the latest of each day", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.mostRecent, .day, false):
            LocalizedStringResource("the latest of every \(intervalValue) days", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.mostRecent, .week, true):
            LocalizedStringResource("the latest of each week", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.mostRecent, .week, false):
            LocalizedStringResource("the latest of every \(intervalValue) weeks", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.mostRecent, .month, true):
            LocalizedStringResource("the latest of each month", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.mostRecent, .month, false):
            LocalizedStringResource("the latest of every \(intervalValue) months", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.duration, .minute, true):
            LocalizedStringResource("time covered each minute", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.duration, .minute, false):
            LocalizedStringResource("time covered every \(intervalValue) minutes", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.duration, .hour, true):
            LocalizedStringResource("time covered each hour", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.duration, .hour, false):
            LocalizedStringResource("time covered every \(intervalValue) hours", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.duration, .day, true):
            LocalizedStringResource("time covered each day", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.duration, .day, false):
            LocalizedStringResource("time covered every \(intervalValue) days", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.duration, .week, true):
            LocalizedStringResource("time covered each week", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.duration, .week, false):
            LocalizedStringResource("time covered every \(intervalValue) weeks", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.duration, .month, true):
            LocalizedStringResource("time covered each month", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        case (.duration, .month, false):
            LocalizedStringResource("time covered every \(intervalValue) months", bundle: .package, comment: "How much of a data type is shared. Part of a list, such as: every reading, and one total a day")
        }
    }
}
