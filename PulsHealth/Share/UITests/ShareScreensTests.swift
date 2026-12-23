import XCTest

/// Every screen of PulsHealth Share with a made-up gym (`PreviewBusiness`),
/// from the typed code to leaving. Each is kept as a picture.
final class ShareScreensTests: XCTestCase {
    private func launch(_ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsPreviewBusiness", "YES"] + more
        app.launch()
        XCTAssertTrue(app.textFields["code.field"].waitForExistence(timeout: 20))
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 1) // Let a transition finish first.
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name; picture.lifetime = .keepAlways; add(picture)
    }

    private func scroll(to element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
    }

    private func badge(_ tab: XCUIElement) -> String { tab.value as? String ?? "" }

    /// One that anyone can open, and one that needs a code.
    func testTheListLeadsToAnInvitation() {
        let app = launch()
        let study = app.buttons["open.1"]
        XCTAssertTrue(study.waitForExistence(timeout: 10))
        scroll(to: study, in: app)
        study.tap()
        XCTAssertTrue(app.staticTexts["Enter the code they gave you."].waitForExistence(timeout: 5))
        capture(app, "22 A code for the study")
        app.buttons["Cancel"].tap()
        let gym = app.buttons["open.0"]
        XCTAssertTrue(gym.waitForExistence(timeout: 5))
        scroll(to: gym, in: app)
        gym.tap()
        XCTAssertTrue(app.buttons["invitation.continue"].waitForExistence(timeout: 10))
    }

    /// The first screen and the code page, to look at in dark and with large text.
    func testTheListInDarkAndLargeText() {
        for (style, more) in [("dark", []), ("large", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])] {
            XCUIDevice.shared.appearance = style == "dark" ? .dark : .light
            let app = launch(more)
            let study = app.buttons["open.1"]
            XCTAssertTrue(study.waitForExistence(timeout: 10))
            capture(app, "23 Welcome \(style)")
            app.swipeUp()
            capture(app, "24 Welcome below \(style)")
            scroll(to: study, in: app)
            study.tap()
            XCTAssertTrue(app.staticTexts["Enter the code they gave you."].waitForExistence(timeout: 5))
            capture(app, "25 A code \(style)")
            app.terminate()
        }
        XCUIDevice.shared.appearance = .light
    }

    private func join(_ app: XCUIApplication, capturing: Bool = false) {
        let field = app.textFields["code.field"]
        if capturing { capture(app, "01 Welcome") }
        XCTAssertFalse(app.buttons["code.continue"].isEnabled)
        field.tap()
        field.typeText("PREVIEWGYM")
        app.buttons["code.continue"].tap()
        XCTAssertTrue(app.staticTexts["Share your training with your coach"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["invitation.agreement"].isHittable, "Continue never shows without what it agrees to")
        if capturing { capture(app, "02 Invitation") }
        app.buttons["invitation.continue"].tap()
        let name = app.textFields["invitation.knownAs"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let email = app.textFields["invitation.email"]
        XCTAssertLessThan(
            email.frame.maxY, app.buttons["invitation.identity.continue"].frame.minY, "Both fields show above the keyboard")
        name.tap()
        name.typeText("Rosa Klein")
        email.tap()
        email.typeText("rosa@example")
        XCTAssertFalse(app.buttons["invitation.identity.continue"].isEnabled, "Not an address yet")
        email.typeText(".com")
        if capturing { capture(app, "03 Who you are") }
        app.buttons["invitation.identity.continue"].tap()
        XCTAssertTrue(app.buttons["reminders.decline"].waitForExistence(timeout: 5))
        if capturing { capture(app, "04 Notifications") }
        app.buttons["reminders.decline"].tap()
        XCTAssertTrue(app.navigationBars["Sharing"].waitForExistence(timeout: 20), "Whoever just joined sees the status")
        if capturing { capture(app, "05 Sharing") }
        app.tabBars.buttons["Inbox"].tap()
        XCTAssertTrue(app.staticTexts["Weekly reflection"].waitForExistence(timeout: 20))
    }

    func testFromACodeToLeaving() {
        let app = launch()
        join(app, capturing: true)
        capture(app, "05 Inbox")
        let inbox = app.tabBars.buttons["Inbox"]
        XCTAssertNotNil(badge(inbox).rangeOfCharacter(from: .decimalDigits), "It counts what waits")
        app.buttons["quick.Good"].tap()

        scroll(to: app.buttons["survey.start"], in: app)
        app.buttons["survey.start"].tap()
        XCTAssertTrue(app.buttons["survey.next"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["survey.next"].isEnabled)
        XCTAssertFalse(app.buttons["survey.skip"].exists, "The first one is required")
        app.buttons["7"].tap()
        capture(app, "06 A scale")
        app.buttons["survey.next"].tap()
        let text = app.descendants(matching: .any)["survey.text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        text.typeText("Right knee, a little")
        capture(app, "07 Words")
        app.buttons["survey.next"].tap()
        let number = app.textFields["survey.number"]
        XCTAssertTrue(number.waitForExistence(timeout: 5))
        number.typeText("78.5")
        capture(app, "08 A measurement")
        app.buttons["survey.skip"].tap()
        app.buttons["OK"].tap()
        capture(app, "09 A choice")
        app.buttons["survey.next"].tap()
        XCTAssertTrue(app.navigationBars["Check your answers"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Skipped"].exists)
        capture(app, "10 Check your answers")
        app.buttons["survey.send.continue"].tap()
        XCTAssertTrue(app.buttons["survey.done"].waitForExistence(timeout: 10))
        capture(app, "11 Sent")
        app.buttons["survey.done"].tap()

        let request = app.descendants(matching: .any)["home.request"].firstMatch
        XCTAssertTrue(request.waitForExistence(timeout: 5))
        scroll(to: request, in: app)
        request.tap()
        XCTAssertTrue(app.buttons["request.accept"].waitForExistence(timeout: 5))
        capture(app, "12 Share your sleep too")
        app.buttons["request.accept"].tap()

        XCTAssertTrue(app.staticTexts["Log anytime"].waitForExistence(timeout: 10))
        scroll(to: app.staticTexts["Messages"], in: app)
        capture(app, "13 Inbox with nothing to do")
        let empty = expectation(for: NSPredicate { _, _ in self.badge(inbox).isEmpty }, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [empty], timeout: 5), .completed, "Still \(badge(inbox)) with nothing to do")
        app.tabBars.buttons["Sharing"].tap()
        XCTAssertTrue(app.navigationBars["Sharing"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Sleep"].waitForExistence(timeout: 5), "What was added is listed")
        capture(app, "15 What you share")
        scroll(to: app.buttons["Leave"], in: app)
        capture(app, "16 Pause and leave")
        app.buttons["Leave"].tap()
        capture(app, "17 Leave")
        app.sheets.buttons["Leave"].firstMatch.exists
            ? app.sheets.buttons["Leave"].firstMatch.tap() : app.buttons.matching(identifier: "Leave").element(boundBy: 1).tap()
        XCTAssertTrue(app.textFields["code.field"].waitForExistence(timeout: 10), "Back at the start")
    }

    func testOneTapDetailsAndALog() {
        let app = launch()
        join(app)
        let good = app.buttons["quick.Good"]
        XCTAssertTrue(good.waitForExistence(timeout: 10))
        good.tap()
        XCTAssertTrue(app.descendants(matching: .any)["quick.chosen"].firstMatch.waitForExistence(timeout: 5))
        capture(app, "26 One tap")
        app.buttons["quick.details"].tap()
        XCTAssertTrue(app.staticTexts["Did anything hurt?"].waitForExistence(timeout: 5), "Not the first question again")
        app.buttons["No"].tap()
        capture(app, "27 A detail")
        app.buttons["survey.next"].tap()
        app.buttons["survey.skip"].tap()
        XCTAssertTrue(app.staticTexts["Good"].waitForExistence(timeout: 5))
        app.buttons["survey.send.continue"].tap()
        XCTAssertTrue(app.buttons["survey.done"].waitForExistence(timeout: 10))
        app.buttons["survey.done"].tap()
        XCTAssertTrue(good.waitForNonExistence(timeout: 5))

        let energy = app.buttons["log.s4"]
        XCTAssertTrue(energy.waitForExistence(timeout: 5))
        scroll(to: energy, in: app)
        capture(app, "28 Log anytime")
        energy.tap()
        XCTAssertTrue(app.buttons["Normal"].waitForExistence(timeout: 5))
        app.buttons["Normal"].tap()
        capture(app, "29 A log")
        app.buttons["survey.next"].tap()
        XCTAssertTrue(app.buttons["survey.done"].waitForExistence(timeout: 10), "One question goes at once")
        app.buttons["survey.done"].tap()
        XCTAssertTrue(energy.waitForExistence(timeout: 5), "It is there for the next time")
    }

    func testAWrongCodeSaysSo() {
        let app = launch()
        let field = app.textFields["code.field"]
        field.tap()
        field.typeText("NOTTHERE")
        app.buttons["code.continue"].tap()
        XCTAssertTrue(app.staticTexts["That invitation does not exist."].waitForExistence(timeout: 10))
        capture(app, "18 A wrong code")
        app.buttons["Not Now"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
    }

    func testALinkOpensTheInvitation() {
        let app = launch()
        app.open(URL(string: "pulsshare://join?host=app.pulshealth.com&code=PREVIEWSTUDY")!)
        XCTAssertTrue(app.staticTexts["Share your sleep with this study"].waitForExistence(timeout: 15))
        capture(app, "19 A study")
    }
}
