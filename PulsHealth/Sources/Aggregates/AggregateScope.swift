import SwiftUI
import PulsHealthSync

/// Which list of aggregates a screen edits: the Connections tab's staged
/// configuration (`AppModel.config`, applied by the Apply bar), the Export
/// tab's draft (`ExportModel.draft`, this export's alone) or what Request data
/// asks someone for (`SharingModel.requestDraft`). The Aggregates
/// picker, a type's aggregate page and the Custom… sheet are built once and
/// take one of these; status rows and Options… are Sync's only.
enum AggregateScope: Hashable {
    case sync
    case export
    case request
}

extension AppModel {
    /// The list `scope` names, as it stands in its draft.
    func aggregateList(_ scope: AggregateScope) -> AggregateList {
        switch scope {
        case .sync: AggregateList(config.aggregates)
        case .export: AggregateList(export.draft.aggregates)
        case .request: AggregateList(sharing.requestDraft.aggregates)
        }
    }

    /// Make one edit to the list `scope` names. Sync's waits for Apply like
    /// every other change on the Connections tab.
    func editAggregates(_ scope: AggregateScope, _ edit: (inout AggregateList) -> Void) {
        var list = aggregateList(scope)
        edit(&list)
        switch scope {
        case .sync:
            var proposed = config
            proposed.aggregates = list.configs
            if acceptSyncTypeSelection(proposed), config.aggregates != list.configs {
                config.aggregates = list.configs
            }
        case .export:
            if export.draft.aggregates != list.configs { export.draft.aggregates = list.configs }
        case .request:
            if sharing.requestDraft.aggregates != list.configs { sharing.requestDraft.aggregates = list.configs }
        }
    }

    /// The raw types Match Raw Samples matches in `scope`: the Sync
    /// selection, or the data types of the export or the request.
    func rawTypes(_ scope: AggregateScope) -> Set<String> {
        switch scope {
        case .sync: config.enabledTypes
        case .export: export.draft.types
        case .request: sharing.requestDraft.raw
        }
    }

    // MARK: - Sync only

    /// Edit the staged list's local copy so the closure can also read `config`.
    /// Passing `&config.aggregates[index]` would hold an exclusive write to the
    /// whole configuration while “Same as Sync” reads its start date.
    func editSyncAggregate(id: UUID, _ edit: (inout AggregateConfig) -> Void) {
        editAggregates(.sync) { list in
            guard let index = list.configs.firstIndex(where: { $0.id == id }) else { return }
            edit(&list.configs[index])
        }
    }

    /// The applied config with this id, if Apply has sent it to the engine.
    func appliedAggregate(id: UUID) -> AggregateConfig? {
        appliedConfig.aggregates.first { $0.id == id }
    }

    /// True when changing what `config` computes would leave values behind in
    /// the database: it is applied as it stands and has sent something.
    func aggregateHasSentValues(_ config: AggregateConfig) -> Bool {
        guard let applied = appliedAggregate(id: config.id),
              applied.seriesIdentity == config.seriesIdentity,
              let state = aggregateStates[config.id] else { return false }
        return state.totalBucketsUploaded > 0 || state.computedThrough != nil
    }

    /// Where one aggregate of the Sync draft stands: waiting for Apply, or
    /// its applied self's progress.
    func aggregateStatus(_ config: AggregateConfig) -> AggregateStatus {
        guard let applied = appliedAggregate(id: config.id),
              applied.seriesIdentity == config.seriesIdentity,
              applied.startDate == config.startDate, applied.enabled == config.enabled
        else { return .waitingForApply }
        return .progress(AggregateProgress(config: applied, state: aggregateStates[config.id]))
    }
}

extension ServerModel {
    /// Aggregates with values still to be sent. The status at the top of the
    /// page is not "Synced" before they are.
    var aggregatesBehind: Int {
        appliedConfig.aggregates.filter {
            switch AggregateProgress(config: $0, state: aggregateStates[$0.id]) {
            case .notSynced, .catchingUp, .behind, .failed: true
            case .off, .synced: false
            }
        }.count
    }

    /// What lasting errors say, one for each aggregate that has one.
    var aggregateFailures: [String] {
        appliedConfig.aggregates.compactMap {
            guard case .failed(let message) = AggregateProgress(config: $0, state: aggregateStates[$0.id])
            else { return nil }
            return message
        }
    }
}

/// An aggregate's line under its name on Sync screens.
enum AggregateStatus: Equatable {
    case waitingForApply
    case progress(AggregateProgress)

    var text: String { text(isSyncing: false) }

    /// While a sync runs, whatever is still to be sent says so.
    func text(isSyncing: Bool) -> String {
        if isSyncing, case .progress(let progress) = self {
            switch progress {
            case .notSynced, .behind: return "Syncing"
            default: break
            }
        }
        switch self {
        case .waitingForApply: return "Waiting for Apply"
        case .progress(let progress):
            switch progress {
            case .off: return "Off"
            case .failed(let message): return message
            case .notSynced: return "Not synced yet"
            case .catchingUp(let through):
                guard let through else { return "Catching up" }
                return "Catching up, \(through.formatted(.dateTime.month(.abbreviated).year()))"
            case .synced(let date), .behind(let date): return date.map { "Synced \($0.ago)" } ?? "Synced"
            }
        }
    }

    var isFailure: Bool {
        if case .progress(.failed) = self { return true }
        return false
    }

    /// One line for a type with several aggregates: the one needing the
    /// most attention speaks for all of them.
    static func combined(_ statuses: [AggregateStatus]) -> AggregateStatus? {
        func rank(_ status: AggregateStatus) -> Int {
            switch status {
            case .progress(.failed): 0
            case .waitingForApply: 1
            case .progress(.catchingUp): 2
            case .progress(.notSynced): 3
            case .progress(.behind): 4
            case .progress(.synced): 5
            case .progress(.off): 6
            }
        }
        return statuses.min { rank($0) < rank($1) }
    }
}

/// "3,100" for a count of values: exact below a hundred, two significant
/// digits above, since it is an estimate.
func approximateCount(_ count: Int) -> String {
    guard count >= 100 else { return count.formatted() }
    let magnitude = pow(10, floor(log10(Double(count))) - 1)
    return (Int((Double(count) / magnitude).rounded() * magnitude)).formatted()
}
