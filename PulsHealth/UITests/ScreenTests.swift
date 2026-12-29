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
        scroll(to: "Values")
        app.buttons["About these values"].tap()
        XCTAssertTrue(app.staticTexts["Asleep REM"].firstMatch.waitForExistence(timeout: 5))
        capture("sleep, values explained")
    }

    func testTypePagesBeforeTheirFirstAnalysis() {
        let unanalyzed = ["-PulsFixtureUnanalyzed", "YES"]
        for type in ["Heart Rate", "Sleep Stages", "Workouts"] {
            launch("explore", extra: unanalyzed)
            open(type)
            if type == "Workouts" {
                XCTAssertFalse(app.buttons["Chart options"].exists, "Workouts have no values chart")
                scroll(to: "Since") // Below the time per week and the recent workouts.
            }
            XCTAssertTrue(app.buttons["Analyze"].waitForExistence(timeout: 5), type)
            XCTAssertTrue(app.staticTexts["Since"].exists, "What is known already shows")
            capture("\(type), not analyzed")
        }

        // A type with no known data: its description and the button, no chart.
        launch("explore", extra: unanalyzed + ["-PulsInitialType", "HKQuantityTypeIdentifierRestingHeartRate"])
        XCTAssertTrue(app.buttons["Analyze"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Chart options"].exists)
        capture("Resting Heart Rate, no known data")
    }

    /// A run with a route, then an hour of weights without one.
    func testWorkoutPages() {
        for (row, last) in [("Running", "Also recorded"), ("Functional Strength Training", "Heart rate after the workout")] {
            launch("explore", extra: ["-PulsInitialType", "HKWorkoutTypeIdentifier"])
            let workout = app.buttons.containing(.staticText, identifier: row).firstMatch
            XCTAssertTrue(workout.waitForExistence(timeout: 10), row)
            workout.tap()
            XCTAssertTrue(app.buttons["Share Workout"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons["Map"].exists, row == "Running", "Only a route has a map")
            sleep(4) // Apple's map, when there is a network.
            capture("workout, \(row), 1")
            for part in 2...6 {
                app.swipeUp(velocity: .slow)
                capture("workout, \(row), \(part)")
                if app.staticTexts[last].isHittable { break }
            }
        }
    }

    func testExportWorkoutsHaveTheirOwnPage() {
        launch("export")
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
        app.navigationBars.buttons["Quick choices"].tap()
        app.buttons["Match Raw Samples"].tap()
        app.buttons["Heart"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Heart Rate"].firstMatch.isSelected)
        capture("export, aggregates")
        app.buttons["Heart Rate aggregates"].tap()
        XCTAssertTrue(app.buttons["Daily maximum"].waitForExistence(timeout: 5))
        capture("export, aggregates, menu")
    }

    func testProfileKeepsDeleteAccountUnderAdvanced() {
        launch("settings")
        capture("settings")
        app.staticTexts["Your profile"].tap()
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 5))
        let delete = app.descendants(matching: .any)["Delete account"].firstMatch
        XCTAssertFalse(delete.exists)
        XCTAssertFalse(app.buttons["Clear Date of Birth"].exists)
        XCTAssertFalse(app.navigationBars["Profile"].buttons["Save"].isEnabled, "Nothing to save yet")
        capture("profile")
        app.staticTexts["Advanced"].tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        for _ in 0..<3 where !delete.isHittable { app.swipeUp() }
        XCTAssertTrue(delete.isHittable)
        capture("profile, advanced")
        app.swipeDown()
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

    func testActivityRingsPageShowsTheRings() {
        // Opened directly: with every type listed, its row is off the screen.
        launch("explore", extra: ["-PulsFixtureAllTypes", "YES", "-PulsInitialType", "HKActivitySummaryTypeIdentifier"])
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Readings per day"].exists)
        capture("activity rings")
        scroll(to: "Each day")
        app.buttons["Stand"].tap()
        XCTAssertTrue(app.staticTexts["Goal met"].exists)
        capture("activity rings, stand")
        app.buttons["1 y"].tap()
        capture("activity rings, year")
    }

    func testAWindowWithoutValuesSaysSoAndKeepsItsPicker() {
        launch("explore", extra: ["-PulsFixtureNoRecentValues", "YES"])
        open("Heart Rate")
        XCTAssertTrue(app.staticTexts["No values"].waitForExistence(timeout: 5))
        for window in ["7 d", "30 d", "1 y"] { XCTAssertTrue(app.buttons[window].exists, window) }
        capture("heart rate, no values")
        app.buttons["1 y"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No values"].waitForNonExistence(timeout: 5), "The year has values")
        capture("heart rate, a year with values")
    }

    func testAnOccasionalReadingShowsAsADot() {
        launch("explore", extra: [
            "-PulsFixtureAllTypes", "YES", "-PulsFixtureFewValues", "YES",
            "-PulsInitialType", "HKQuantityTypeIdentifierBodyMass",
        ])
        XCTAssertTrue(app.staticTexts["Daily average"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["1 y"].firstMatch.isSelected, "The month has one day in it, so the page opens on the year")
        capture("body weight, a year of occasional readings")
        app.buttons["30 d"].firstMatch.tap()
        XCTAssertFalse(app.staticTexts["No values"].waitForExistence(timeout: 2))
        capture("body weight, one reading in the month")
    }

    func testTheYearSaysWhenHealthAccessIsLimited() {
        launch("explore", extra: [
            "-PulsFixtureAllTypes", "YES", "-PulsFixtureFewValues", "YES", "-PulsFixtureLimitedHistory", "YES",
            "-PulsInitialType", "HKQuantityTypeIdentifierBodyMass",
        ])
        XCTAssertTrue(app.staticTexts["Daily average"].waitForExistence(timeout: 10))
        app.buttons["1 y"].firstMatch.tap()
        let details = app.buttons["About limited Health access"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["No values"].exists)
        capture("body weight, limited Health access")
        details.tap()
        XCTAssertTrue(app.staticTexts["About limited Health access"].waitForExistence(timeout: 5))
        capture("body weight, limited Health access explained")
    }

    func testPagesThatDrawTheirReadings() {
        let pages = [
            ("HKCategoryTypeIdentifierSleepAnalysis", "Average asleep"),
            ("HKWorkoutTypeIdentifier", "Weekly average"),
            ("HKDataTypeIdentifierStateOfMind", "How pleasant each entry was"),
            ("HKDataTypeIdentifierElectrocardiogram", "Recent recordings"),
            ("HKQuantityTypeIdentifierBloodPressureDiastolic", "mmHg, systolic over diastolic"),
        ]
        for (type, text) in pages {
            launch("explore", extra: ["-PulsFixtureAllTypes", "YES", "-PulsInitialType", type])
            XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 10), type)
            // Blood pressure keeps its counts, as every other measurement does.
            if !type.contains("BloodPressure") {
                XCTAssertFalse(app.staticTexts["Readings per day"].exists, type)
            }
            let year = app.buttons["1 y"].firstMatch
            if year.exists, year.isHittable { year.tap() }
            capture("\(type), year")
            app.swipeUp()
            capture("\(type), year, lower")
        }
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
        // A group can share its type's name: its header is "Workouts, 1", a count.
        let row = app.buttons.containing(.staticText, identifier: type)
            .matching(NSPredicate(format: "NOT label MATCHES '.*, [0-9]+'")).firstMatch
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
