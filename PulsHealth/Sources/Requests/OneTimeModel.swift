import Foundation
import Observation
import PulsHealthSync
import UIKit

/// `OneTimeSender`, or a test's stand-in for it.
protocol CopySending: Sendable {
    func testConnection() async -> ConnectionTestResult
    func send(progress: (@Sendable (Int) -> Void)?) async throws -> OneTimeSender.Result
    var counts: [String: OneTimeSender.Count] { get async }
    func discard() async
}

extension OneTimeSender: CopySending {}

/// A one-time link, from its review to the end of the copy it sends.
///
/// It holds no reference to the app's engine or configuration, so nothing here
/// can change what the person syncs. The one thing kept afterwards is a line
/// in the person's own list of sent copies (`SentCopies`).
@MainActor @Observable
final class OneTimeModel {
    enum Phase: Equatable {
        case reviewing
        /// How many records and days the server has acknowledged.
        case sending(Int)
        case sent(OneTimeSender.Result)
    }

    /// Nil when no link is open. Continue sends what this says.
    private(set) var review: OneTimeReview?
    private(set) var phase = Phase.reviewing
    /// Why the last Continue did not finish.
    private(set) var problem: String?
    /// The copies this iPhone has sent, newest first.
    private(set) var copies: [SentCopy] = []

    var isSending: Bool { if case .sending = phase { true } else { false } }

    typealias Authorize = @MainActor @Sendable (ExportSelection) async -> Void
    typealias MakeSender = @Sendable (PairingPayload, SetupSelection, Range<Date>) -> any CopySending
    @ObservationIgnored var accessPolicy: @MainActor () async -> SyncAccessPolicy = { .free }
    @ObservationIgnored private let makeSender: MakeSender
    @ObservationIgnored private let history: SentCopies
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Counts the sends: one that is ending may meet the next.
    @ObservationIgnored private var run = 0
    /// The copy under way. Kept after a stop, because it knows how far it got.
    @ObservationIgnored private var copy: Copy?

    private struct Copy {
        let sender: any CopySending
        let selection: SetupSelection
        let dates: Range<Date>
        /// Its entry in `copies`.
        let id = UUID()
    }

    init(
        history: SentCopies = SentCopies(),
        makeSender: @escaping MakeSender = {
            OneTimeSender(to: $0, selection: $1, dates: $2, phoneID: OneTimeModel.phoneID())
        }
    ) {
        self.history = history
        self.makeSender = makeSender
        // What a crash or a force-quit left behind: how far a copy got, no
        // health data. No copy survives a launch, so nothing needs it.
        OneTimeSender.removeAll()
        copies = history.load() ?? []
    }

    /// Made up on the first copy, and sent nowhere as it is (`OneTimeSender`).
    nonisolated private static func phoneID() -> String {
        let key = "oneTimePhoneID"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    // MARK: - The review

    /// False when a link is already open: the review on screen must be of the
    /// link that Continue accepts.
    func open(_ link: OneTimeLink) -> Bool {
        reloadCopies()
        let server = PairingConfirmation(
            payload: link.payload, connected: [], destination: .settings).serverLabel
        let earlier = copies.first { $0.server == server && $0.userID == link.payload.userID }
        guard review == nil, let opened = OneTimeReview(link: link, lastSent: earlier?.sentAt) else { return false }
        review = opened
        phase = .reviewing
        problem = nil
        return true
    }

    /// A switch on the review. Ignored while sending, so that what is sent is
    /// what was on screen when Continue was tapped.
    func edit(_ change: (inout SetupLinkReview) -> Void) {
        guard phase == .reviewing, review != nil else { return }
        change(&review!.request)
    }

    /// Cancel, or Done.
    func close() {
        guard !isSending else { return }
        review = nil
        phase = .reviewing
        problem = nil
        discardCopy()
    }

    // MARK: - Sending

    /// Continue: checks that the server takes the link, asks iOS for Health
    /// access and sends the copy. After a stop it sends the rest.
    func send(authorize: @escaping Authorize) {
        guard !isSending, review != nil else { return }
        phase = .sending(0)
        problem = nil
        run += 1
        let run = self.run
        task = Task { [weak self] in
            UIApplication.shared.isIdleTimerDisabled = true
            let inTime = await BackgroundExecution.run("One-time copy") { [weak self] in
                await self?.perform(authorize)
            }
            // Continue was tapped again while this one was ending: the new one
            // goes on, and must not be ended here.
            guard self?.run == run else { return }
            UIApplication.shared.isIdleTimerDisabled = false
            self?.finish(inTime: inTime)
        }
    }

    func stop() { task?.cancel() }

    private func finish(inTime: Bool) {
        task = nil
        guard isSending else {
            if !inTime, phase == .reviewing { problem = Self.outOfTime }
            return
        }
        // Stopped before the first record: there is no rest to send.
        phase = .reviewing
        problem = inTime ? nil : Self.outOfTime
    }

    private static let outOfTime = String(
        localized: "iOS paused PulsHealth in the background. Tap Continue to send the rest, and keep PulsHealth open.")

    private func perform(_ authorize: @escaping Authorize) async {
        guard let review else { return }
        let policy = await accessPolicy()
        guard review.canContinue(policy), let dates = review.dates(policy) else {
            phase = .reviewing
            return
        }
        let selection = review.request.selection
        // A changed choice, or a changed plan, is another copy.
        if let copy, copy.selection != selection || copy.dates != dates { discardCopy() }
        let copy = self.copy ?? Copy(
            sender: makeSender(review.link.payload, selection, dates), selection: selection, dates: dates)
        self.copy = copy

        // First, because until the server has said yes there is nothing to ask
        // iOS for. It gets the token and a random device ID, no health data.
        let connection = await copy.sender.testConnection()
        guard !Task.isCancelled else { return }
        if let problem = SetupLinkReview.problem(for: connection) {
            fail(problem)
            return
        }
        await authorize(selection.exportSelection)
        guard !Task.isCancelled else { return }

        do {
            let result = try await copy.sender.send { [weak self] count in
                Task { @MainActor [weak self] in self?.advance(copy, to: count) }
            }
            if result.counts.isEmpty {
                fail(Self.nothingSent(result))
                return
            }
            record(copy, types: Set(result.counts.keys), isComplete: result.issues.isEmpty)
            phase = .sent(result)
        } catch {
            let sent = await copy.sender.counts
            if !sent.isEmpty { record(copy, types: Set(sent.keys), isComplete: false) }
            fail(Self.reason(error, hasSent: !sent.isEmpty))
        }
    }

    private func fail(_ message: String) {
        phase = .reviewing
        problem = message
    }

    /// Late calls are possible: each comes in a task of its own.
    private func advance(_ copy: Copy, to count: Int) {
        guard case .sending(let shown) = phase, self.copy?.id == copy.id else { return }
        // Noted at the first record, not the last, so the list is right even
        // if the app is closed before the end.
        if !copies.contains(where: { $0.id == copy.id }) {
            record(copy, types: copy.selection.typeIdentifiers, isComplete: false)
        }
        phase = .sending(max(shown, count))
    }

    private func discardCopy() {
        guard let copy else { return }
        self.copy = nil
        Task { await copy.sender.discard() }
    }

    // MARK: - What it says

    private static func nothingSent(_ result: OneTimeSender.Result) -> String {
        result.issues.first.map {
            String(localized: "Nothing was sent. \($0.message).", comment: "%@ is the reason, a sentence without its period")
        } ?? String(
            localized: "Nothing was sent: PulsHealth found no data for these dates. If you expected some, check its access in the Settings app, under Privacy & Security → Health.")
    }

    private static func reason(_ error: any Error, hasSent: Bool) -> String {
        let rest = hasSent
            ? String(localized: "What was already sent stays on the server. Tap Continue to send the rest.")
            : String(localized: "Nothing was sent.")
        switch error {
        case is CancellationError:
            return sentences(String(localized: "Stopped.", comment: "A sentence of its own: the person stopped the sending"), rest)
        case HealthExportError.deviceLocked:
            return sentences(String(localized: "Health can’t be read while the iPhone is locked."), rest)
        case TransportError.serverError(status: 401, body: _), TransportError.serverError(status: 403, body: _):
            return String(localized: "The server no longer accepts this link. Ask whoever sent it for a new one.")
        case is TransportError:
            return sentences(String(localized: "The server stopped answering."), rest)
        default:
            return sentences(String(localized: "Something went wrong."), rest)
        }
    }

    // MARK: - The list of sent copies

    /// Takes one off the list. It stays on the server it was sent to.
    func removeCopy(_ id: UUID) {
        guard reloadCopies() else { return }
        copies.removeAll { $0.id == id }
        try? history.save(copies)
    }

    private func record(_ copy: Copy, types: Set<String>, isComplete: Bool) {
        guard let request = review?.request else { return }
        let entry = SentCopy(
            id: copy.id, server: request.serverLabel, userID: request.payload.userID,
            dates: copy.dates, types: Array(types), isComplete: isComplete)
        let readable = reloadCopies()
        copies.removeAll { $0.id == copy.id }
        copies.insert(entry, at: 0)
        if readable { try? history.save(copies) }
    }

    /// The file can be unreadable at launch, before the first unlock, so it is
    /// read again before it is used or replaced.
    @discardableResult
    private func reloadCopies() -> Bool {
        guard let stored = history.load() else { return false }
        copies = stored
        return true
    }
}
