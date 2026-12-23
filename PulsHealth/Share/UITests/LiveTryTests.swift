import XCTest

/// Joins a real test business as a made-up person. Only by hand:
/// `TEST_RUNNER_PULS_LIVE_CODE=<code> xcodebuild test …`, on a simulator that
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
        } else { XCTFail("No request") }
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
        guard start.exists else { if !quick.exists { XCTFail("No survey") }; return }
        scroll(to: start)
        start.tap()
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 1)
            if app.buttons["survey.send.continue"].exists { app.buttons["survey.send.continue"].tap() }
            if app.buttons["survey.done"].waitForExistence(timeout: 2) { capture("survey sent"); return app.buttons["survey.done"].tap() }
            if app.buttons["survey.skip"].exists { app.buttons["survey.skip"].tap(); continue }
            for answer in ["5", "Yes", "Well", "Good"] where app.buttons[answer].exists { app.buttons[answer].tap(); break }
            if app.buttons["survey.next"].isEnabled { app.buttons["survey.next"].tap() } else { capture("a question it can't answer") }
        }
        capture("survey not sent")
        XCTFail("The survey was not sent")
    }
}
