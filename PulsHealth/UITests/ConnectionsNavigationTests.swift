import XCTest

final class ConnectionsNavigationTests: XCTestCase {
    private func launchConnections() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsInitialTab", "sync", "-onboardingCompleted", "YES"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 15))
        if app.buttons["Dismiss"].exists { app.buttons["Dismiss"].tap() }
        XCTAssertTrue(app.tabBars.buttons["Connections"].exists)
        return app
    }
    func testFullSelectionReviewKeepsApplyVisible() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsPreviewSyncReview", "YES", "-onboardingCompleted", "YES"]
        app.launch()
        let apply = app.buttons["syncReview.apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 15))
        XCTAssertTrue(apply.isHittable)
        Thread.sleep(forTimeInterval: 1) // Let the presentation finish before capturing the action bar.
        let overview = XCTAttachment(screenshot: app.screenshot())
        overview.name = "Full selection review"; overview.lifetime = .keepAlways; add(overview)
        app.buttons["syncReview.raw"].firstMatch.tap()
        XCTAssertTrue(apply.isHittable)
        Thread.sleep(forTimeInterval: 2) // Capture the expanded list after its transition.
        let expanded = XCTAttachment(screenshot: app.screenshot())
        expanded.name = "Expanded raw samples"; expanded.lifetime = .keepAlways; add(expanded)
        app.buttons["syncReview.raw"].firstMatch.tap()
        app.buttons["syncReview.aggregates"].firstMatch.tap()
        XCTAssertTrue(apply.isHittable)
        Thread.sleep(forTimeInterval: 2)
        let aggregates = XCTAttachment(screenshot: app.screenshot())
        aggregates.name = "Expanded daily aggregates"; aggregates.lifetime = .keepAlways; add(aggregates)
    }

    func testPulsHealthSetupWaitsForExplicitSignIn() {
        let app = launchConnections()
        app.navigationBars.buttons["Add a connection"].tap()
        XCTAssertTrue(app.navigationBars["Add a connection"].waitForExistence(timeout: 5))
        let choices = XCTAttachment(screenshot: app.screenshot())
        choices.name = "Add connection cards"; choices.lifetime = .keepAlways; add(choices)
        app.buttons["PulsHealth database"].tap()
        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["PulsHealth"].exists)
        XCTAssertEqual(app.state, .runningForeground)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "PulsHealth setup"; capture.lifetime = .keepAlways; add(capture)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Add a connection"].waitForExistence(timeout: 5))
    }
    func testNewDatabaseOpensReviewWithoutPoppingItAgain() {
        let app = launchConnections()
        app.navigationBars.buttons["Add a connection"].tap()
        app.buttons["Your database"].tap()
        let url = app.textFields["Database URL"]
        XCTAssertTrue(url.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Saved Databases"].exists)
        XCTAssertFalse(app.staticTexts["Your Own Server"].exists)
        XCTAssertFalse(app.staticTexts["PulsHealth Managed Server"].exists)
        url.tap(); url.typeText("https://example.invalid")
        let token = app.secureTextFields["Token"]
        token.tap(); token.typeText("synthetic-test-token")
        let addDatabase = app.buttons["Continue"]
        for _ in 0..<5 where !addDatabase.isHittable { app.swipeUp() }
        XCTAssertTrue(addDatabase.isHittable)
        addDatabase.tap()
        XCTAssertTrue(app.staticTexts["Ready for your first sync"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Review connection"].exists)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Database review"; capture.lifetime = .keepAlways; add(capture)
    }
    /// Opens a setup link in the running app and reads its review. Whether the
    /// sheet comes up over what is on screen is something only the app can show.
    private func openSetupLink(in app: XCUIApplication, capturedAs name: String) {
        app.open(URL(string: "puls://pair?url=https%3A%2F%2Fsync.example.invalid&token=synthetic-test-token"
            + "&user=5ea4d000-0000-4000-8000-000000000001"
            + "&types=HKQuantityTypeIdentifierBodyMass,HKQuantityTypeIdentifierBodyFatPercentage,HKWorkoutTypeIdentifier"
            + "&daily=HKQuantityTypeIdentifierStepCount&workouts=enhanced,routes")!)
        XCTAssertTrue(app.staticTexts["sync.example.invalid"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Send your data to this server?"].exists)
        XCTAssertTrue(app.switches.matching(NSPredicate(format: "label CONTAINS 'GPS routes'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["setupLink.continue"].isHittable)
        XCTAssertTrue(app.staticTexts["setupLink.agreement"].isHittable, "Continue never shows without what it agrees to")
        Thread.sleep(forTimeInterval: 1) // Let the presentation finish before capturing it.
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = name; capture.lifetime = .keepAlways; add(capture)

        // A row under the bar can call itself hittable, so go by where it is.
        let agreement = app.staticTexts["setupLink.agreement"]
        let privacy = app.buttons["setupLink.privacy"]
        // The sentence covers the list. A tap on it stays there.
        agreement.tap()
        XCTAssertFalse(app.navigationBars["Privacy details"].waitForExistence(timeout: 1))
        for _ in 0..<5 where !privacy.exists || privacy.frame.maxY > agreement.frame.minY { app.swipeUp() }
        XCTAssertLessThanOrEqual(privacy.frame.maxY, agreement.frame.minY)
        let end = XCTAttachment(screenshot: app.screenshot())
        end.name = name + ", end"; end.lifetime = .keepAlways; add(end)
        privacy.tap()
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'the name of the app or device'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["setupLink.continue"].exists, "Continue belongs to the review")
        let details = XCTAttachment(screenshot: app.screenshot())
        details.name = name + ", privacy details"; details.lifetime = .keepAlways; add(details)
        app.navigationBars["Privacy details"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Setup link"].waitForExistence(timeout: 5))
        app.navigationBars["Setup link"].buttons["Cancel"].tap()
    }
    func testASetupLinkIsReviewedOverTheConnectionsTab() {
        let app = launchConnections()
        openSetupLink(in: app, capturedAs: "Setup link over Connections")
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 5))
    }
    /// The screen is for data requests, but a setup link is what someone may
    /// have been sent.
    func testASetupLinkPastedAsADataRequestOpensItsReview() {
        let app = launchConnections()
        app.navigationBars.buttons["Add a connection"].tap()
        app.buttons["Data requests"].tap()
        app.buttons["Open request"].tap()
        let field = app.descendants(matching: .any)["openRequest.link"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("puls://pair?url=https%3A%2F%2Fsync.example.invalid&token=synthetic-test-token"
            + "&user=5ea4d000-0000-4000-8000-000000000001&types=HKQuantityTypeIdentifierBodyMass")
        app.buttons["Open Request"].tap()
        XCTAssertTrue(app.staticTexts["Send your data to this server?"].waitForExistence(timeout: 5))
        app.navigationBars["Setup link"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Open Request"].waitForExistence(timeout: 5))
    }
    /// The screen is for data requests; the link still leads to its own review.
    func testAOneTimeLinkPastedAsADataRequestOpensItsReview() {
        let link = "puls://once?url=https%3A%2F%2Fsync.example.invalid&token=synthetic-test-token"
            + "&user=5ea4d000-0000-4000-8000-000000000001&types=HKQuantityTypeIdentifierBodyMass"
        let app = launchConnections()
        app.navigationBars.buttons["Add a connection"].tap()
        app.buttons["Data requests"].tap()
        app.buttons["Open request"].tap()
        let field = app.descendants(matching: .any)["openRequest.link"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(link)
        app.buttons["Open Request"].tap()
        let title = app.staticTexts["Send a copy of your data to this server?"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        app.navigationBars["One-time link"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Open Request"].waitForExistence(timeout: 5))
    }
    func testASetupLinkIsReviewedOverTheFirstRun() {
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingCompleted", "NO", "-authorizationRequested", "NO"]
        app.launch()
        let welcome = app.staticTexts["Unlock your Health Data"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 15))
        openSetupLink(in: app, capturedAs: "Setup link over the first run")
        XCTAssertTrue(welcome.waitForExistence(timeout: 5), "Cancel goes back to the flow, not past it")
    }
    func testAOneTimeLinkIsReviewedOverTheConnectionsTab() {
        let app = launchConnections()
        app.open(URL(string: "puls://once?url=https%3A%2F%2Fsync.example.invalid&token=synthetic-test-token"
            + "&user=5ea4d000-0000-4000-8000-000000000001"
            + "&types=HKQuantityTypeIdentifierBodyMass&daily=HKQuantityTypeIdentifierStepCount")!)
        XCTAssertTrue(app.staticTexts["sync.example.invalid"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Send a copy of your data to this server?"].exists)
        XCTAssertTrue(app.buttons["oneTimeLink.continue"].isHittable)
        XCTAssertTrue(app.staticTexts["oneTimeLink.agreement"].isHittable, "Continue never shows without what it agrees to")
        Thread.sleep(forTimeInterval: 1) // Let the presentation finish before capturing it.
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "One-time link over Connections"; capture.lifetime = .keepAlways; add(capture)
        // The sentence covers the list. A tap on it stays there.
        app.staticTexts["oneTimeLink.agreement"].tap()
        XCTAssertFalse(app.navigationBars["Privacy details"].waitForExistence(timeout: 1))
        app.navigationBars["One-time link"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 5))
    }
    func testManualSetupAndDataRequestChoicesUseTheRootRouteRegistration() {
        let app = launchConnections()
        app.navigationBars.buttons["Add a connection"].tap()
        app.buttons["Your database"].tap()
        XCTAssertTrue(app.textFields["Database URL"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Add a connection"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Add a connection"].tap()
        app.buttons["Data requests"].tap()
        XCTAssertTrue(app.navigationBars["Data requests"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Open request"].exists)
        XCTAssertTrue(app.buttons["Create request"].exists)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Data request choices"; capture.lifetime = .keepAlways; add(capture)

    }
    func testExploreOffersExportWithoutConnectionChanges() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsInitialTab", "explore", "-onboardingCompleted", "YES", "-PulsFixtureProfiles", "YES"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Explore"].waitForExistence(timeout: 15))
        if app.buttons["Dismiss"].exists { app.buttons["Dismiss"].tap() }
        let search = app.textFields["Search data types"]
        search.tap(); search.typeText("Heart Rate")
        app.buttons.containing(.staticText, identifier: "Heart Rate").firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Heart Rate"].waitForExistence(timeout: 5))
        let exportMenu = app.buttons["typeActions.menu"]
        XCTAssertEqual(exportMenu.label, "Export")
        exportMenu.tap()
        XCTAssertTrue(app.buttons["Add to Export"].waitForExistence(timeout: 5))
        for title in ["Add to Sync…", "Manage Sync…", "Edit Sync Draft…", "Sync Details"] {
            XCTAssertFalse(app.buttons[title].exists)
        }
        app.buttons["Add to Export"].tap()
        XCTAssertTrue(app.buttons["typeActions.selectExport"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["typeActions.stageSync"].exists)
        app.buttons["typeActions.selectExport"].tap()
        XCTAssertTrue(app.buttons["Open Export"].waitForExistence(timeout: 5))
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Explore export selection"; capture.lifetime = .keepAlways; add(capture)
        app.buttons["Open Export"].tap()
        XCTAssertTrue(app.tabBars.buttons["Export"].isSelected)
    }

}
