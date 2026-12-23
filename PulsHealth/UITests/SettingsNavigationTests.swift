import XCTest

final class SettingsNavigationTests: XCTestCase {
    func testSettingsGroupsAndNestedControls() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsInitialTab", "settings", "-onboardingCompleted", "YES"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15))
        if app.buttons["Dismiss"].exists { app.buttons["Dismiss"].tap() }
        XCTAssertFalse(app.staticTexts["Concurrent types"].exists)
        XCTAssertFalse(app.buttons["Delete Account"].exists)
        XCTAssertFalse(app.buttons["Advanced"].exists)
        app.buttons["Connection history"].tap()
        XCTAssertTrue(app.navigationBars["Connection history"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No past connections"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Performance"].tap()
        XCTAssertTrue(app.steppers.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Batch size"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Reminders"].tap()
        XCTAssertTrue(app.switches["Remind me when data stops"].waitForExistence(timeout: 5))
        let reminders = XCTAttachment(screenshot: app.screenshot())
        reminders.name = "Reminders"; reminders.lifetime = .keepAlways; add(reminders)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertFalse(app.buttons["Data requests"].exists)
        app.swipeUp()
        let version = app.staticTexts.matching(NSPredicate(format: "label MATCHES 'PulsHealth [0-9.]+'")).firstMatch
        XCTAssertTrue(version.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Settings overview"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
