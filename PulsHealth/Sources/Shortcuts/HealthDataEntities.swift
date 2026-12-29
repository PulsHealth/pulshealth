import AppIntents
import Foundation
import PulsHealthSync

// What Export Health Data can be asked for: raw samples by type, and aggregates
// by type and calculation. The IDs are saved in people's shortcuts, so they
// never change.

struct RawSamplesEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Raw Samples"
    static let defaultQuery = RawSamplesQuery()

    /// A HealthKit identifier; "group.heart" for a category; "all".
    let id: String

    static let everything = "all"
    private static let groupPrefix = "group."

    init(type: HealthTypeDescriptor) { id = type.identifier }
    init(group: HealthTypeDescriptor.Group) { id = Self.groupPrefix + group.key }

    /// Nil for one this iPhone doesn't know.
    init?(id: String) {
        self.id = id
        if types.isEmpty { return nil }
    }

    /// Worked out at each run, so a category brings what is added to it later.
    var types: [HealthTypeDescriptor] {
        if id == Self.everything { return HealthTypeCatalog.all }
        if let group { return HealthTypeCatalog.all.filter { $0.group == group } }
        return HealthTypeCatalog.all.filter { $0.identifier == id }
    }

    private var group: HealthTypeDescriptor.Group? {
        guard id.hasPrefix(Self.groupPrefix) else { return nil }
        return .allCases.first { Self.groupPrefix + $0.key == id }
    }

    var name: String {
        if id == Self.everything { return String(localized: "All health data", comment: "A choice in a list: every type of health data") }
        if let group { return String(localized: "\(group.localizedName): all", comment: "A choice in a list: every type of a category, such as Heart: all") }
        return HealthTypeCatalog.localizedName(for: id)
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: .verbatim(name))
    }
}

struct RawSamplesQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [RawSamplesEntity] {
        identifiers.compactMap(RawSamplesEntity.init(id:))
    }

    func entities(matching text: String) async throws -> IntentItemCollection<RawSamplesEntity> {
        let groups = HealthTypeDescriptor.Group.inOrder.map(RawSamplesEntity.init(group:))
            .filter { !$0.types.isEmpty && $0.name.localizedCaseInsensitiveContains(text) }
        return IntentItemCollection(
            items: groups + HealthTypeCatalog.all.filter { $0.matchesSearch(text) }.map(RawSamplesEntity.init(type:)))
    }

    func suggestedEntities() async throws -> IntentItemCollection<RawSamplesEntity> {
        var sections = [IntentItemSection<RawSamplesEntity>(
            items: [RawSamplesEntity(id: RawSamplesEntity.everything)].compactMap { $0 }.map { IntentItem($0) })]
        for group in HealthTypeDescriptor.Group.inOrder {
            let types = HealthTypeCatalog.all.filter { $0.group == group }
            guard !types.isEmpty else { continue }
            let items = (types.count > 1 ? [RawSamplesEntity(group: group)] : []) + types.map(RawSamplesEntity.init(type:))
            sections.append(IntentItemSection(.verbatim(group.localizedName), items: items.map { IntentItem($0) }))
        }
        return IntentItemCollection(sections: sections)
    }
}

/// A type and what is calculated from it. Only what HealthKit allows for the
/// type is ever offered or read back: anything else is a crash, not an error.
struct AggregateEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Aggregate"
    static let defaultQuery = AggregateQuery()

    /// "HKQuantityTypeIdentifierHeartRate.average"; "all" for each
    /// measurement's usual total or average.
    let id: String

    static let everything = "all"

    init(_ type: String, _ function: AggregateFunction) { id = "\(type).\(function.rawValue)" }

    init?(id: String) {
        self.id = id
        if series.isEmpty { return nil }
    }

    private var series: [(type: String, function: AggregateFunction)] {
        if id == Self.everything {
            return AggregateList.measurementTypes
                .compactMap { AggregateConfig.dailyDefault(for: $0.identifier) }
                .map { ($0.typeIdentifier, $0.function) }
        }
        guard let dot = id.lastIndex(of: "."), let function = AggregateFunction(rawValue: String(id[id.index(after: dot)...])),
              HealthTypeCatalog.all.contains(where: { $0.identifier == String(id[..<dot]) }),
              HealthTypeCatalog.allowedAggregateFunctions(for: String(id[..<dot])).contains(function) else { return [] }
        return [(String(id[..<dot]), function)]
    }

    func configs(every unit: AggregateIntervalUnit, from devices: AggregateDeviceFilter) -> [AggregateConfig] {
        series.map {
            AggregateConfig(typeIdentifier: $0.type, function: $0.function, intervalValue: 1, intervalUnit: unit, deviceFilter: devices)
        }
    }

    var name: String {
        guard id != Self.everything, let one = series.first else {
            return String(localized: "All measurements", comment: "A choice in a list: the usual total or average of every type of health data")
        }
        return [HealthTypeCatalog.localizedName(for: one.type), one.function.plainName.lowercasedFirst].joinedByCommas
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: .verbatim(name))
    }

    static func choices(for type: HealthTypeDescriptor) -> [AggregateEntity] {
        AggregateFunction.choices(for: type.identifier).map { AggregateEntity(type.identifier, $0) }
    }
}

struct AggregateQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [AggregateEntity] {
        identifiers.compactMap(AggregateEntity.init(id:))
    }

    func entities(matching text: String) async throws -> IntentItemCollection<AggregateEntity> {
        IntentItemCollection(items: AggregateList.measurementTypes.flatMap { type in
            let choices = AggregateEntity.choices(for: type)
            return type.matchesSearch(text) ? choices : choices.filter { $0.name.localizedCaseInsensitiveContains(text) }
        })
    }

    func suggestedEntities() async throws -> IntentItemCollection<AggregateEntity> {
        let all = IntentItemSection<AggregateEntity>(
            items: [AggregateEntity(id: AggregateEntity.everything)].compactMap { $0 }.map { IntentItem($0) })
        let order = HealthTypeDescriptor.Group.inOrder
        let types = order.flatMap { group in AggregateList.measurementTypes.filter { $0.group == group } }
        return IntentItemCollection(sections: [all] + types.map { type in
            IntentItemSection(.verbatim(type.localizedName), items: AggregateEntity.choices(for: type).map { IntentItem($0) })
        })
    }
}

/// A saved export of the Export tab, by name.
struct SavedExportEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Saved Export"
    static let defaultQuery = SavedExportQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: .verbatim(name)) }
}

struct SavedExportQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [SavedExportEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [SavedExportEntity] {
        SavedExport.load().map { SavedExportEntity(id: $0.id, name: $0.name) }
    }
}

struct WorkoutActivityEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Activity"
    static let defaultQuery = WorkoutActivityQuery()

    /// The workout's name in the wire format, such as "strength_training".
    let id: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: .verbatim(TypeKnowledge.valueName(id)))
    }
}

struct WorkoutActivityQuery: EntityQuery {
    /// Those PulsHealth has a name for, the commonest first.
    private static let all = [
        "running", "walking", "cycling", "hiking", "swimming", "strength_training", "functional_strength_training",
        "hiit", "yoga", "pilates", "rowing", "elliptical", "stair_climbing", "core_training", "cross_training",
        "flexibility", "mixed_cardio", "dance", "tennis", "basketball", "soccer", "golf", "skating", "snow_sports",
        "surfing", "paddle_sports", "climbing", "equestrian", "fishing", "hunting", "play", "recovery",
        "wheelchair_walk", "wheelchair_run", "tai_chi", "hand_cycling", "disc_sports", "fitness_gaming", "cooldown",
        "pickleball", "triathlon", "diving", "other",
    ]

    func entities(for identifiers: [String]) async throws -> [WorkoutActivityEntity] {
        identifiers.map(WorkoutActivityEntity.init(id:))
    }

    func suggestedEntities() async throws -> [WorkoutActivityEntity] {
        Self.all.map(WorkoutActivityEntity.init(id:))
    }
}
