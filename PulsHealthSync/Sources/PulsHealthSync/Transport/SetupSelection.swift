import Foundation

/// The data a setup link asks for: the optional part of a pairing link that
/// says which types to send, so that the person who opens it reviews one
/// screen instead of finding each type in a list of eighty.
///
/// ```
/// puls://pair?url=…&token=…&user=…
///     &types=HKWorkoutTypeIdentifier,HKQuantityTypeIdentifierBodyMass
///     &daily=HKQuantityTypeIdentifierStepCount
///     &aggregates=HKQuantityTypeIdentifierHeartRate:max:hour
///     &workouts=enhanced,routes
/// ```
///
/// - `types`: identifiers whose readings are sent as they were recorded.
/// - `daily`: identifiers sent as one value a day, the type's daily default
///   (`AggregateConfig.dailyDefault`): a total for steps, an average for weight.
/// - `aggregates`: any other value of a type (`RequestedAggregate`), such as its
///   highest of each hour. A type may be in here more than once.
/// - `workouts`: `enhanced` and `routes`, the two workout options. Either one
///   left out is off. A route can show where someone lives, so a link has to
///   ask for it; it never comes along by default.
///
/// A link with none of `types`, `daily` and `aggregates` is an ordinary pairing code and has
/// no selection. `docs/setup-links.md` is the published format.
///
/// **It is a request, never a setting.** The link is untrusted input, so what
/// it asks for is only ever shown (`SetupLinkReview`) until the person agrees.
/// An identifier the app does not know is counted, not printed.
public struct SetupSelection: Sendable, Equatable {
    /// Types whose readings are sent as recorded.
    public let rawTypes: Set<String>
    /// Types sent as one value a day.
    public let dailyTypes: Set<String>
    /// What else is asked of a type than its daily default, each once.
    public let aggregates: Set<RequestedAggregate>
    /// Heart rate, pace, splits and the rest of a workout's detail
    /// (`SyncConfiguration.includeWorkoutEnhancedData`).
    public let includesEnhancedWorkouts: Bool
    /// GPS routes (`SyncConfiguration.includeWorkoutRoutes`).
    public let includesRoutes: Bool
    /// How many of the entries this iPhone cannot send: an identifier that is
    /// misspelled or newer than this app, a type this iOS version does not
    /// have, or a daily value or an aggregate of something that has none, such
    /// as sleep.
    public let unavailableCount: Int

    public init(
        rawTypes: Set<String> = [], dailyTypes: Set<String> = [], aggregates: Set<RequestedAggregate> = [],
        includesEnhancedWorkouts: Bool = false, includesRoutes: Bool = false,
        unavailableCount: Int = 0
    ) {
        self.rawTypes = rawTypes
        // One spelling for each, so that nothing is asked for or sent twice.
        let defaults = aggregates.filter(\.config.isDailyDefault)
        self.dailyTypes = dailyTypes.union(defaults.map(\.type))
        self.aggregates = aggregates.subtracting(defaults)
        self.includesEnhancedWorkouts = includesEnhancedWorkouts
        self.includesRoutes = includesRoutes
        self.unavailableCount = unavailableCount
    }

    /// How much of a type is sent, in words: "Every reading, and one total a day".
    public func detail(for identifier: String) -> String {
        let raw: String? = !rawTypes.contains(identifier) ? nil
            : identifier != HealthTypeCatalog.workoutIdentifier ? String(localized: "every reading", bundle: .module, comment: "How much of a data type is sent; continues or starts a list, so in lowercase where the language allows")
            : includesEnhancedWorkouts
                ? String(localized: "each workout, with heart rate, pace and splits", bundle: .module, comment: "How much of the workouts is sent; may continue a list")
                : String(localized: "each workout’s type, time, distance and energy", bundle: .module, comment: "How much of the workouts is sent; may continue a list")
        return Self.sentence([raw].compactMap { $0 } + series.filter { $0.typeIdentifier == identifier }.map(\.amount))
    }

    /// "Every reading, one total a day, and the highest of each hour".
    static func sentence(_ amounts: [String]) -> String {
        guard let last = amounts.last else { return "" }
        guard amounts.count > 1 else { return last.uppercasedFirst }
        let others = amounts.dropLast().formatted(.list(type: .and, width: .narrow))
        return String(
            localized: "\(others), and \(last)", bundle: .module,
            comment: "Amounts of data, such as: every reading, and one total a day. The first placeholder can be a list with commas.")
            .uppercasedFirst
    }

    /// Every aggregate asked for, daily defaults first.
    var series: [AggregateConfig] {
        dailyTypes.sorted().compactMap(AggregateConfig.dailyDefault(for:))
            + aggregates.sorted { $0.text < $1.text }.map(\.config)
    }

    /// Every type the selection reads, once: what Free's limit counts.
    public var typeIdentifiers: Set<String> { rawTypes.union(dailyTypes).union(aggregates.map(\.type)) }

    /// The same without some of its types.
    func without(_ types: Set<String>) -> SetupSelection {
        let raw = rawTypes.subtracting(types)
        let sendsWorkouts = raw.contains(HealthTypeCatalog.workoutIdentifier)
        return SetupSelection(
            rawTypes: raw, dailyTypes: dailyTypes.subtracting(types),
            aggregates: aggregates.filter { !types.contains($0.type) },
            includesEnhancedWorkouts: sendsWorkouts && includesEnhancedWorkouts,
            includesRoutes: sendsWorkouts && includesRoutes)
    }

    /// Reads the four query items. Nil when the link names no data at all.
    ///
    /// `canSendRaw` and `canSendDaily` are the catalog's answers on this
    /// iPhone; a test can stand in for them.
    init?(
        types: String?, daily: String?, aggregates: String? = nil, workouts: String?,
        canSendRaw: (String) -> Bool = { HealthTypeCatalog.descriptor(for: $0) != nil },
        canSendDaily: (String) -> Bool = { AggregateConfig.dailyDefault(for: $0) != nil }
    ) {
        let types = Self.entries(types)
        let daily = Self.entries(daily)
        let others = Self.entries(aggregates)
        guard !types.isEmpty || !daily.isEmpty || !others.isEmpty else { return nil }
        let raw = types.filter(canSendRaw)
        let perDay = daily.filter(canSendDaily)
        let requested = others.compactMap(RequestedAggregate.init(text:))
        let options = Set(Self.entries(workouts).map { $0.lowercased() })
        let sendsWorkouts = raw.contains(HealthTypeCatalog.workoutIdentifier)
        self.init(
            rawTypes: raw, dailyTypes: perDay, aggregates: Set(requested),
            includesEnhancedWorkouts: sendsWorkouts && options.contains("enhanced"),
            includesRoutes: sendsWorkouts && options.contains("routes"),
            unavailableCount: types.count - raw.count + daily.count - perDay.count
                + others.count - requested.count)
    }

    /// A comma-separated value's entries, each once, without blanks.
    private static func entries(_ value: String?) -> Set<String> {
        Set((value ?? "").split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty })
    }

    /// Writes the selection into a configuration, replacing the one there.
    ///
    /// `keepingSeries` is for a link to the database already in use: a series
    /// that is already configured keeps its identity, and with it its progress,
    /// instead of being computed again from the start.
    func apply(to configuration: inout SyncConfiguration, keepingSeries: Bool) {
        configuration.enabledTypes = rawTypes
        let existing = keepingSeries ? configuration.aggregates : []
        configuration.aggregates = series.map { wanted in
            guard var kept = existing.first(where: { $0.seriesIdentity == wanted.seriesIdentity }) else {
                return wanted
            }
            kept.enabled = true
            return kept
        }
        // Without workouts the two options say nothing, so they stay as they
        // were for the day someone adds workouts by hand.
        guard rawTypes.contains(HealthTypeCatalog.workoutIdentifier) else { return }
        configuration.includeWorkoutEnhancedData = includesEnhancedWorkouts
        configuration.includeWorkoutRoutes = includesRoutes
    }
}

/// One aggregate a link asks for: the kind of value, how often, and from which
/// devices. Written `type:function:period`, with `:watch` or `:iphone` after it
/// for one device, as in `HKQuantityTypeIdentifierHeartRate:max:hour`.
///
/// Only what the app's own menus offer can be asked for. An aggregate HealthKit
/// does not allow for a type would crash the app that computes it, and a value
/// every minute since someone's birth would never finish.
public struct RequestedAggregate: Sendable, Hashable {
    public let type: String
    public let function: AggregateFunction
    public let period: AggregateIntervalUnit
    public let devices: AggregateDeviceFilter

    public init?(
        type: String, function: AggregateFunction, period: AggregateIntervalUnit, devices: AggregateDeviceFilter = .all
    ) {
        guard AggregateFunction.choices(for: type).contains(function), AggregateIntervalUnit.choices.contains(period)
        else { return nil }
        self.type = type
        self.function = function
        self.period = period
        self.devices = devices
    }

    /// Nil for one that is not of a single period, which no menu makes anymore.
    public init?(_ config: AggregateConfig) {
        guard config.intervalValue == 1 else { return nil }
        self.init(
            type: config.typeIdentifier, function: config.function, period: config.intervalUnit,
            devices: config.deviceFilter)
    }

    init?(text: String) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard (3...4).contains(parts.count),
              let function = AggregateFunction(rawValue: parts[1]),
              let period = AggregateIntervalUnit(rawValue: parts[2]),
              let devices = parts.count == 3 ? .all : AggregateDeviceFilter(rawValue: parts[3])
        else { return nil }
        self.init(type: parts[0], function: function, period: period, devices: devices)
    }

    var text: String {
        ([type, function.rawValue, period.rawValue] + (devices == .all ? [] : [devices.rawValue]))
            .joined(separator: ":")
    }

    /// A new series for it. Its ID is another one each time.
    public var config: AggregateConfig {
        AggregateConfig(typeIdentifier: type, function: function, intervalUnit: period, deviceFilter: devices)
    }
}
