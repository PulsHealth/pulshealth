import Foundation

// What the review of a file request says, and what answering part of it means.

extension DataRequest {
    /// How much of a type is asked for, in the words the setup link uses.
    public static func detail(
        type: String, function: AggregateFunction?, interval: AggregateIntervalUnit = .day,
        devices: AggregateDeviceFilter = .all
    ) -> String {
        if let function {
            return SetupSelection.sentence([
                AggregateConfig(
                    typeIdentifier: type, function: function, intervalUnit: interval, deviceFilter: devices).amount,
            ])
        }
        return type == HealthTypeCatalog.workoutIdentifier
            ? String(localized: "Every workout, without its route", bundle: .module, comment: "How much of a data type is asked for")
            : HealthTypeCatalog.isActivitySummary(type)
                ? String(localized: "Every day", bundle: .module, comment: "How much of the activity rings is asked for: each day of them")
                : String(localized: "Every reading", bundle: .module, comment: "How much of a data type is asked for")
    }

    /// The types asked for, each once.
    public var types: [String] {
        metrics.map(\.type).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Everything asked of one type: "Every reading, and the highest of each hour".
    public func detail(for type: String) -> String {
        let mine = metrics.filter { $0.type == type }
        let raw = mine.contains { $0.function == nil }
            ? [type == HealthTypeCatalog.workoutIdentifier && workouts != nil
                // The routes have a switch of their own.
                ? SetupSelection(rawTypes: [type], includesEnhancedWorkouts: selection().includeWorkoutEnhancedData).detail(for: type).lowercasedFirst
                : Self.detail(type: type, function: nil).lowercasedFirst] : []
        return SetupSelection.sentence(raw + mine.compactMap { $0.config?.amount })
    }

    /// The request as the person answers it: without the types they switched
    /// off. The file holds these and its summary repeats them, so neither says
    /// that anything else was asked for.
    public func answered(without declined: Set<String>) -> DataRequest {
        var answer = self
        answer.metrics.removeAll { declined.contains($0.type) }
        if declined.contains(HealthTypeCatalog.workoutIdentifier) { answer.workouts = nil }
        if declined.contains(Self.routes) { answer.workouts?.removeAll { $0 == Self.routes } }
        // A summary of days needs a daily value; without one, the tables do.
        if let options = answer.csvOptions, options.validationIssue(for: answer.selection()) != nil {
            answer.csvOptions?.layout = .datasets
        }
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
        destination == nil ? nil : SetupLinkReview.agreement
    }

    /// Read by whoever opens the review's privacy details, so the review
    /// itself stays short.
    public func privacyNotes(now: Date = Date(), timeZone: TimeZone = .current) -> [String] {
        var notes = [Self.authorNote(name: requester, contact: contact)]
        if let destination {
            notes.append(
                String(
                    localized: "The file goes straight from this iPhone to \(destination.url.absoluteString). PulsHealth can’t get it back. Continue only if you know who sent you the request.",
                    bundle: .module, comment: "The placeholder is a web address."))
        }
        notes.append(
            !isZipped
                ? String(
                    localized: "They are \(format.rawValue.uppercased()) files, made on this iPhone. PulsHealth deletes them once you’ve shared them.",
                    bundle: .module, comment: "They: the files that are sent. The placeholder is a file format, such as CSV.")
                : destination == nil
                ? String(
                    localized: "It is a ZIP of \(format.rawValue.uppercased()) files, made on this iPhone. PulsHealth deletes it once you’ve shared it.",
                    bundle: .module, comment: "It: the file that is sent. The placeholder is a file format, such as CSV.")
                : String(
                    localized: "It is a ZIP of \(format.rawValue.uppercased()) files, made on this iPhone. PulsHealth deletes it once it has arrived.",
                    bundle: .module, comment: "It: the file that is sent. The placeholder is a file format, such as CSV."))
        if metrics.contains(where: { $0.function == nil }) {
            notes.append(
                String(
                    localized: "Each reading includes the name of the app or device that recorded it, such as the name you gave your Apple Watch.",
                    bundle: .module))
        }
        if format == .csv, csvOptions?.includeMetadata == true || csvOptions?.includeSourceDetails == true {
            notes.append(
                String(localized: "The file also has more of what Apple Health stores with each reading, such as details of the app and device.", bundle: .module))
        }
        notes.append(
            String(localized: "Your name, email and other PulsHealth profile details are not in it.", bundle: .module, comment: "It: the file that is sent"))
        if metrics.contains(where: { $0.function != nil }), endDay >= Self.day(now, timeZone: timeZone) {
            notes.append(
                metrics.allSatisfy { $0.interval == nil }
                    ? String(localized: "Daily numbers cover finished days, so today’s are left out.", bundle: .module)
                    : String(
                        localized: "Aggregates cover finished hours, days, weeks or months, so today’s may be left out.",
                        bundle: .module))
        }
        notes.append(String(localized: "Once you send it, only whoever has it can delete it.", bundle: .module, comment: "It: the file that is sent"))
        return notes
    }

    /// The title for a request made in the app, which asks for no separate
    /// one. Apps before this review show it in large type. Part of the request,
    /// like `noName` and `notGiven`, so English whatever the phone speaks.
    public static func title(from requester: String) -> String {
        guard let name = given(requester) else { return "Request for health data" }
        let title = "Request from \(name)"
        return title.utf8.count <= 80 ? title : name
    }

    /// A title that says something of its own, unlike the ones the app writes.
    public static func ownTitle(_ title: String, requester: String) -> String? {
        title == Self.title(from: requester) || title.localizedCaseInsensitiveContains(requester) ? nil : title
    }

    // MARK: - What was left out

    /// What a request says where its author gave no name, or no reason or way
    /// to reach them. A request always has all of them, and no version opens
    /// one with an empty field, so the app writes these: one that does not know
    /// them shows the same words.
    public static let noName = "No name given"
    public static let notGiven = "Not given"

    /// Nil for what was left out.
    public static func given(_ text: String) -> String? {
        [noName, notGiven].contains(text) ? nil : text
    }

    /// Who wrote a request, as far as they say. No one has checked it.
    public static func authorNote(name: String, contact: String) -> String {
        let author = given(name).map {
            String(
                localized: "\($0) wrote this request. PulsHealth hasn’t checked who they are.", bundle: .module,
                comment: "The placeholder is the name of a person or a business.")
        } ?? String(
            localized: "Whoever wrote this request gave no name. PulsHealth hasn’t checked who they are.", bundle: .module)
        let reach = given(contact).map {
            String(
                localized: "Contact: \($0)", bundle: .module,
                comment: "Then an email address, a phone number or a few words on how to reach the author of a request.")
        } ?? String(
            localized: "They gave no way to reach them.", bundle: .module, comment: "They: the author of a request.")
        return author + " " + reach
    }
}
