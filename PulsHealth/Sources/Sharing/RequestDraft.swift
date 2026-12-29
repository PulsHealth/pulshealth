import Foundation
import PulsHealthSync

/// What someone asking for data has chosen so far on Request data. Kept until
/// there is a link or the app ends.
struct RequestDraft: Equatable {
    enum Destination: Hashable {
        /// One of the person's own servers, by `ServerModel.id`.
        case server(UUID)
        case pulsHealth
        /// One time only, like the next two: a file, which the other person
        /// sends wherever they like from the share sheet.
        case file
        /// A file they send to `RequestDraft.email` from their Mail app.
        case email
        /// A file the app uploads to `endpoint`, for someone whose own service
        /// takes files (`docs/requests.md`).
        case upload

        var isFile: Bool {
            switch self {
            case .file, .email, .upload: true
            case .server, .pulsHealth: false
            }
        }
    }

    /// One copy of fixed days, instead of data that keeps coming.
    var isOnce = false
    var firstDay = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
    /// Yesterday: a day's total exists once the day is over.
    var lastDay = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
    /// How a file is written: the same choices as on the Export tab.
    var format = ExportFormat.csv
    var csvOptions = ExportCSVOptions()
    /// One file is easier to send, so this starts on, unlike an export's.
    var zipped = true
    var endpoint = ""
    var email = ""

    var raw: Set<String> = []
    var aggregates: [AggregateConfig] = []
    var includesEnhancedWorkouts = true
    /// Where someone lives can show in a route, so nobody is asked by default.
    var includesRoutes = false
    /// What the person chose; `AppModel.requestDestination` is where it goes.
    var destination: Destination?
    var name = ""
    var message = ""

    /// Asks for what is chosen on the Export tab, as one file. Who asks, their
    /// message and a file destination stay. GPS routes stay off, whatever the
    /// export has: the person asking switches them on themselves.
    mutating func fill(from export: ExportDraft, now: Date = Date(), calendar: Calendar = .current) {
        isOnce = true
        if destination?.isFile != true { destination = .file }
        raw = export.types
        // A request can name an hour, a day, a week or a month, not two of them.
        aggregates = export.aggregates.filter {
            $0.intervalValue == 1 && AggregateIntervalUnit.choices.contains($0.intervalUnit)
        }
        includesEnhancedWorkouts = export.includeWorkoutEnhancedData
        includesRoutes = false
        let dates = export.dates(now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        // A request names its days, so all time needs a first one.
        let first = dates.start ?? calendar.date(from: DateComponents(year: 2000, month: 1, day: 1)) ?? today
        lastDay = dates.end == nil ? today : min(export.lastCustomDay(calendar: calendar), today)
        firstDay = min(first, lastDay)
        format = export.format
        csvOptions = export.csvOptions
    }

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
                return unit == .month
                    ? String(localized: "A monthly value needs a whole month. Choose more days.")
                    : String(localized: "A weekly value needs a whole week. Choose more days.")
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

    /// The same in the terms of a request that PulsHealth collects.
    var metrics: [CollectionMetric] {
        raw.sorted().map { CollectionMetric(raw: $0) }
            + sortedAggregates.map { CollectionMetric($0) }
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
        if fileMetrics.count > 30 { return String(localized: "A file can have up to 30 Raw Samples and Aggregates together.") }
        return format == .csv ? csvOptions.validationIssue(for: ExportSelection(types: raw, aggregates: aggregates)) : nil
    }

    /// Why PulsHealth's own server can't take this. It stores readings and
    /// values of an hour, day, week or month, not workouts, and up to 30 of them.
    var pulsHealthProblem: String? {
        let refused = HealthTypeCatalog.all.first {
            selection.typeIdentifiers.contains($0.identifier) && ![.quantity, .category].contains($0.kind)
        }
        if let refused {
            return String(localized: "The PulsHealth server can’t take \(refused.localizedName).", comment: "%@ is a kind of health data")
        }
        if let other = sortedAggregates.first(where: { RequestedAggregate($0) == nil }) {
            let name = HealthTypeCatalog.localizedName(for: other.typeIdentifier)
            return String(
                localized: "The PulsHealth server takes one value an hour, day, week or month. Change \(name) in Aggregates.",
                comment: "%@ is a kind of health data. Aggregates is the name of a page.")
        }
        return metrics.count > 30 ? String(localized: "The PulsHealth server takes up to 30 types at a time.") : nil
    }
}

extension RequestDraft {
    fileprivate var cleanName: String { LinkText.line(name, limit: LinkText.nameLimit) ?? DataRequest.noName }
    fileprivate var cleanMessage: String? { LinkText.line(message, limit: LinkText.messageLimit) }

    /// A request for a file, which is only a link: nothing is sent to make it.
    func fileLink(to choice: Destination) throws -> URL {
        var destination: DataRequest.Destination?
        var address: String?
        if choice == .email {
            let typed = email.trimmingCharacters(in: .whitespacesAndNewlines)
            guard DataRequest.isEmail(typed) else {
                throw CollectionError(String(localized: "Enter your whole email address."))
            }
            address = typed
        }
        if choice == .upload {
            guard let url = URL(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)), let host = url.host()
            else { throw CollectionError(String(localized: "Enter an address on your server that starts with https://.")) }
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
            contact: address ?? DataRequest.notGiven, startDay: DataRequest.day(firstDay), endDay: DataRequest.day(lastDay),
            metrics: fileMetrics,
            format: format, destination: destination, email: address, csvOptions: csvOptions, zipped: zipped,
            workouts: Set([
                selection.includesEnhancedWorkouts ? DataRequest.enhancedWorkouts : nil,
                selection.includesRoutes ? DataRequest.routes : nil,
            ].compactMap { $0 })
        ).webLink()
    }
}

extension ServerModel {
    /// Why this server can't be asked to take someone's data; nil when it can.
    var requestProblem: String? {
        if canInvite { return nil }
        if isPaused { return String(localized: "Paused", comment: "Status of a connection") }
        if serverCapabilities == nil { return String(localized: "Can’t be reached, or needs an update", comment: "What is wrong with a server") }
        return appliedConfig.userID == PulsDefaultUser.id
            ? String(localized: "Needs a server update", comment: "What is wrong with a server")
            : String(localized: "Only the server’s owner can ask", comment: "Why this server can’t be asked to take someone’s data")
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
        guard let link else { throw CollectionError(String(localized: "Choose the data to ask for.")) }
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
            throw CollectionError(String(localized: "The link didn’t arrive. Try again."))
        }
        return link
    }
}

extension CollectionRequest {
    /// What people agree to, made of what they are shown anyway. It goes to the
    /// server and to other phones, in the language of whoever asks, and is shown
    /// there exactly as it was sent: nobody agrees to a translation.
    static func consentText(purpose: String?) -> String {
        [
            purpose.map {
                String(
                    localized: "What it’s for: \($0)",
                    comment: "The first line of what someone agrees to when they are asked for their data. %@ is the reason, as the person asking typed it.")
            },
            String(
                localized: "No time is set for how long PulsHealth keeps your data. You can stop at any time, and ask in the app for what you sent to be deleted.",
                comment: "What someone agrees to when they are asked for their data. Written in the language of the person asking, and shown to the other person unchanged."),
        ].compactMap { $0 }.joined(separator: "\n")
    }
}
