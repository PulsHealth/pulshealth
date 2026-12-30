@testable import PulsHealthShare
@testable import PulsHealthSync
import SwiftUI
import XCTest

/// Not for merging: what one upload's report costs PulsHealth Share's screens.
@MainActor
final class ShareLoadBenchmark: XCTestCase {
    @Observable final class Holder { var record: MemberRecord; init(_ record: MemberRecord) { self.record = record } }
    struct Host: View {
        let holder: Holder
        var body: some View { HomeView(record: holder.record, hasTried: true) }
    }

    private static func mainCPU() -> Double {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
    }

    func testReports() async throws {
        PreviewBusiness.reset()
        let directory = URL.temporaryDirectory.appending(path: "ShareLoad-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = MembershipModel(
            directory: directory, tokens: PreviewBusiness.tokens, client: PreviewBusiness.client, receivesInbox: true,
            recentHealth: PreviewBusiness.recentHealth)
        let app = AppModel(memberships: model, directory: directory.appending(path: "HealthAccess"))
        guard case .member(let link) = try IncomingCode("preview-gym") else { return XCTFail() }
        model.open(link)
        while model.offer?.state == .loading { try await Task.sleep(for: .milliseconds(25)) }
        _ = await model.join(as: "Rosa Klein") { _ in }
        while !model.syncing.isEmpty { try await Task.sleep(for: .milliseconds(25)) }
        let holder = Holder(try XCTUnwrap(model.connections.first))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Host(holder: holder).environment(app))
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(3))
        let before = Self.mainCPU(), count = 200
        for index in 0..<count {
            for item in holder.record.connection.selection { holder.record.sent[item] = Date(timeIntervalSinceNow: Double(index)) }
            model.onChange()
            try await Task.sleep(for: .milliseconds(20))
        }
        print("BENCH Share: \(String(format: "%.1f", (Self.mainCPU() - before) * 1_000 / Double(count))) ms of main thread a report")
        window.isHidden = true
    }
}
