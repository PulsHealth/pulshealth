import XCTest

final class SettingsNavigationTests: XCTestCase {
    /// The whole app changes at once, right to left too, and the page stays.
    func testTheLanguageChangesAtOnce() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsInitialTab", "settings", "-onboardingCompleted", "YES"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15))
        if app.buttons["Dismiss"].exists { app.buttons["Dismiss"].tap() }
        func capture(_ name: String) {
            Thread.sleep(forTimeInterval: 1) // Let a transition finish first.
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = name; picture.lifetime = .keepAlways; add(picture)
        }
        func choose(_ code: String) {
            let row = app.buttons["language.\(code)"]
            for _ in 0..<6 where !row.isHittable { app.swipeUp() }
            row.tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == %@ AND selected == true", "language.\(code)")).firstMatch
                .waitForExistence(timeout: 5), "Still on the page, with \(code) marked")
        }
        func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }
        let entry = app.buttons["settings.language"]
        capture("Settings, English")
        entry.tap()
        XCTAssertTrue(app.buttons["language.iPhone"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["language.iPhone"].isSelected)
        capture("Language, English")

        choose("de")
        capture("Language, German")
        XCTAssertTrue(app.tabBars.buttons["Einstellungen"].exists)
        back()
        XCTAssertTrue(app.navigationBars["Einstellungen"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Deutsch"].exists)
        capture("Settings, German")
        entry.tap()

        choose("ar")
        capture("Language, Arabic")
        XCTAssertGreaterThan(app.navigationBars.buttons.element(boundBy: 0).frame.midX, app.frame.midX, "Back is on the right")
        back()
        XCTAssertTrue(app.navigationBars["الإعدادات"].waitForExistence(timeout: 5))
        XCTAssertGreaterThan(app.staticTexts["التذكيرات"].firstMatch.frame.midX, app.frame.midX)
        capture("Settings, Arabic")
        entry.tap()

        for _ in 0..<3 { app.swipeDown() }
        choose("iPhone")
        back()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertLessThan(app.staticTexts["Reminders"].firstMatch.frame.midX, app.frame.midX)
    }

    func testSettingsGroupsAndNestedControls() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsInitialTab", "settings", "-onboardingCompleted", "YES"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15))
        if app.buttons["Dismiss"].exists { app.buttons["Dismiss"].tap() }
        XCTAssertFalse(app.staticTexts["Concurrent types"].exists)
        XCTAssertFalse(app.buttons["Delete account"].exists)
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
