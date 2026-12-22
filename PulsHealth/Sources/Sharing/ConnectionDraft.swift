import Foundation
import PulsHealthSync

/// What someone asking for data has filled in so far, once or ongoing. Decodes
/// drafts from before the two shared a screen, whose other fields it ignores.
struct ConnectionDraft: Codable {
    var organizer = ""
    var purpose = ""
    var contact = ""
    /// Who can see the data. Only an ongoing request asks: a file goes where
    /// the person sharing sends it.
    var consent = ""
    var mode = "once"
    var startDate = Date()
    var endDate = Calendar.current.date(byAdding: .day, value: 90, to: Date()) ?? Date()
    /// Runs until someone stops it. Optional, because older drafts lack it.
    var hasNoEnd: Bool? = nil
    /// Days PulsHealth keeps each reading of an ongoing request, or
    /// `CollectionRequest.openRetention`.
    var retention = 90
    var metrics: [CollectionMetric] = []
    var file: FileConnectionDraft? = nil

    var isOngoing: Bool { mode == "ongoing" }
    var hasContent: Bool { !organizer.isEmpty || !purpose.isEmpty || !metrics.isEmpty }
    /// What the Connections list calls it.
    var name: String { [purpose, organizer].first { !$0.isEmpty } ?? "Ask for data" }

    /// Brings an older draft up to date: it kept a file's types apart, and may
    /// name one that can no longer be asked for.
    mutating func update() {
        if metrics.isEmpty {
            metrics = (file?.metrics ?? []).map { CollectionMetric(type: $0.type, function: $0.function) }
        }
        file?.metrics = nil
        metrics.removeAll { $0.type == HealthTypeCatalog.retiredMedicationDoseIdentifier }
    }

    /// The whole days an ongoing request covers, where the person asking is:
    /// from the first midnight to the one after the last day.
    func period(now: Date = Date(), calendar: Calendar = .gregorianCurrent) throws -> (startAt: Int64, endAt: Int64) {
        func milliseconds(_ date: Date) -> Int64 { Int64(floor(date.timeIntervalSince1970 * 1000)) }
        let start = calendar.startOfDay(for: startDate)
        if hasNoEnd == true { return (milliseconds(start), CollectionRequest.noEnd) }
        guard let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDate)),
              end > start, end > now
        else { throw CollectionError("Choose an end date that is after the start and not in the past.") }
        return (milliseconds(start), milliseconds(end))
    }

    /// What people agree to, made of what they are shown anyway. It leaves out
    /// what whoever asks left out.
    var consentText: String {
        let kept = retention == CollectionRequest.openRetention
            ? "No time is set for how long PulsHealth keeps your data."
            : "PulsHealth keeps each reading for \(retention) days after it arrives."
        let asker = organizer.isEmpty ? "whoever made this request" : organizer
        return [
            purpose.isEmpty ? nil : "What it’s for: \(purpose)",
            consent.isEmpty ? nil : "Who can see your data: \(consent)",
            "\(kept) You can stop at any time, and ask \(asker) to delete what you sent.",
        ].compactMap { $0 }.joined(separator: "\n")
    }
}

struct ConnectionPresentation {
    var label: String
    var symbol: String
    static func sharing(_ e: CollectionEnrollment, running: Bool, enabled: Bool, now: Date = Date()) -> Self {
        if e.status == "stopped" { return .init(label: "Withdrawn", symbol: "stop.circle") }
        if e.status == "complete" { return .init(label: "Completed", symbol: "checkmark.circle") }
        if e.end <= now && e.request.mode == "ongoing" { return .init(label: "Ended", symbol: "clock") }
        if e.status == "paused" { return .init(label: "Paused", symbol: "pause.circle") }
        if !enabled { return .init(label: "Not enabled on this iPhone", symbol: "iphone") }
        if e.start > now { return .init(label: "Scheduled", symbol: "calendar") }
        if running { return .init(label: "Syncing", symbol: "arrow.triangle.2.circlepath") }
        return .init(label: e.lastReceived == nil ? "Active" : "Synced", symbol: e.lastReceived == nil ? "circle" : "checkmark.circle")
    }
}

/// The part of a draft that only a file needs.
struct FileConnectionDraft: Codable {
    var start = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
    /// Yesterday: a day's total exists once the day is over.
    var end = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
    /// Only in older drafts; see `ConnectionDraft.update`.
    var metrics: [DataRequest.Metric]? = nil
    var format: ExportFormat = .csv
    var sends = false
    var endpoint = ""

    func destination() throws -> DataRequest.Destination? {
        guard sends else { return nil }
        guard let url = URL(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)), let host = url.host()
        else { throw DataRequest.Invalid("Enter an address on your server that starts with https://.") }
        return .init(name: String(host.prefix(80)), url: url)
    }
}
