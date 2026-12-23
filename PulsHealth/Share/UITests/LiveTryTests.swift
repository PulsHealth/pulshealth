import XCTest

/// Joins a real test business as a made-up person. Only by hand:
/// `TEST_RUNNER_PULS_LIVE_CODE=<code> TEST_RUNNER_PULS_LIVE_BUSINESS=<its name>
/// xcodebuild test …`, on a simulator that
/// holds made-up readings (`tools/simulator-seeder`). `PREVIEWGYM` rehearses it
/// without a server.
final class LiveTryTests: XCTestCase {
    private var app: XCUIApplication!

    private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "live \(name)"; picture.lifetime = .keepAlways; add(picture)
        // What the screen says, for a refusal's text.
        let words = XCTAttachment(string: app.debugDescription)
        words.name = "live \(name) text"; words.lifetime = .keepAlways; add(words)
    }

    private func scroll(to element: XCUIElement) {
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
    }

    /// iOS's own sheet, whose pages differ by what is asked. False if none came.
    @discardableResult
    private func allowHealth(waiting: TimeInterval) -> Bool {
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Select All' OR label == 'Turn On All'")).firstMatch
        guard all.waitForExistence(timeout: waiting) else { return false }
        capture("Health")
        all.tap()
        for _ in 0..<15 {
            // The first page's by identifier, since the app's own Continue is still
            // there underneath. The page about history has only the label.
            let next = [app.buttons["UIA.Health.Allow.Button"], app.buttons["Allow"]].map { $0.firstMatch }
                .first { $0.exists && $0.isEnabled && $0.isHittable }
            guard let next else {
                let recorded = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'All Recorded'")).firstMatch
                // The buttons come after a long list.
                if recorded.exists, recorded.isHittable { recorded.tap() } else { app.swipeUp(velocity: .fast) }
                Thread.sleep(forTimeInterval: 1)
                continue
            }
            let isLast = next.label == "Allow"
            next.tap()
            if isLast { return true }
            Thread.sleep(forTimeInterval: 1)
        }
        capture("Health not answered")
        return false
    }

    /// Made-up readings from Seeder, which must be installed. Its own test, so
    /// that they can be added before joining and again after.
    func testAddingReadings() throws {
        guard let what = ProcessInfo.processInfo.environment["PULS_LIVE_READINGS"], let link = URL(string: "pulsseed://\(what)") else {
            throw XCTSkip("Set TEST_RUNNER_PULS_LIVE_READINGS, for example to first")
        }
        app = XCUIApplication(bundleIdentifier: "test.puls.Seeder")
        XCUIDevice.shared.system.open(link)
        let open = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
        if open.waitForExistence(timeout: 5) { open.tap() }
        allowHealth(waiting: 10)
        let isDone = app.staticTexts["done \(what)"].waitForExistence(timeout: 60)
        capture("readings")
        XCTAssertTrue(isDone)
    }

    func testJoiningATestBusiness() throws {
        guard let code = ProcessInfo.processInfo.environment["PULS_LIVE_CODE"], !code.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_PULS_LIVE_CODE to try a test business")
        }
        app = XCUIApplication()
        if code.hasPrefix("PREVIEW") { app.launchArguments = ["-PulsPreviewBusiness", "YES", "-PulsPreviewHealth", "YES"] }
        app.launch()
        let field = app.textFields["code.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText(code)
        app.buttons["code.continue"].tap()
        let next = app.buttons["invitation.continue"]
        guard next.waitForExistence(timeout: 20) else { capture("no invitation"); return XCTFail("No invitation") }
        capture("invitation")
        // Never joins another business than the one that was meant.
        if let business = ProcessInfo.processInfo.environment["PULS_LIVE_BUSINESS"] {
            guard app.staticTexts[business].exists else { return XCTFail("Not an invitation from \(business)") }
        }
        next.tap()
        let name = app.textFields["invitation.knownAs"], email = app.textFields["invitation.email"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Rosa Klein")
        if email.exists { email.tap(); email.typeText("rosa@example.com") }
        app.buttons["invitation.identity.continue"].tap()
        let decline = app.buttons["reminders.decline"]
        if decline.waitForExistence(timeout: 5) { decline.tap() }
        XCTAssertTrue(allowHealth(waiting: 240), "The Health sheet")
        guard app.tabBars.buttons["Inbox"].waitForExistence(timeout: 60) else { capture("not joined"); return XCTFail("Not joined") }
        capture("joined")
        // The business's message and request take about ten seconds.
        let status = app.descendants(matching: .any)["home.status"].firstMatch
        for seconds in [15, 45] { Thread.sleep(forTimeInterval: TimeInterval(seconds)); capture("sharing after \(seconds) more seconds") }
        XCTAssertTrue(status.exists)

        answerWhatCame()
    }

    /// The same member again, after `testJoiningATestBusiness`.
    func testComingBack() throws {
        guard ProcessInfo.processInfo.environment["PULS_LIVE_BACK"] != nil else { throw XCTSkip("Set TEST_RUNNER_PULS_LIVE_BACK after joining") }
        app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Inbox"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 10)
        answerWhatCame()
    }

    /// A made-up workout while the app is in the background: the question comes as
    /// a notification, and a long press on it gives the answers.
    func testAnsweringAfterAWorkout() throws {
        guard ProcessInfo.processInfo.environment["PULS_LIVE_WORKOUT"] != nil else { throw XCTSkip("Set TEST_RUNNER_PULS_LIVE_WORKOUT after joining: allow switches banners on first") }
        app = XCUIApplication()
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertTrue(app.tabBars.buttons["Sharing"].waitForExistence(timeout: 20))
        // Who said Not Now when joining gets it quietly, without a banner.
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        for name in ["Apps", "PulsHealth Share", "Notifications"] {
            let row = settings.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            _ = row.waitForExistence(timeout: 5)
            for _ in 0..<8 where !(row.exists && row.isHittable) { settings.swipeUp() }
            guard row.exists else { keep("settings"); return XCTFail("No \(name) in \(settings.debugDescription)") }
            row.tap()
        }
        Thread.sleep(forTimeInterval: 2)
        keep("settings before")
        // The circles: a tap on their labels does nothing.
        if ProcessInfo.processInfo.environment["PULS_LIVE_WORKOUT"] == "allow" {
            for x in [0.2, 0.8] { settings.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.45)).tap() }
        }
        Thread.sleep(forTimeInterval: 1)
        keep("settings after")

        let seeder = XCUIApplication(bundleIdentifier: "test.puls.Seeder")
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: "pulsseed://run")))
        if springboard.buttons["Open"].waitForExistence(timeout: 3) { springboard.buttons["Open"].tap() }
        XCTAssertTrue(seeder.staticTexts["done run"].waitForExistence(timeout: 20))
        let question = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'How did it feel?'")).firstMatch
        let came = question.waitForExistence(timeout: 30)
        keep("notification")
        if came {
            // Pulling a banner down opens it, with its answers.
            question.press(forDuration: 0.2, thenDragTo: springboard.windows.firstMatch)
            let good = springboard.buttons["Good"]
            let hasAnswers = good.waitForExistence(timeout: 5)
            keep("answers")
            XCTAssertTrue(hasAnswers)
            if hasAnswers { good.tap() }
            Thread.sleep(forTimeInterval: 8)
        }
        app.activate()
        Thread.sleep(forTimeInterval: 2)
        app.tabBars.buttons["Inbox"].tap()
        Thread.sleep(forTimeInterval: 3)
        capture("inbox after the workout")
        XCTAssertTrue(came, "The question came as a notification")
    }

    private func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "live \(name)"; picture.lifetime = .keepAlways; add(picture)
    }

    private func answerWhatCame() {
        app.tabBars.buttons["Inbox"].tap()
        app.swipeDown()
        capture("inbox")
        let request = app.descendants(matching: .any)["home.request"].firstMatch
        if request.exists {
            scroll(to: request)
            request.tap()
            app.buttons["request.accept"].tap()
            allowHealth(waiting: 30)
            Thread.sleep(forTimeInterval: 5)
            capture("request answered")
        } // None is right too: the invitation may already have asked for it all.
        answerASurvey()
        app.tabBars.buttons["Sharing"].tap()
        capture("sharing at the end")
    }

    /// With one tap where that is offered, or by the first answer to each question.
    private func answerASurvey() {
        let quick = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'quick.' AND identifier != 'quick.details'")).firstMatch
        if quick.exists {
            quick.tap()
            Thread.sleep(forTimeInterval: 5)
            capture("one tap")
        }
        let start = app.buttons["survey.start"].firstMatch
        guard start.exists else { XCTAssertTrue(quick.exists || app.staticTexts["Answered surveys"].exists, "No survey"); return }
        scroll(to: start)
        start.tap()
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 1)
            if app.buttons["survey.send.continue"].exists { app.buttons["survey.send.continue"].tap() }
            if app.buttons["survey.done"].waitForExistence(timeout: 2) { capture("survey sent"); return app.buttons["survey.done"].tap() }
            if app.buttons["survey.skip"].exists { app.buttons["survey.skip"].tap(); continue }
            let text = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
            if text.exists { text.tap(); text.typeText(text.identifier == "survey.number" ? "7" : "A test answer") }
            for answer in ["5", "Yes", "Well", "Good"] where app.buttons[answer].exists { app.buttons[answer].tap(); break }
            if app.buttons["survey.next"].isEnabled { app.buttons["survey.next"].tap() } else { capture("a question it can't answer") }
        }
        capture("survey not sent")
        XCTFail("The survey was not sent")
    }
}
