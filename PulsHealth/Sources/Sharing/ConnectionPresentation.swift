import Foundation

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
