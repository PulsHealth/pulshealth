import Foundation
import PulsHealthSync

/// What someone asking for data has chosen so far on Request data. Kept until
/// there is a link or the app ends.
struct RequestDraft: Equatable {
    enum Destination: Hashable {
        /// One of the person's own servers, by `ServerModel.id`.
        case server(UUID)
        case pulsHealth
        /// One time only: a file, which goes where the other person sends it.
        case file
    }

    /// One copy of fixed days, instead of data that keeps coming.
    var isOnce = false
    var firstDay = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
    /// Yesterday: a day's total exists once the day is over.
    var lastDay = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
    var format = ExportFormat.csv
    /// Whether the app uploads the file to `endpoint`, for someone whose own
    /// service takes files (`docs/requests.md`).
    var uploads = false
    var endpoint = ""

    var raw: Set<String> = []
    var aggregates: [AggregateConfig] = []
    var includesEnhancedWorkouts = true
    /// Where someone lives can show in a route, so nobody is asked by default.
    var includesRoutes = false
    /// What the person chose; `AppModel.requestDestination` is where it goes.
    var destination: Destination?
    var name = ""
    var message = ""

    /// The days of one copy, `[start, end)`.
    var days: Range<Date> {
        let calendar = Calendar.gregorianCurrent
        let start = calendar.startOfDay(for: firstDay)
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: lastDay)) ?? lastDay
        return start..<max(start, end)
    }

    /// Why one copy's days are too few: only whole weeks and months are sent,
    /// counted from the first day.
    var daysProblem: String? {
        guard isOnce else { return nil }
        for (unit, component) in [(AggregateIntervalUnit.month, Calendar.Component.month), (.week, .weekOfYear)]
        where aggregates.contains(where: { $0.intervalUnit == unit }) {
            let first = Calendar.gregorianCurrent.date(byAdding: component, value: 1, to: days.lowerBound)
            if let first, first > days.upperBound {
                return "A \(unit == .month ? "monthly" : "weekly") value needs a whole \(unit.rawValue). Choose more days."
            }
        }
        return nil
    }

    /// What a link to a server can ask for.
    var selection: SetupSelection {
        let sendsWorkouts = raw.contains(HealthTypeCatalog.workoutIdentifier)
        return SetupSelection(
            rawTypes: raw, aggregates: Set(aggregates.compactMap(RequestedAggregate.init)),
            includesEnhancedWorkouts: sendsWorkouts && includesEnhancedWorkouts,
            includesRoutes: sendsWorkouts && includesRoutes)
    }

    private var sortedAggregates: [AggregateConfig] {
        aggregates.sorted { $0.seriesIdentity < $1.seriesIdentity }
    }

    /// The same in the terms of a request that PulsHealth collects, which has
    /// one value a day (`pulsHealthProblem`).
    var metrics: [CollectionMetric] {
        raw.sorted().map { CollectionMetric(type: $0, function: AggregateFunction?.none) }
            + sortedAggregates.map { CollectionMetric(type: $0.typeIdentifier, function: $0.function) }
    }

    /// And in a file's.
    private var fileMetrics: [DataRequest.Metric] {
        raw.sorted().map { DataRequest.Metric(type: $0) }
            + sortedAggregates.map {
                DataRequest.Metric(
                    type: $0.typeIdentifier, function: $0.function, interval: $0.intervalUnit, devices: $0.deviceFilter)
            }
    }

    /// Why a file can't hold this.
    var fileProblem: String? {
        fileMetrics.count > 30 ? "A file can have up to 30 Raw Samples and Aggregates together." : nil
    }

    /// Why PulsHealth's own server can't take this. It stores readings and
    /// daily values, not workouts, and up to 30 of them.
    var pulsHealthProblem: String? {
        let refused = HealthTypeCatalog.all.first {
            selection.typeIdentifiers.contains($0.identifier) && ![.quantity, .category].contains($0.kind)
        }
        if let refused { return "The PulsHealth server can’t take \(refused.displayName)." }
        if let other = sortedAggregates.first(where: { $0.intervalUnit != .day || $0.deviceFilter != .all }) {
            let name = HealthTypeCatalog.descriptor(for: other.typeIdentifier)?.displayName ?? other.typeIdentifier
            return "The PulsHealth server takes one value a day, from all devices. Change \(name) in Aggregates."
        }
        return metrics.count > 30 ? "The PulsHealth server takes up to 30 types at a time." : nil
    }
}

extension RequestDraft {
    fileprivate var cleanName: String { LinkText.line(name, limit: LinkText.nameLimit) ?? DataRequest.noName }
    fileprivate var cleanMessage: String? { LinkText.line(message, limit: LinkText.messageLimit) }

    /// A request for a file, which is only a link: nothing is sent to make it.
    func fileLink() throws -> URL {
        var destination: DataRequest.Destination?
        if uploads {
            guard let url = URL(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)), let host = url.host()
            else { throw DataRequest.Invalid("Enter an address on your server that starts with https://.") }
            destination = .init(name: String(host.prefix(80)), url: url)
        }
        // Its limits count bytes, so accents and emoji leave room for less.
        func short(_ text: String, _ limit: Int) -> String {
            var text = text
            while text.utf8.count > limit { text.removeLast() }
            return text
        }
        let name = short(cleanName, 80)
        return try DataRequest(
            title: DataRequest.title(from: name), requester: name,
            purpose: short(cleanMessage ?? DataRequest.notGiven, 300),
            contact: DataRequest.notGiven, startDay: DataRequest.day(firstDay), endDay: DataRequest.day(lastDay),
            metrics: fileMetrics,
            format: format, destination: destination
        ).link()
    }
}

extension ServerModel {
    /// Why this server can't be asked to take someone's data; nil when it can.
    var requestProblem: String? {
        if canInvite { return nil }
        if isPaused { return "Paused" }
        if serverCapabilities == nil { return "Can’t be reached, or needs an update" }
        return appliedConfig.userID == PulsDefaultUser.id ? "Needs a server update" : "Only the server’s owner can ask"
    }

    /// The link that asks for `draft`. The server makes a user and a key for
    /// the person who opens it, so this phone's own key is never in a link.
    func requestLink(for draft: RequestDraft) async throws -> URL {
        guard let url = appliedConfig.serverURL, let token = appliedConfig.authToken else {
            throw TransportError.notConfigured
        }
        let credential = try await ServerAPIClient(
            baseURL: url, authToken: token, userID: appliedConfig.userID, session: invitationSession).invite()
        let payload = PairingPayload(
            serverURL: url, token: credential.token, userID: credential.userID, selection: draft.selection,
            name: draft.name, message: draft.message)
        let link = draft.isOnce
            ? payload.oneTimeLink(firstDay: DataRequest.day(draft.firstDay), lastDay: DataRequest.day(draft.lastDay))
            : payload.setupLink
        guard let link else { throw CollectionError("Choose the data to ask for.") }
        return link
    }
}

extension SharingModel {
    private struct Definition: Encodable {
        var title, organizer, kind, purpose, contact, consentText, mode: String
        var historyDays, durationDays, retentionDays: Int
        var metrics: [CollectionMetric]
        var startAt, endAt: Int64
    }
    private struct Create: Encodable { var action = "create"; var definition: Definition; var listed = false }

    /// The link of a new request that the PulsHealth server collects: from
    /// today, until the person stops. The app keeps nothing of it: whoever made
    /// it finds it, and what arrives, on the website.
    func requestLink(for draft: RequestDraft) async throws -> URL {
        let (name, message) = (draft.cleanName, draft.cleanMessage)
        let start = Calendar.gregorianCurrent.startOfDay(for: Date())
        let response: CollectionResponse<CollectionRequest> = try await command(Create(definition: Definition(
            title: DataRequest.title(from: name), organizer: name, kind: "general",
            purpose: message ?? DataRequest.notGiven, contact: DataRequest.notGiven,
            consentText: CollectionRequest.consentText(purpose: message), mode: "ongoing",
            // The service wants the two day counts even though the dates decide.
            historyDays: 30, durationDays: 90, retentionDays: CollectionRequest.openRetention, metrics: draft.metrics,
            startAt: Int64(start.timeIntervalSince1970 * 1000), endAt: CollectionRequest.noEnd)))
        guard let code = response.invite, let link = CollectionInvitation.link(id: response.result.id, code: code) else {
            throw CollectionError("The link didn’t arrive. Try again.")
        }
        return link
    }
}

extension CollectionRequest {
    /// What people agree to, made of what they are shown anyway.
    static func consentText(purpose: String?) -> String {
        [
            purpose.map { "What it’s for: \($0)" },
            "No time is set for how long PulsHealth keeps your data. You can stop at any time, and ask in the app for what you sent to be deleted.",
        ].compactMap { $0 }.joined(separator: "\n")
    }
}
