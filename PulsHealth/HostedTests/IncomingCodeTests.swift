import XCTest
import PulsHealthSync
@testable import PulsHealth

/// Every scanner and paste field takes any PulsHealth code. A setup link
/// scanned under Data requests used to be turned away as an invalid invitation.
@MainActor
final class IncomingCodeTests: XCTestCase {
    private let values = "url=https%3A%2F%2Fsync.example.test&token=s3cr3t&user=5ea4d000-0000-4000-8000-000000000001"
    private let data = "&types=HKQuantityTypeIdentifierBodyMass&daily=HKQuantityTypeIdentifierStepCount"
    private let hosted = PulsHealthDatabase.viewerURL.absoluteString
        + "/collect/70000000-0000-4000-8000-000000000001#" + String(repeating: "a", count: 43)

    private func fileRequest(madeAt date: Date = Date()) throws -> String {
        try DataRequest(
            title: "Example", requester: "Example group", purpose: "Summary", contact: "contact@example.org",
            startDay: DataRequest.day(date.addingTimeInterval(-86400)), endDay: DataRequest.day(date),
            metrics: [.init(type: "HKQuantityTypeIdentifierStepCount", function: .sum)], format: .csv, now: date
        ).link(now: date).absoluteString
    }

    func testRecognizesPairingCodesAndSetupLinks() throws {
        guard case .pairing(let plain) = try IncomingCode("puls://pair?" + values) else { return XCTFail() }
        XCTAssertNil(plain.selection)
        for link in ["puls://pair?" + values + data, "https://pulshealth.com/setup/#" + values + data] {
            guard case .pairing(let setup) = try IncomingCode(link) else { return XCTFail(link) }
            XCTAssertNotNil(setup.selection, link)
        }
    }

    func testRecognizesOneTimeLinks() throws {
        for link in ["puls://once?" + values + data, "https://pulshealth.com/once/#" + values + data] {
            guard case .once(let copy) = try IncomingCode(link) else { return XCTFail(link) }
            XCTAssertEqual(copy.payload.serverURL.host, "sync.example.test")
        }
        XCTAssertThrowsError(try IncomingCode("puls://once?" + values + data + "&from=soon")) {
            XCTAssertEqual($0 as? IncomingCode.Failure, .unusable(OneTimeLink.Failure.incomplete.localizedDescription))
        }
    }

    func testRecognizesBothKindsOfRequestInsideAMessage() throws {
        for link in [try fileRequest(), hosted, "puls://collection?id=70000000-0000-4000-8000-000000000001"] {
            XCTAssertEqual(try IncomingCode(link), .request(link: link))
            XCTAssertEqual(try IncomingCode("Here is the request:\n<\(link)> Thanks"), .request(link: link))
        }
    }

    /// Nobody who makes a request is told how long its link works, so whoever
    /// scans an old one has to read why it does not open.
    func testAnOldRequestSaysThatItHasExpired() throws {
        let link = try fileRequest(madeAt: Date().addingTimeInterval(-40 * 86400))
        XCTAssertThrowsError(try IncomingCode(link)) {
            XCTAssertEqual($0 as? IncomingCode.Failure, .unusable("This request has expired. Ask for a new link."))
        }
    }

    func testSaysWhyACodeCannotBeUsed() {
        for text in ["", "WIFI:S:Example;;", "https://example.test/collect/1", "https://pulshealth.com/", "puls://other"] {
            XCTAssertThrowsError(try IncomingCode(text), text) {
                XCTAssertEqual($0 as? IncomingCode.Failure, .notAPulsHealthCode, text)
            }
        }
        let damaged = [
            "puls://request?data=AAAA", hosted + "x", "puls://pair?url=https%3A%2F%2Fsync.example.test&token=s3cr3t",
            "puls://pair?" + values.replacingOccurrences(of: "https", with: "ftp") + data,
        ]
        for text in damaged {
            XCTAssertThrowsError(try IncomingCode(text), text) {
                guard case .unusable(let reason)? = $0 as? IncomingCode.Failure else { return XCTFail(text) }
                XCTAssertFalse(reason.isEmpty)
                XCTAssertFalse(reason.contains("s3cr3t"), "a reason never shows the token")
            }
        }
    }
}
