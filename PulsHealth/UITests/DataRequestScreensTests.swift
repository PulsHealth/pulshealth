import XCTest

/// Asking someone for data and answering such a request, as far as either goes
/// without an account or Health data. Every screen is kept as a picture.
@MainActor
final class DataRequestScreensTests: XCTestCase {
    private func launchConnections() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsInitialTab", "sync", "-onboardingCompleted", "YES"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 15))
        if app.buttons["Dismiss"].exists { app.buttons["Dismiss"].tap() }
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 1) // Let a transition finish first.
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name; picture.lifetime = .keepAlways; add(picture)
    }

    /// Anything on screen that says `text`, whatever SwiftUI makes of its row.
    private func says(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Dates are relative, so the link stays valid; nothing about it is real.
    private func openFileRequest(
        in app: XCUIApplication, server: String?, isNamed: Bool = true, worksForDays: Double = 20
    ) throws {
        let day = DateFormatter()
        day.calendar = Calendar(identifier: .gregorian); day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        var request: [String: Any] = [
            "version": 1, "id": UUID().uuidString, "title": "Request from Eastside Running Club",
            "requester": "Eastside Running Club", "purpose": "To plan the spring training groups.",
            "contact": "coach@eastside.example", "format": "csv",
            "startDay": day.string(from: Date(timeIntervalSinceNow: -20 * 86_400)),
            "endDay": day.string(from: Date(timeIntervalSinceNow: -86_400)),
            "expiresAt": Int64(Date(timeIntervalSinceNow: worksForDays * 86_400).timeIntervalSince1970 * 1000),
            "metrics": [
                ["type": "HKQuantityTypeIdentifierStepCount", "function": "sum"],
                ["type": "HKQuantityTypeIdentifierBodyMass"], ["type": "HKCategoryTypeIdentifierSleepAnalysis"],
            ],
        ]
        if !isNamed {
            request["title"] = "Request for health data"; request["requester"] = "No name given"
            request["purpose"] = "Not given"; request["contact"] = "Not given"
        }
        if let server { request["destination"] = ["name": "Eastside", "url": "https://\(server)/upload"] }
        let data = try JSONSerialization.data(withJSONObject: request).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        app.open(try XCTUnwrap(URL(string: "puls://request?data=\(data)")))
        guard worksForDays > 0 else { return }
        XCTAssertTrue(app.staticTexts["Share a copy of your data?"].waitForExistence(timeout: 15))
    }

    func testAnExpiredRequestSaysSo() throws {
        let app = launchConnections()
        try openFileRequest(in: app, server: nil, worksForDays: -1)
        let alert = app.alerts["Request Could Not Be Opened"]
        XCTAssertTrue(alert.waitForExistence(timeout: 15))
        XCTAssertTrue(alert.staticTexts["This request has expired. Ask for a new link."].exists)
        capture(app, "Expired file request")
        alert.buttons["OK"].tap()
        XCTAssertFalse(app.staticTexts["Share a copy of your data?"].exists)
    }

    func testAFileRequestIsReviewedTypeByType() throws {
        let app = launchConnections()
        try openFileRequest(in: app, server: nil)
        let create = app.buttons["dataRequest.continue"]
        XCTAssertEqual(create.label, "Create File")
        XCTAssertFalse(app.staticTexts["dataRequest.agreement"].exists, "the share sheet is where they choose")
        capture(app, "File request")
        for toggle in app.switches.allElementsBoundByIndex where toggle.value as? String == "1" {
            let knob = toggle.switches.firstMatch
            knob.exists ? knob.tap() : toggle.tap()
        }
        XCTAssertFalse(create.isEnabled, "with everything off there is nothing to make")
        let privacy = app.buttons["dataRequest.privacy"]
        privacy.tap()
        XCTAssertTrue(app.navigationBars["Privacy details"].waitForExistence(timeout: 5))
        capture(app, "File request, privacy details")
        app.navigationBars["Privacy details"].buttons.firstMatch.tap()
        app.navigationBars["Request"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 5))
    }

    func testAFileRequestWithoutANameSaysSo() throws {
        let app = launchConnections()
        try openFileRequest(in: app, server: nil, isNamed: false)
        XCTAssertTrue(app.staticTexts["No name given"].isHittable)
        XCTAssertFalse(says("Not given", in: app).exists, "what was left out is not shown as a reason")
        XCTAssertFalse(says("Request for health data", in: app).exists)
        capture(app, "File request without a name")
        app.navigationBars["Request"].buttons["Cancel"].tap()
    }

    func testAFileRequestForAServerSaysWhatContinueAgreesTo() throws {
        let app = launchConnections()
        try openFileRequest(in: app, server: "uploads.example.invalid")
        XCTAssertEqual(app.buttons["dataRequest.continue"].label, "Continue")
        XCTAssertTrue(app.staticTexts["dataRequest.agreement"].isHittable)
        XCTAssertTrue(
            says("uploads.example.invalid", in: app).isHittable,
            "the server is named, not only its nickname, before anyone scrolls")
        capture(app, "File request for a server")
        app.navigationBars["Request"].buttons["Cancel"].tap()
    }

    func testAFriendsRequestSaysWhatWasLeftOut() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsPreviewGroupReview", "friend", "-onboardingCompleted", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Share your data?"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["No name given"].exists)
        capture(app, "Friend's request")
        let row = says("Not specified", in: app)
        for _ in 0..<3 where !row.exists { app.swipeUp() }
        XCTAssertTrue(row.exists)
        XCTAssertFalse(says("Not given", in: app).exists)
        capture(app, "Friend's request, end")
    }

    func testAGroupRequestSaysWhenItEnds() {
        for (argument, dates) in [("date", "Today to "), ("noEnd", "From today, until you stop")] {
            let app = XCUIApplication()
            app.launchArguments = ["-PulsPreviewGroupReview", argument, "-onboardingCompleted", "YES"]
            app.launch()
            XCTAssertTrue(app.staticTexts["Share your data with this group?"].waitForExistence(timeout: 15))
            capture(app, "Group request, \(argument)")
            let row = says(dates, in: app)
            for _ in 0..<3 where !row.exists { app.swipeUp() }
            XCTAssertTrue(row.exists)
            app.swipeUp()
            XCTAssertTrue(app.buttons["collection.signIn.continue"].isHittable)
            capture(app, "Group request, \(argument), end")
        }
    }

    /// Data the request can't do without looks like the rest. Its switch goes
    /// back on, and only then is it called required.
    func testRequiredDataStaysOnAndSaysSo() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsPreviewGroupReview", "friend", "-onboardingCompleted", "YES"]
        app.launch()
        let needed = app.switches.matching(NSPredicate(format: "label CONTAINS 'Sleep Stages'")).firstMatch
        XCTAssertTrue(needed.waitForExistence(timeout: 15))
        XCTAssertTrue(needed.label.contains("Every reading"), "VoiceOver reads what is shared with the switch")
        XCTAssertEqual(needed.value as? String, "1")
        XCTAssertFalse(says("required", in: app).exists)
        XCTAssertFalse(says("needed", in: app).exists)
        capture(app, "Requested data")

        needed.switches.firstMatch.tap()
        let alert = app.alerts["Sleep Stages is required"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        capture(app, "Required data")
        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertEqual(needed.value as? String, "1")
        capture(app, "Requested data, after the alert")

        let optional = app.switches.matching(NSPredicate(format: "label CONTAINS 'Resting Heart Rate'")).firstMatch
        XCTAssertEqual(optional.value as? String, "0")
        optional.switches.firstMatch.tap()
        XCTAssertEqual(optional.value as? String, "1")
        optional.switches.firstMatch.tap()
        XCTAssertEqual(optional.value as? String, "0")
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
}
