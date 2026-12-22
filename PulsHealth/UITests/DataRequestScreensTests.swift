import XCTest

/// Asking someone for data and answering such a request, as far as either goes
/// without an account or Health data. Every screen is kept as a picture.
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

    private func openAskForData(_ app: XCUIApplication) {
        app.navigationBars.buttons["Add a connection"].tap()
        app.buttons["Share with someone"].tap()
        app.buttons["Ask someone for their data"].tap()
        XCTAssertTrue(app.navigationBars["Ask for data"].waitForExistence(timeout: 5))
    }

    /// A field keeps its name once it is filled in, so it is found by that.
    private func fill(_ field: String, with text: String, in app: XCUIApplication) {
        let element = app.textFields[field]
        for _ in 0..<5 where !element.exists || !element.isHittable { app.swipeUp() }
        element.tap()
        element.typeText(text + "\n")
    }

    private func chooseSteps(in app: XCUIApplication) {
        app.buttons["askForData.types"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap(); search.typeText("Steps")
        let steps = app.switches.firstMatch
        XCTAssertTrue(steps.waitForExistence(timeout: 5))
        steps.switches.firstMatch.exists ? steps.switches.firstMatch.tap() : steps.tap()
        XCTAssertEqual(steps.value as? String, "1")
        if app.navigationBars["Data"].exists == false { app.buttons["Cancel"].firstMatch.tap() }
        app.navigationBars["Data"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(says("One total a day", in: app).waitForExistence(timeout: 5))
    }

    func testAskingOnceMakesALink() {
        let app = launchConnections()
        openAskForData(app)
        let create = app.buttons["askForData.continue"]
        XCTAssertFalse(create.isEnabled)
        capture(app, "Ask for data, once, empty")
        chooseSteps(in: app)
        fill("Your name or group", with: "Eastside Running Club", in: app)
        fill("What it’s for", with: "To plan the spring training groups", in: app)
        fill("Email or link to reach you", with: "coach@eastside.example", in: app)
        capture(app, "Ask for data, once, filled in")
        XCTAssertTrue(create.isEnabled)
        create.tap()
        XCTAssertTrue(app.staticTexts["Your request is ready"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["requestLink.share"].isHittable)
        capture(app, "Your request is ready")
        app.navigationBars.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 5))
        XCTAssertFalse(says("Finish request setup", in: app).exists, "a request that exists leaves no draft")
    }

    func testAskingForOngoingDataOffersNoEndDate() {
        let app = launchConnections()
        openAskForData(app)
        app.buttons["Ongoing"].tap()
        XCTAssertTrue(says("Starts", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.datePickers["End date"].exists)
        capture(app, "Ask for data, ongoing, with an end date")
        app.buttons["askForData.ends"].firstMatch.tap()
        app.buttons["No end date"].firstMatch.tap()
        XCTAssertTrue(app.datePickers["End date"].waitForNonExistence(timeout: 5))
        capture(app, "Ask for data, ongoing, no end date")
        for _ in 0..<3 where !says("PulsHealth server", in: app).exists { app.swipeUp() }
        XCTAssertTrue(says("PulsHealth server", in: app).exists)
        capture(app, "Ask for data, ongoing, end")
    }

    /// Dates are relative, so the link stays valid; nothing about it is real.
    private func openFileRequest(in app: XCUIApplication, server: String?) throws {
        let day = DateFormatter()
        day.calendar = Calendar(identifier: .gregorian); day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        var request: [String: Any] = [
            "version": 1, "id": UUID().uuidString, "title": "Request from Eastside Running Club",
            "requester": "Eastside Running Club", "purpose": "To plan the spring training groups.",
            "contact": "coach@eastside.example", "format": "csv",
            "startDay": day.string(from: Date(timeIntervalSinceNow: -20 * 86_400)),
            "endDay": day.string(from: Date(timeIntervalSinceNow: -86_400)),
            "expiresAt": Int64(Date(timeIntervalSinceNow: 20 * 86_400).timeIntervalSince1970 * 1000),
            "metrics": [
                ["type": "HKQuantityTypeIdentifierStepCount", "function": "sum"],
                ["type": "HKQuantityTypeIdentifierBodyMass"], ["type": "HKCategoryTypeIdentifierSleepAnalysis"],
            ],
        ]
        if let server { request["destination"] = ["name": "Eastside", "url": "https://\(server)/upload"] }
        let data = try JSONSerialization.data(withJSONObject: request).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        app.open(try XCTUnwrap(URL(string: "puls://request?data=\(data)")))
        XCTAssertTrue(app.staticTexts["Share a copy of your data?"].waitForExistence(timeout: 15))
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
        for _ in 0..<5 where !privacy.exists || privacy.frame.maxY > create.frame.minY { app.swipeUp() }
        privacy.tap()
        XCTAssertTrue(app.navigationBars["Privacy details"].waitForExistence(timeout: 5))
        capture(app, "File request, privacy details")
        app.navigationBars["Privacy details"].buttons.firstMatch.tap()
        app.navigationBars["Request"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 5))
    }

    func testAFileRequestForAServerSaysWhatContinueAgreesTo() throws {
        let app = launchConnections()
        try openFileRequest(in: app, server: "uploads.example.invalid")
        XCTAssertEqual(app.buttons["dataRequest.continue"].label, "Continue")
        XCTAssertTrue(app.staticTexts["dataRequest.agreement"].isHittable)
        for _ in 0..<5 where !says("uploads.example.invalid", in: app).exists { app.swipeUp() }
        XCTAssertTrue(says("uploads.example.invalid", in: app).exists, "the server is named, not only its nickname")
        capture(app, "File request for a server")
        app.navigationBars["Request"].buttons["Cancel"].tap()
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
}
