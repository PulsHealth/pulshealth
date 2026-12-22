import XCTest

/// TRIAL BRANCH ONLY: photographs each design proposal before and after, in
/// light and dark, from invented data. Attachments are named
/// `<nn>-<screen>-<before|after>-<light|dark>`.
final class DesignTourTests: XCTestCase {
    private var app: XCUIApplication!
    private var look = "light"

    override func setUp() { continueAfterFailure = true }

    // XCUIDevice.appearance has no effect on the iOS 27.0 simulator, so set the
    // look before each test: `xcrun simctl ui <udid> appearance light|dark`.
    func testLight() { tour("light") }
    func testDark() { tour("dark") }
    func testProfileLight() { for after in [false, true] { profile(after: after) } }

    /// Round two of proposal 5: set the simulator's look, run, repeat for dark.
    func testRecordingLight() { recording("light") }
    func testRecordingDark() { recording("dark") }

    private func recording(_ name: String) {
        look = name
        for type in ["Heart Rate", "Sleep Stages"] {
            launch("explore", trial: "2,3,4,5,6"); open(type)
            scroll(to: "How it’s recorded")
            shot("05b-recording-\(type == "Heart Rate" ? "heart" : "sleep")")
        }
    }

    private func profile(after: Bool) {
        launch("settings", trial: after ? "8" : "none")
        app.staticTexts["User"].firstMatch.tap(); settle(); shot("08-profile-\(after ? "after" : "before")")
    }

    private func tour(_ name: String) {
        look = name
        for after in [false, true] {
            let when = after ? "after" : "before"
            func on(_ n: Int) -> String { after ? "\(n)" : "none" }

            launch("explore", trial: on(1)); shot("01-explore-\(when)")

            launch("explore", trial: on(2)); open("Heart Rate"); shot("02-type-top-\(when)")

            launch("explore", trial: on(3)); open("Heart Rate")
            if !after { scroll(to: "Aggregate preview") }
            shot("03-chart-\(when)")

            launch("explore", trial: on(4)); open("Heart Rate")
            scroll(to: after ? "Range" : "Value distribution"); shot("04-distribution-\(when)")

            launch("explore", trial: on(5)); open("Heart Rate")
            scroll(to: after ? "How it’s recorded" : "Sources and devices"); shot("05-recording-\(when)")

            launch("explore", trial: on(6)); open("Sleep Stages")
            scroll(to: "Values"); shot("06-sleep-values-\(when)")

            launch("settings", trial: on(7)); shot("07-settings-\(when)")
            app.swipeUp(); settle(); shot("07-settings-end-\(when)")

            profile(after: after)

            launch("export", trial: on(9))
            app.staticTexts[after ? "Every reading" : "Data types"].firstMatch.tap(); settle()
            shot("10-export-types-\(when)-current")
            app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()
            app.buttons["Common Set"].tap(); settle()
            app.navigationBars.buttons.element(boundBy: 0).tap(); settle()
            shot("09-export-\(when)")
            app.swipeUp(); settle()
            app.buttons["JSON"].firstMatch.tap(); settle(); shot("09-export-end-\(when)")

            launch("export", trial: on(10))
            app.staticTexts["Data types"].firstMatch.tap(); settle(); shot("10-types-\(when)")
            app.navigationBars.buttons.element(boundBy: 0).tap(); settle()
            app.staticTexts["Aggregated types"].firstMatch.tap(); settle(); shot("10-aggregates-\(when)")

            launch("explore", trial: on(11), extra: ["-PulsPreviewTypeSync", "YES"])
            shot("11-type-sync-\(when)")
        }
        // Everything together.
        launch("explore", trial: "all"); shot("99-all-explore")
        open("Heart Rate"); shot("99-all-heart-1")
        scroll(to: "Range"); shot("99-all-heart-2")
        launch("explore", trial: "all"); open("Steps"); shot("99-all-steps")
        launch("explore", trial: "all"); open("Sleep Stages"); shot("99-all-sleep")
    }

    private func launch(_ tab: String, trial: String, extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = [
            "-PulsInitialTab", tab, "-onboardingCompleted", "YES", "-PulsFixtureProfiles", "YES",
            "-explore.collapsedGroups", "none", "-explore.hidesEmptyTypes", "YES",
            "-PulsDesignTrial", trial,
        ] + extra
        app.launch()
        if app.buttons["Dismiss"].waitForExistence(timeout: 3) { app.buttons["Dismiss"].tap() }
        settle(1.5)
    }

    private func open(_ type: String) {
        let row = app.buttons.containing(.staticText, identifier: type).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), type)
        row.tap()
        XCTAssertTrue(app.navigationBars[type].waitForExistence(timeout: 5), type)
        settle(1.5)
    }

    /// Drags without a flick until the text sits under the navigation bar.
    private func scroll(to text: String) {
        let target = app.staticTexts[text].firstMatch
        for _ in 0..<14 {
            if target.exists, target.frame.minY < 230 { break }
            let distance = target.exists ? min(target.frame.minY - 170, 420) : 420
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.75))
            from.press(
                forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -distance)),
                withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        XCTAssertTrue(target.exists, text)
        settle()
    }

    private func settle(_ seconds: TimeInterval = 0.8) { Thread.sleep(forTimeInterval: seconds) }

    private func shot(_ name: String) {
        let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        capture.name = "\(name)-\(look)"
        capture.lifetime = .keepAlways
        add(capture)
    }
}
