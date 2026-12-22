import XCTest

/// Walks Explore, a type's page, Export, Profile and a type's sync page over
/// invented data, and keeps a screenshot of each. Set the simulator's look
/// first (`xcrun simctl ui <udid> appearance dark`) for dark pictures.
@MainActor
final class ScreenTests: XCTestCase {
    private var app: XCUIApplication!

    func testExploreAndTypePages() {
        launch("explore")
        capture("explore")

        open("Heart Rate")
        XCTAssertTrue(app.staticTexts["Daily average"].waitForExistence(timeout: 5), "The chart opens the page")
        XCTAssertTrue(app.buttons["Chart options"].exists)
        capture("heart rate")
        scroll(to: "Range")
        XCTAssertTrue(app.staticTexts["Lowest"].exists)
        capture("heart rate, range")
        scroll(to: "How it’s recorded")
        XCTAssertTrue(app.staticTexts["Usually every"].exists)
        capture("heart rate, recording")

        launch("explore")
        open("Steps")
        capture("steps")

        launch("explore")
        open("Sleep Stages")
        capture("sleep")
        app.buttons["About these values"].tap()
        XCTAssertTrue(app.staticTexts["Asleep REM"].firstMatch.waitForExistence(timeout: 5))
        capture("sleep, values explained")
    }

    func testTypePagesBeforeTheirFirstAnalysis() {
        let unanalyzed = ["-PulsFixtureUnanalyzed", "YES"]
        for type in ["Heart Rate", "Sleep Stages", "Workouts"] {
            launch("explore", extra: unanalyzed)
            open(type)
            XCTAssertTrue(app.buttons["Analyze"].waitForExistence(timeout: 5), type)
            XCTAssertTrue(app.staticTexts["Since"].exists, "What is known already shows")
            capture("\(type), not analyzed")
        }
        XCTAssertFalse(app.buttons["Chart options"].exists, "Workouts have no values chart")

        // A type with no known data: its description and the button, no chart.
        launch("explore", extra: unanalyzed + ["-PulsInitialType", "HKQuantityTypeIdentifierRestingHeartRate"])
        XCTAssertTrue(app.buttons["Analyze"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Chart options"].exists)
        capture("Resting Heart Rate, no known data")
    }

    /// The same picker opens from every version of Export that is on trial.
    func testExportTrials() {
        for trial in ["oneList", "readyMade", "preview"] {
            launch("export", extra: ["-export.trial", trial])
            capture("export \(trial), empty")
            switch trial {
            case "readyMade":
                app.staticTexts["Heart"].tap()
                XCTAssertTrue(app.navigationBars["Heart"].waitForExistence(timeout: 5))
                capture("export \(trial), heart")
                back()
                app.staticTexts["Your own"].tap()
                app.staticTexts["Choose data"].tap()
            case "preview": app.buttons["choose data"].tap()
            default: app.staticTexts["Choose data"].tap()
            }
            XCTAssertTrue(app.navigationBars["Choose data"].waitForExistence(timeout: 5), trial)
            capture("export \(trial), picker")
            app.navigationBars.buttons["Quick choices"].tap()
            app.buttons["Common Set"].tap()
            app.buttons["Heart"].firstMatch.tap()
            XCTAssertTrue(app.buttons["Heart Rate"].firstMatch.isSelected, trial)
            capture("export \(trial), picker, heart open")
            app.buttons["How much of Heart Rate"].tap()
            capture("export \(trial), picker, how much")
            app.buttons["Daily average"].firstMatch.tap()
            back()
            capture("export \(trial), filled")
        }
    }

    func testExportWorkoutsHaveTheirOwnPage() {
        launch("export", extra: ["-export.trial", "current"])
        XCTAssertFalse(app.buttons["Clear"].exists, "Nothing is selected yet")
        app.staticTexts["Raw Samples"].tap()
        XCTAssertTrue(app.navigationBars["Raw Samples"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Workouts"].exists, "Workouts have their own page")
        capture("export, data types")
        app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap()
        app.buttons["Common Set"].tap()
        back()
        XCTAssertTrue(app.buttons["Clear"].waitForExistence(timeout: 5))
        capture("export")
        app.staticTexts["More options"].tap()
        XCTAssertTrue(app.navigationBars["More options"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Date and time"].exists)
        XCTAssertTrue(app.switches["Readable type names"].exists)
        capture("export, more options")
        app.swipeUp()
        capture("export, more options, end")
        back()
        app.staticTexts["Workouts"].tap()
        let include = app.switches["Include workouts"]
        XCTAssertTrue(include.waitForExistence(timeout: 5))
        XCTAssertEqual(include.value as? String, "1", "The common set has workouts")
        capture("export, workouts")
        back()
        app.staticTexts["Aggregates"].tap()
        XCTAssertTrue(app.navigationBars["Aggregates"].waitForExistence(timeout: 5))
        capture("export, aggregates")
    }

    func testProfileKeepsDeleteAccountInPlainView() {
        launch("settings")
        capture("settings")
        app.staticTexts["Your profile"].tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 5))
        let delete = app.descendants(matching: .any)["Delete Account"].firstMatch
        XCTAssertTrue(delete.isHittable)
        XCTAssertFalse(app.navigationBars["Profile"].buttons["Save"].isEnabled, "Nothing to save yet")
        capture("profile")
        // The label carries the row's title and whatever the field adds to it.
        let name = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Name'")).firstMatch
        name.tap(); name.typeText("Test")
        XCTAssertTrue(app.navigationBars["Profile"].buttons["Save"].isEnabled)
    }

    func testTypeSyncPageKeepsTheRestUnderTechnicalDetails() {
        launch("explore", extra: ["-PulsPreviewTypeSync", "YES"])
        XCTAssertTrue(app.staticTexts["Readings sent"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["First sync complete"].exists)
        capture("type sync")
        app.staticTexts["Technical details"].tap()
        XCTAssertTrue(app.staticTexts["First sync complete"].waitForExistence(timeout: 5))
        capture("type sync, technical details")
    }

    // MARK: - Helpers

    private func launch(_ tab: String, extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = [
            "-PulsInitialTab", tab, "-onboardingCompleted", "YES", "-PulsFixtureProfiles", "YES",
            "-explore.collapsedGroups", "none", "-explore.hidesEmptyTypes", "YES",
        ] + extra
        app.launch()
        if app.buttons["Dismiss"].waitForExistence(timeout: 3) { app.buttons["Dismiss"].tap() }
    }

    private func open(_ type: String) {
        let row = app.buttons.containing(.staticText, identifier: type).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), type)
        row.tap()
        XCTAssertTrue(app.navigationBars[type].waitForExistence(timeout: 5), type)
    }

    private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    /// Drags without a flick until the text sits near the top.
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
    }

    private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 1) // Let charts and transitions finish.
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
