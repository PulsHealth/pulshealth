import Foundation

/// A self-contained, untrusted request. Opening it never authorizes data access.
public struct DataRequest: Codable, Sendable, Equatable, Identifiable {
    public struct Metric: Codable, Sendable, Equatable, Identifiable {
        public var type: String
        /// Nil requests samples; otherwise an aggregate of complete periods.
        public var function: AggregateFunction?
        /// An aggregate's period; nil for a day, the only one in version 1.
        public var interval: AggregateIntervalUnit?
        /// Nil for all of the person's devices, the only choice in version 1.
        public var devices: AggregateDeviceFilter?
        public var id: String {
            [type, function?.rawValue, interval?.rawValue, devices?.rawValue].compactMap { $0 }.joined(separator: ":")
        }
        public init(
            type: String, function: AggregateFunction? = nil,
            interval: AggregateIntervalUnit? = nil, devices: AggregateDeviceFilter? = nil
        ) {
            self.type = type; self.function = function
            // One spelling for a day and for all devices, the one version 1 reads.
            self.interval = interval == .day ? nil : interval
            self.devices = devices == .all ? nil : devices
        }
        var config: AggregateConfig? {
            function.map {
                AggregateConfig(
                    typeIdentifier: type, function: $0, intervalUnit: interval ?? .day, deviceFilter: devices ?? .all,
                    settleDelay: 0)
            }
        }
    }
    public struct Destination: Codable, Sendable, Equatable {
        public var name: String
        public var url: URL
        public init(name: String, url: URL) { self.name = name; self.url = url }
    }
    public var version = 1
    public var id: UUID
    public var title: String
    public var requester: String
    public var purpose: String
    public var contact: String
    public var startDay: String
    public var endDay: String
    public var expiresAt: Date
    public var metrics: [Metric]
    public var format: ExportFormat
    public var destination: Destination?
    /// The requester's own address, when they want the file by email. The person
    /// sends it from their Mail app; a version that does not know this field
    /// opens the share sheet. Never together with `destination`.
    public var email: String?
    /// How the file is written, the same choices as an export's. Nil is an
    /// export's defaults. A version that does not know these writes its own.
    public var csvOptions: ExportCSVOptions?
    /// Nil is one ZIP, and an upload always is one.
    public var zipped: Bool?
    /// What each workout comes with: `enhanced`, `routes`, or neither.
    public var workouts: [String]?

    public init(title: String, requester: String, purpose: String, contact: String,
                startDay: String, endDay: String, metrics: [Metric], format: ExportFormat = .csv,
                destination: Destination? = nil, email: String? = nil, csvOptions: ExportCSVOptions = .init(),
                zipped: Bool = true, workouts: Set<String> = [], now: Date = Date()) {
        id = UUID(); self.title = title; self.requester = requester; self.purpose = purpose
        self.contact = contact; self.startDay = startDay; self.endDay = endDay
        // An app that reads only version 1 would leave out the period and send
        // daily values, so what it can't answer gets a number it refuses.
        version = Self.fitsVersion1(metrics) ? 1 : 2
        self.metrics = metrics; self.format = format; self.destination = destination; self.email = email
        self.csvOptions = format == .csv && csvOptions != ExportCSVOptions() ? csvOptions : nil
        self.zipped = zipped || destination != nil ? nil : false
        let sendsWorkouts = metrics.contains { $0.type == HealthTypeCatalog.workoutIdentifier && $0.function == nil }
        self.workouts = sendsWorkouts && !workouts.isEmpty ? workouts.sorted() : nil
        expiresAt = now.addingTimeInterval(30 * 86_400)
    }

    /// Whether each type is asked for once, as samples or as a daily value.
    private static func fitsVersion1(_ metrics: [Metric]) -> Bool {
        metrics.allSatisfy { $0.interval == nil && $0.devices == nil } && Set(metrics.map(\.type)).count == metrics.count
    }

    public struct Invalid: LocalizedFailure, Sendable {
        public let text: LocalizedStringResource
        /// A message that is in the phone's language already.
        public init(_ message: String) { text = .verbatim(message) }
        init(_ text: LocalizedStringResource) { self.text = text }
        public var message: String { String(localized: text) }
    }

    public static func day(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone; formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// Inclusive calendar dates resolved on the participant's phone, including DST.
    public func bounds(timeZone: TimeZone = .current) throws -> (start: Date, end: Date) {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        func parse(_ text: String) throws -> Date {
            let formatter = DateFormatter(); formatter.calendar = calendar
            formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = timeZone
            formatter.dateFormat = "yyyy-MM-dd"; formatter.isLenient = false
            guard text.count == 10, let date = formatter.date(from: text),
                  formatter.string(from: date) == text else { throw Invalid(LocalizedStringResource("The request has an invalid date.", bundle: .package)) }
            return date
        }
        let start = try parse(startDay), last = try parse(endDay)
        guard start <= last, let end = calendar.date(byAdding: .day, value: 1, to: last) else {
            throw Invalid(LocalizedStringResource("The end date must be on or after the start date.", bundle: .package))
        }
        return (start, end)
    }

    public func validate(now: Date = Date()) throws {
        guard version == 1 || version == 2 else { throw Invalid(LocalizedStringResource("This request needs a newer version of PulsHealth.", bundle: .package)) }
        for (value, limit) in [(title, 80), (requester, 80), (purpose, 300), (contact, 120)] {
            guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  value.utf8.count <= limit, !value.unicodeScalars.contains(where: { $0.value < 32 }) else {
                throw Invalid(LocalizedStringResource("Use only a few words each for who is asking, what it’s for and how to reach them.", bundle: .package))
            }
        }
        guard expiresAt > now else { throw Invalid(LocalizedStringResource("This request has expired. Ask for a new link.", bundle: .package)) }
        guard expiresAt < now.addingTimeInterval(366 * 86_400) else {
            throw Invalid(LocalizedStringResource("The request link is damaged or unsupported.", bundle: .package))
        }
        let range = try bounds()
        guard startDay >= "1900-01-01", endDay <= Self.day(now), range.end > range.start else {
            throw Invalid(LocalizedStringResource("Choose dates from 1900 through today. Requests cannot collect future data.", bundle: .package))
        }
        guard !metrics.isEmpty, metrics.count <= 30, Set(metrics.map(\.id)).count == metrics.count,
              version == 2 || Self.fitsVersion1(metrics) else {
            throw Invalid(LocalizedStringResource("Choose between 1 and 30 different data types.", bundle: .package))
        }
        for metric in metrics {
            guard HealthTypeCatalog.all.contains(where: { $0.identifier == metric.type }) else {
                throw Invalid(LocalizedStringResource("A requested data type isn't available on this version of iOS.", bundle: .package))
            }
            if let function = metric.function {
                guard HealthTypeCatalog.allowedAggregateFunctions(for: metric.type).contains(function) else {
                    throw Invalid(LocalizedStringResource("An aggregate isn't supported for the requested data type.", bundle: .package, comment: "An aggregate is a total or an average of the readings, such as one a day."))
                }
                guard metric.interval.map(AggregateIntervalUnit.choices.contains) ?? true else {
                    throw Invalid(LocalizedStringResource("An aggregate's period isn't supported.", bundle: .package, comment: "An aggregate is a total or an average of the readings, such as one a day."))
                }
            } else if metric.interval != nil || metric.devices != nil {
                throw Invalid(LocalizedStringResource("The request link is damaged or unsupported.", bundle: .package))
            }
            if format == .csv && [HealthTypeCatalog.electrocardiogramIdentifier, HealthTypeCatalog.heartbeatSeriesIdentifier].contains(metric.type) {
                throw Invalid(LocalizedStringResource("Choose JSONL to include ECG or heartbeat series.", bundle: .package, comment: "JSONL is a file format. ECG and heartbeat series are types of health data."))
            }
        }
        if format == .csv, let csvOptions {
            if let issue = csvOptions.validationIssue(for: selection()) { throw Invalid(issue) }
            // A link from anywhere must not be able to ask for a million files.
            guard csvOptions.rowsPerFile.map({ $0 >= 10_000 }) ?? true else {
                throw Invalid(LocalizedStringResource("The request link is damaged or unsupported.", bundle: .package))
            }
        }
        if let email {
            guard destination == nil, Self.isEmail(email) else {
                throw Invalid(LocalizedStringResource("The request link is damaged or unsupported.", bundle: .package))
            }
        }
        if let destination {
            guard !destination.name.trimmingCharacters(in: .whitespaces).isEmpty,
                  destination.name.utf8.count <= 80,
                  !destination.name.unicodeScalars.contains(where: { $0.value < 32 }) else { throw Invalid(LocalizedStringResource("Add a short destination name.", bundle: .package)) }
            try Self.validateDestination(destination.url)
        }
    }

    /// One plain address. A list, or a name around it, could send the file to
    /// someone the review does not show.
    public static func isEmail(_ text: String) -> Bool {
        text.utf8.count <= 120
            && text.wholeMatch(of: /[A-Za-z0-9._%+'\-]+@[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}/) != nil
    }

    public static func validateDestination(_ url: URL) throws {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme == "https", let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              url.absoluteString.utf8.count <= 400 else {
            throw Invalid(LocalizedStringResource("Use an HTTPS upload endpoint without credentials, query parameters or a fragment.", bundle: .package))
        }
    }

    public func selection() -> ExportSelection {
        ExportSelection(types: Set(metrics.filter { $0.function == nil }.map(\.type)),
            aggregates: metrics.compactMap(\.config),
            includeWorkoutRoutes: asksForRoutes,
            includeWorkoutEnhancedData: workouts?.contains(Self.enhancedWorkouts) == true)
    }

    public static let enhancedWorkouts = "enhanced"
    public static let routes = "routes"
    public var asksForRoutes: Bool { workouts?.contains(Self.routes) == true }
    public var isZipped: Bool { destination != nil || zipped != false }

    /// Aggregates contain complete local days, hours, weeks or months only. A
    /// request through today therefore omits a requested bucket even when every HealthKit query succeeds.
    public func completionIssues(now: Date = Date(), timeZone: TimeZone = .current) -> [ExportIssue] {
        let today = Self.day(now, timeZone: timeZone)
        guard metrics.contains(where: { $0.function != nil }), startDay <= today, endDay >= today else { return [] }
        return [ExportIssue(LocalizedStringResource(
            "Aggregates include completed periods only. Today's aggregate may not be included; generate again after its period ends to include it.",
            bundle: .package, comment: "An aggregate is a total or an average of the readings, such as one a day."))]
    }

    /// Bounded so the actual QR can be rendered and untrusted input cannot allocate without limit.
    public static let maximumLinkBytes = 2_800
    public func link(now: Date = Date()) throws -> URL {
        try validate(now: now)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        let token = try encoder.encode(self).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let text = "puls://request?data=" + token
        guard text.utf8.count <= Self.maximumLinkBytes, let url = URL(string: text) else {
            throw Invalid(LocalizedStringResource("This request is too large for a QR code. Shorten its text or select fewer types.", bundle: .package))
        }
        return url
    }

    static let page = "https://pulshealth.com/request"

    /// The same as a web address, which can be tapped in any message and has a
    /// page for someone without the app. What follows the # stays on the phone.
    public func webLink(now: Date = Date()) throws -> URL {
        let text = try link(now: now).absoluteString.replacingOccurrences(of: "puls://request?", with: Self.page + "/#")
        guard let url = URL(string: text) else {
            throw Invalid(LocalizedStringResource("The request link is damaged or unsupported.", bundle: .package))
        }
        return url
    }

    /// Whether a link is meant as a request for a file, valid or not.
    public static func recognizes(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "puls" && url.host()?.lowercased() == "request" || appLink(url.absoluteString) != nil
    }

    /// The link the app reads, out of the web address of a request.
    private static func appLink(_ text: String) -> String? {
        for start in [page + "/#", page + "#"] where text.lowercased().hasPrefix(start) {
            return "puls://request?" + text.dropFirst(start.count)
        }
        return nil
    }

    public static func parse(_ text: String, now: Date = Date()) throws -> DataRequest {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = appLink(trimmed) ?? trimmed
        guard text.utf8.count <= maximumLinkBytes,
              let c = URLComponents(string: text), c.scheme == "puls", c.host == "request",
              c.path.isEmpty, c.fragment == nil, c.user == nil, c.password == nil, c.port == nil,
              c.queryItems?.count == 1, let item = c.queryItems?.first, item.name == "data",
              let encoded = item.value, !encoded.isEmpty,
              encoded.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else {
            throw Invalid(LocalizedStringResource("That isn't a supported PulsHealth request link.", bundle: .package))
        }
        var base64 = encoded.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64) else { throw Invalid(LocalizedStringResource("The request link is damaged.", bundle: .package)) }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .millisecondsSince1970
        let request: DataRequest
        do { request = try decoder.decode(DataRequest.self, from: data) }
        catch { throw Invalid(LocalizedStringResource("The request link is damaged or unsupported.", bundle: .package)) }
        try request.validate(now: now)
        return request
    }
}
