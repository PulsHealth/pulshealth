import XCTest
import PulsHealthSync
@testable import PulsHealth

/// An invitation from its link to leaving, against `PreviewBusiness`.
@MainActor
final class MembershipTests: XCTestCase {
    private let directory = URL.temporaryDirectory.appending(path: "Memberships-\(UUID().uuidString)", directoryHint: .isDirectory)

    @MainActor private final class Asked { var selection: ExportSelection? }

    override func setUp() async throws { PreviewBusiness.reset() }

    private var models: [MembershipModel] = []

    override func tearDown() async throws {
        // A sync that goes on would check in during the next test.
        for _ in 0..<1_200 where models.contains(where: { !$0.syncing.isEmpty }) { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(models.allSatisfy(\.syncing.isEmpty), "Every sync ends")
        models = []
        try? FileManager.default.removeItem(at: directory)
    }

    private func model() -> MembershipModel {
        let model = MembershipModel(
            directory: directory, tokens: PreviewBusiness.tokens, client: PreviewBusiness.client)
        models.append(model)
        return model
    }

    private func link(_ text: String) throws -> MemberLink {
        guard case .member(let link) = try IncomingCode(text) else { throw CollectionError("Not an invitation") }
        return link
    }

    private func wait(_ what: String, until condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(condition(), what)
    }

    private func opened(_ model: MembershipModel, _ text: String = PreviewBusiness.gym) async throws -> MemberReview {
        XCTAssertTrue(model.open(try link(text)))
        try await wait("The invitation is read") { model.offer?.state != .loading }
        guard case .open(let review)? = model.offer?.state else { throw CollectionError("Not read") }
        return review
    }

    func testEveryScannerReadsInvitationsFromPulsHealthOnly() throws {
        XCTAssertEqual(try link(PreviewBusiness.gym), .join(host: "app.pulshealth.com", code: "PREVIEWGYM"))
        let page = "https://app.pulshealth.com/join/7KQ2M4XY"
        XCTAssertEqual(try link("Hi Rosa, join here:\n\(page)"), .join(host: "app.pulshealth.com", code: "7KQ2M4XY"))
        for host in ["example.com", "pulshealth.com.example.com", "app.pulshealth.com@example.com"] {
            XCTAssertThrowsError(try IncomingCode("puls://join?code=7KQ2M4XY&host=\(host)"), host) {
                guard case .unusable? = $0 as? IncomingCode.Failure else { return XCTFail(host) }
            }
        }
    }

    func testReadingAnInvitationSharesNothing() async throws {
        let model = model()
        let review = try await opened(model)
        XCTAssertEqual(review.business, "Northside Strength")
        XCTAssertEqual(PreviewBusiness.requests, ["GET /v1/join/PREVIEWGYM"])
        XCTAssertFalse(model.open(try link(PreviewBusiness.study)), "The one on screen stays")
        model.close()
        XCTAssertNil(model.offer)
        XCTAssertTrue(model.connections.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testJoiningAsksForHealthAccessAndComesBackAfterALaunch() async throws {
        let first = model()
        let review = try await opened(first)
        let routes = try XCTUnwrap(review.invitation.collection.items.first { $0.isRoutes })
        first.edit { $0.set(routes, on: false) }
        let asked = Asked()
        let joined = await first.join(as: "Rosa Klein") { asked.selection = $0 }
        XCTAssertTrue(joined)
        XCTAssertEqual(asked.selection?.includeWorkoutRoutes, false)
        XCTAssertNil(first.offer)
        let id = try XCTUnwrap(first.connections.first?.id)
        XCTAssertEqual(first.connectionToOpen, id)
        XCTAssertEqual(PreviewBusiness.tokenCount, 2)

        let second = model()
        await second.start()
        XCTAssertEqual(second.connections.map(\.id), [id])
        XCTAssertEqual(second.connections.first?.knownAs, "Rosa Klein")
        XCTAssertNil(second.connections.first?.isOn(routes), "It was off when joining, so it was not agreed to")
        // The same link leads to the connection it made.
        XCTAssertTrue(second.open(try link(PreviewBusiness.gym)))
        XCTAssertNil(second.offer)
        XCTAssertEqual(second.connectionToOpen, id)
    }

    func testPausingAndLeaving() async throws {
        let model = model()
        _ = try await opened(model)
        _ = await model.join(as: "Rosa Klein") { _ in }
        let id = try XCTUnwrap(model.connections.first?.id)
        await model.pause(id)
        try await wait("Paused") { model.connections.first?.isPausedByPerson == true }
        XCTAssertEqual(model.connections.first?.status(isSyncing: false, policy: .free), "Paused")
        await model.resume(id, skipping: false)
        XCTAssertNil(model.problem)
        try await wait("Resumed") { model.connections.first?.isPausedByPerson == false }

        await model.leave(id)
        XCTAssertTrue(model.connections.isEmpty)
        XCTAssertEqual(PreviewBusiness.tokenCount, 0)
        XCTAssertTrue(PreviewBusiness.requests.contains("POST /v1/connection/leave"))
        let later = self.model()
        await later.start()
        XCTAssertTrue(later.connections.isEmpty)
    }

    func testAnUnknownInvitationSaysWhy() async throws {
        let model = model()
        model.open(.join(host: "app.pulshealth.com", code: "NOTTHERE"))
        try await wait("Answered") { model.offer?.state != .loading }
        XCTAssertEqual(model.offer?.state, .failed("That invitation does not exist."))
    }
}
