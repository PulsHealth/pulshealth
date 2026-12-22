import Foundation

// What the review of a file request says, and what answering part of it means.

extension DataRequest {
    /// How much of a type is asked for, in the words the setup link uses.
    public static func detail(type: String, function: AggregateFunction?) -> String {
        switch function {
        case .sum: "One total a day"
        case .average: "One average a day"
        case .min: "The lowest of each day"
        case .max: "The highest of each day"
        case .mostRecent: "The latest of each day"
        case .duration: "Time covered each day"
        case nil:
            type == HealthTypeCatalog.workoutIdentifier ? "Every workout, without its route"
                : HealthTypeCatalog.isActivitySummary(type) ? "Every day" : "Every reading"
        }
    }

    /// The request as the person answers it: without the types they switched
    /// off. The file holds these and its summary repeats them, so neither says
    /// that anything else was asked for.
    public func answered(without declined: Set<String>) -> DataRequest {
        var answer = self
        answer.metrics.removeAll { declined.contains($0.type) }
        return answer
    }

    /// The server a request sends to, as the review names it. The name the
    /// request gives its destination is only what its author typed.
    public var destinationHost: String? {
        destination.map { $0.url.host() ?? $0.url.absoluteString }
    }

    /// Above Continue when the file goes to a server. Without one, the person
    /// chooses where it goes on the share sheet, and that is their answer.
    public var agreement: String? {
        destination == nil ? nil
            : "By tapping Continue, you agree to send this data to whoever runs this server. "
                + "They are responsible for it, and PulsHealth can’t get it back. "
                + "Continue only if you know who sent you the request."
    }

    /// Read by whoever opens the review's privacy details, so the review
    /// itself stays short.
    public func privacyNotes(now: Date = Date(), timeZone: TimeZone = .current) -> [String] {
        var notes = [
            "\(requester) wrote this request. PulsHealth hasn’t checked who they are. Contact: \(contact)"
        ]
        if let destination {
            notes.append("The file goes straight from this iPhone to \(destination.url.absoluteString).")
        }
        notes.append(
            "It is a ZIP of \(format.rawValue.uppercased()) files, made on this iPhone. PulsHealth deletes it once "
                + (destination == nil ? "you’ve shared it." : "it has arrived."))
        if metrics.contains(where: { $0.function == nil }) {
            notes.append(
                "Each reading includes the name of the app or device that recorded it, "
                    + "such as the name you gave your Apple Watch.")
        }
        notes.append("Your name, email and other PulsHealth profile details are not in it.")
        if metrics.contains(where: { $0.function != nil }), endDay >= Self.day(now, timeZone: timeZone) {
            notes.append("Daily numbers cover finished days, so today’s are left out.")
        }
        notes.append("Once you send it, only whoever has it can delete it.")
        return notes
    }

    /// The title for a request made in the app, which asks for no separate
    /// one. Apps before this review show it in large type.
    public static func title(from requester: String) -> String {
        let title = "Request from \(requester)"
        return title.utf8.count <= 80 ? title : requester
    }
}
