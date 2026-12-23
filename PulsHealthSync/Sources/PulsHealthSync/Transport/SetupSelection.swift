import Foundation

/// The data a setup link asks for: the optional part of a pairing link that
/// says which types to send, so that the person who opens it reviews one
/// screen instead of finding each type in a list of eighty.
///
/// ```
/// puls://pair?url=…&token=…&user=…
///     &types=HKWorkoutTypeIdentifier,HKQuantityTypeIdentifierBodyMass
///     &daily=HKQuantityTypeIdentifierStepCount
///     &workouts=enhanced,routes
/// ```
///
/// - `types`: identifiers whose readings are sent as they were recorded.
/// - `daily`: identifiers sent as one value a day, the type's daily default
///   (`AggregateConfig.dailyDefault`): a total for steps, an average for weight.
/// - `workouts`: `enhanced` and `routes`, the two workout options. Either one
///   left out is off. A route can show where someone lives, so a link has to
///   ask for it; it never comes along by default.
///
/// A link with neither `types` nor `daily` is an ordinary pairing code and has
/// no selection. `docs/setup-links.md` is the published format.
///
/// **It is a request, never a setting.** The link is untrusted input, so what
/// it asks for is only ever shown (`SetupLinkReview`) until the person agrees.
/// The app also never shows the link's own words: an identifier it does not
/// know is counted, not printed.
public struct SetupSelection: Sendable, Equatable {
    /// Types whose readings are sent as recorded.
    public let rawTypes: Set<String>
    /// Types sent as one value a day.
    public let dailyTypes: Set<String>
    /// Heart rate, pace, splits and the rest of a workout's detail
    /// (`SyncConfiguration.includeWorkoutEnhancedData`).
    public let includesEnhancedWorkouts: Bool
    /// GPS routes (`SyncConfiguration.includeWorkoutRoutes`).
    public let includesRoutes: Bool
    /// How many of the entries this iPhone cannot send: an identifier that is
    /// misspelled or newer than this app, a type this iOS version does not
    /// have, or a daily value of something that has none, such as sleep.
    public let unavailableCount: Int

    public init(
        rawTypes: Set<String> = [], dailyTypes: Set<String> = [],
        includesEnhancedWorkouts: Bool = false, includesRoutes: Bool = false,
        unavailableCount: Int = 0
    ) {
        self.rawTypes = rawTypes
        self.dailyTypes = dailyTypes
        self.includesEnhancedWorkouts = includesEnhancedWorkouts
        self.includesRoutes = includesRoutes
        self.unavailableCount = unavailableCount
    }

    /// What `configuration` sends, as far as a link can ask for it: an
    /// aggregate becomes the one daily value a link knows. Never the routes,
    /// which show where someone lives.
    public init(configuration: SyncConfiguration) {
        let daily = Set(configuration.aggregates.filter(\.enabled).map(\.typeIdentifier))
        self.init(
            rawTypes: configuration.enabledTypes.filter { HealthTypeCatalog.descriptor(for: $0) != nil },
            dailyTypes: daily.filter { AggregateConfig.dailyDefault(for: $0) != nil },
            includesEnhancedWorkouts: configuration.enabledTypes.contains(HealthTypeCatalog.workoutIdentifier)
                && configuration.includeWorkoutEnhancedData)
    }

    /// The same with one type in or out. A type that comes back is sent the
    /// way `usual` sends it, and any other as every reading.
    public func setting(_ identifier: String, included: Bool, usual: SetupSelection) -> SetupSelection {
        var (raw, daily) = (rawTypes, dailyTypes)
        raw.remove(identifier)
        daily.remove(identifier)
        if included {
            if usual.dailyTypes.contains(identifier) { daily.insert(identifier) }
            if usual.rawTypes.contains(identifier) || !daily.contains(identifier) { raw.insert(identifier) }
        }
        let sendsWorkouts = raw.contains(HealthTypeCatalog.workoutIdentifier)
        let isNew = identifier == HealthTypeCatalog.workoutIdentifier && included
        return SetupSelection(
            rawTypes: raw, dailyTypes: daily,
            includesEnhancedWorkouts: sendsWorkouts && (isNew || includesEnhancedWorkouts),
            includesRoutes: sendsWorkouts && !isNew && includesRoutes)
    }

    /// The same with or without GPS routes, which only go with workouts.
    public func setting(routes: Bool) -> SetupSelection {
        SetupSelection(
            rawTypes: rawTypes, dailyTypes: dailyTypes, includesEnhancedWorkouts: includesEnhancedWorkouts,
            includesRoutes: routes && rawTypes.contains(HealthTypeCatalog.workoutIdentifier))
    }

    /// How much of a type is sent, in words: "Every reading, and one total a day".
    public func detail(for identifier: String) -> String {
        let daily = dailyTypes.contains(identifier)
            ? AggregateConfig.dailyDefault(for: identifier).map {
                "one \($0.function.plainName.lowercased()) a day"
            } : nil
        let raw: String? = !rawTypes.contains(identifier) ? nil
            : identifier != HealthTypeCatalog.workoutIdentifier ? "every reading"
            : includesEnhancedWorkouts
                ? "each workout, with heart rate, pace and splits"
                : "each workout’s type, time, distance and energy"
        let text = [raw, daily].compactMap { $0 }.joined(separator: ", and ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// Every type the selection reads, once: what Free's limit counts.
    public var typeIdentifiers: Set<String> { rawTypes.union(dailyTypes) }

    /// Reads the three query items. Nil when the link names no data at all.
    ///
    /// `canSendRaw` and `canSendDaily` are the catalog's answers on this
    /// iPhone; a test can stand in for them.
    init?(
        types: String?, daily: String?, workouts: String?,
        canSendRaw: (String) -> Bool = { HealthTypeCatalog.descriptor(for: $0) != nil },
        canSendDaily: (String) -> Bool = { AggregateConfig.dailyDefault(for: $0) != nil }
    ) {
        let types = Self.entries(types)
        let daily = Self.entries(daily)
        guard !types.isEmpty || !daily.isEmpty else { return nil }
        let raw = types.filter(canSendRaw)
        let perDay = daily.filter(canSendDaily)
        let options = Set(Self.entries(workouts).map { $0.lowercased() })
        let sendsWorkouts = raw.contains(HealthTypeCatalog.workoutIdentifier)
        self.init(
            rawTypes: raw, dailyTypes: perDay,
            includesEnhancedWorkouts: sendsWorkouts && options.contains("enhanced"),
            includesRoutes: sendsWorkouts && options.contains("routes"),
            unavailableCount: types.count - raw.count + daily.count - perDay.count)
    }

    /// A comma-separated value's entries, each once, without blanks.
    private static func entries(_ value: String?) -> Set<String> {
        Set((value ?? "").split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty })
    }

    /// Writes the selection into a configuration, replacing the one there.
    ///
    /// `keepingSeries` is for a link to the database already in use: a daily
    /// series that is already configured keeps its identity, and with it its
    /// progress, instead of being computed again from the start.
    func apply(to configuration: inout SyncConfiguration, keepingSeries: Bool) {
        configuration.enabledTypes = rawTypes
        let existing = keepingSeries ? configuration.aggregates : []
        configuration.aggregates = dailyTypes.sorted().compactMap { identifier in
            guard let wanted = AggregateConfig.dailyDefault(for: identifier) else { return nil }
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
