import Foundation
import MessageUI
import Observation
import PulsHealthSync
import UIKit

@MainActor @Observable
final class DataRequestModel {
    var pending: DataRequest?
    var presented = false
    var error: String?
    private(set) var isBusy = false
    private(set) var progress: ExportProgress?
    private(set) var result: ExportResult?
    private(set) var receipt: RequestUploader.Receipt?
    private(set) var sharing = false
    /// Whether the email to the address the request names is open.
    private(set) var mailing = false
    private(set) var handedOff = false
    private(set) var sending = false
    private(set) var submissionID = UUID()
    /// Types the person switched off. Neither the file nor its summary has them.
    private(set) var declined: Set<String> = []
    /// The request as they answer it.
    private var answer: DataRequest? { pending?.answered(without: declined) }
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var directory: URL?
    @ObservationIgnored private var ranOutOfTime = false
    static var root: URL { FileManager.default.temporaryDirectory.appendingPathComponent("PulsHealthRequests", isDirectory: true) }

    /// Apple's Mail has an account on this iPhone. No other mail app counts.
    @ObservationIgnored var canSendMail: @MainActor () -> Bool = { MFMailComposeViewController.canSendMail() }

    typealias Generator = @Sendable (ExportRequest, ExportProgressHandler?) async throws -> ExportResult
    typealias Sender = @Sendable (URL, DataRequest, UUID) async throws -> RequestUploader.Receipt
    @ObservationIgnored var accessPolicy: @MainActor () async -> SyncAccessPolicy = { .free }
    @ObservationIgnored private let generate: Generator
    @ObservationIgnored private let upload: Sender

    init(clearStaging: Bool = true,
         generate: @escaping Generator = { request, progress in try await HealthExporter().run(request, progress: progress) },
         upload: @escaping Sender = { file, request, id in try await RequestUploader().upload(file: file, request: request, submissionID: id) }) {
        self.generate = generate; self.upload = upload
        if clearStaging { try? FileManager.default.removeItem(at: Self.root) }
    }

    /// First request wins until dismissed. Never replace a reviewed recipient during a run.
    func open(_ text: String) {
        guard pending == nil, !isBusy else { return }
        do { pending = try DataRequest.parse(text); declined = []; error = nil }
        catch { self.error = error.localizedDescription }
    }

    func includes(_ type: String) -> Bool { !declined.contains(type) }

    /// Only while there is no file: one that exists holds what was chosen then.
    func set(_ type: String, included: Bool) {
        guard !isBusy, result == nil else { return }
        if included { declined.remove(type) } else { declined.insert(type) }
    }

    var canStart: Bool { answer?.metrics.isEmpty == false }

    func discard() {
        guard !isBusy else { return }
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil; result = nil; progress = nil; receipt = nil; sharing = false; mailing = false
    }

    func close() {
        guard !isBusy else { return }
        discard(); pending = nil; declined = []; error = nil; handedOff = false; presented = false
    }
    func cancel() { task?.cancel() }
    private func runOutOfTime() { ranOutOfTime = true; cancel() }
    func showShare() { sharing = result != nil }
    func shareFinished(_ completed: Bool) {
        sharing = false
        if completed { discard(); handedOff = true }
    }
    func hideShare() { sharing = false }

    /// Mail holds an attachment in memory, and most mail services refuse one
    /// this big, so a larger file is for the share sheet.
    static let largestAttachment: Int64 = 20_000_000
    /// Whether the file can go into an email to the address the request names.
    var canEmail: Bool {
        guard pending?.email != nil, let result else { return false }
        return result.totalBytes <= Self.largestAttachment && canSendMail()
    }
    func showEmail() { mailing = canEmail }
    func emailFinished(sent: Bool) {
        mailing = false
        if sent { discard(); handedOff = true }
    }

    func start(configuration: SyncConfiguration, authorize: @escaping @MainActor (ExportSelection) async -> Void) {
        guard let request = answer, !request.metrics.isEmpty, !isBusy else { return }
        discard(); handedOff = false; error = nil; submissionID = UUID(); ranOutOfTime = false; isBusy = true
        task = Task { [weak self] in
            guard let self else { return }
            let assertion = UIApplication.shared.beginBackgroundTask(withName: "One-time health request") { [weak self] in
                MainActor.assumeIsolated { self?.runOutOfTime() }
            }
            UIApplication.shared.isIdleTimerDisabled = true
            defer {
                UIApplication.shared.isIdleTimerDisabled = false
                if assertion != .invalid { UIApplication.shared.endBackgroundTask(assertion) }
                isBusy = false; sending = false; task = nil
            }
            do {
                try request.validate()
                let requestedRange = try request.bounds()
                guard (await accessPolicy()).allowsExport(start: requestedRange.start) else {
                    error = String(localized: "This asks for more than the last 30 days, which needs PulsHealth Pro.")
                    return
                }
                await authorize(request.selection())
                try Task.checkCancellation()
                let range = try request.bounds()
                var isolated = configuration
                isolated.userID = UUID().uuidString.lowercased()
                isolated.startDate = range.start
                isolated.serverURL = nil; isolated.authToken = nil; isolated.signedInDatabaseURL = nil
                isolated.userName = nil; isolated.userEmail = nil
                isolated.userDateOfBirth = nil; isolated.userBiologicalSex = nil
                let output = Self.root.appendingPathComponent(submissionID.uuidString, isDirectory: true)
                directory = output
                var export = ExportRequest(selection: request.selection(), configuration: isolated,
                    startDate: range.start, endDate: range.end, format: request.format,
                    zipped: request.isZipped, outputDirectory: output)
                export.csvOptions = request.csvOptions ?? ExportCSVOptions()
                export.categoryLabels = TypeKnowledge.exportCategoryLabels
                export.dataRequest = request
                export.submissionID = submissionID
                let (updates, continuation) = AsyncStream.makeStream(of: ExportProgress.self, bufferingPolicy: .bufferingNewest(1))
                let display = Task { [weak self] in
                    for await update in updates { self?.progress = update }
                }
                let generated: ExportResult
                do { generated = try await generate(export, { continuation.yield($0) }) }
                catch { continuation.finish(); await display.value; throw error }
                continuation.finish(); await display.value
                result = generated
                try Task.checkCancellation()
                if request.destination != nil {
                    // The combined button authorizes automatic delivery of a complete extraction.
                    // A partial extraction requires a separate, explicit choice.
                    guard generated.isComplete, generated.notRepresented.isEmpty, generated.warnings.isEmpty else { return }
                    try await send(request, result: generated)
                } else if canEmail { mailing = true } else { sharing = true }
            } catch is CancellationError {
                let mayHaveArrived = sending
                discardAfterFailure()
                // Stopping needs no message, unless it may have come too late.
                error = mayHaveArrived ? String(localized: "Stopped. The file may already have arrived.")
                    : ranOutOfTime ? String(localized: "This stopped because PulsHealth was in the background. Try again and keep it open.") : nil
            } catch {
                self.error = error.localizedDescription
                if result == nil { discardAfterFailure() }
            }
        }
    }

    func retrySend() {
        guard !isBusy, let request = answer, let result else { return }
        isBusy = true; error = nil; ranOutOfTime = false
        task = Task { [weak self] in
            guard let self else { return }
            let assertion = UIApplication.shared.beginBackgroundTask(withName: "Send health request") { [weak self] in
                MainActor.assumeIsolated { self?.runOutOfTime() }
            }
            defer {
                if assertion != .invalid { UIApplication.shared.endBackgroundTask(assertion) }
                isBusy = false; sending = false; task = nil
            }
            do { try await send(request, result: result) }
            catch is CancellationError { error = String(localized: "Stopped. The file may already have arrived.") }
            catch { self.error = error.localizedDescription }
        }
    }

    private func send(_ request: DataRequest, result: ExportResult) async throws {
        guard let file = result.files.first else { return }
        sending = true
        receipt = try await upload(file, request, submissionID)
        HealthExporter.remove(result); self.result = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
    }
    private func discardAfterFailure() {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil; result = nil
    }
}
