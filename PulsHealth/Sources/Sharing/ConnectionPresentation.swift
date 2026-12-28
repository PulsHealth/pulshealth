import Foundation

struct ConnectionPresentation {
    var status: ConnectionStatus
    var label: String { status.label }
    var symbol: String
    static func sharing(_ e: CollectionEnrollment, running: Bool, enabled: Bool, now: Date = Date()) -> Self {
        if e.status == "stopped" { return .init(status: .withdrawn, symbol: "stop.circle") }
        if e.status == "complete" { return .init(status: .completed, symbol: "checkmark.circle") }
        if e.end <= now && e.request.mode == "ongoing" { return .init(status: .ended, symbol: "clock") }
        if e.status == "paused" { return .init(status: .paused, symbol: "pause.circle") }
        if !enabled { return .init(status: .notEnabledHere, symbol: "iphone") }
        if e.start > now { return .init(status: .scheduled, symbol: "calendar") }
        if running { return .init(status: .syncing, symbol: "arrow.triangle.2.circlepath") }
        return .init(status: e.lastReceived == nil ? .active : .synced, symbol: e.lastReceived == nil ? "circle" : "checkmark.circle")
    }
}
