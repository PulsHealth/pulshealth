import XCTest

/// Invitations from a made-up gym and a made-up study (`PreviewBusiness`), from
/// the link to leaving. Every screen is kept as a picture.
final class InvitationScreensTests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-PulsInitialTab", "sync", "-onboardingCompleted", "YES", "-PulsPreviewBusiness", "YES",
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 15))
        if app.buttons["Dismiss"].exists { app.buttons["Dismiss"].tap() }
        return app
    }

    private func open(_ code: String, in app: XCUIApplication) {
        app.open(URL(string: "puls://join?host=app.pulshealth.com&code=\(code)")!)
        XCTAssertTrue(app.navigationBars["Invitation"].waitForExistence(timeout: 15))
    }

    private func card(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Northside Strength")).firstMatch
    }

    private func says(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 1) // Let a transition finish first.
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name; picture.lifetime = .keepAlways; add(picture)
    }

    func testAnInvitationForEverythingOpensByCategory() {
        let app = launch()
        open("PREVIEWALL", in: app)
        let heart = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Heart, '")).firstMatch
        for _ in 0..<5 where !heart.isHittable { app.swipeUp() }
        capture(app, "Everything, by category")
        XCTAssertFalse(app.staticTexts["Resting Heart Rate"].exists, "closed until it is tapped")
        heart.tap()
        XCTAssertTrue(app.staticTexts["Resting Heart Rate"].waitForExistence(timeout: 5))
        capture(app, "Everything, a category open")
        heart.tap()
        let routes = app.switches.matching(NSPredicate(format: "label CONTAINS 'Workout routes'")).firstMatch
        for _ in 0..<5 where !routes.isHittable { app.swipeUp() }
        XCTAssertTrue(routes.isHittable, "the routes' switch is never inside a closed category")
        capture(app, "Everything, workouts and their routes")
    }

    func testJoiningAGymAndLeavingIt() {
        let app = launch()
        open("PREVIEWGYM", in: app)
        XCTAssertTrue(app.staticTexts["Share your training with your coach"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["invitation.agreement"].isHittable, "Continue never shows without what it agrees to")
        app.swipeUp()
        XCTAssertFalse(says("Covered by", in: app).exists)
        app.swipeDown()
        capture(app, "Invitation from a gym")
        app.buttons["invitation.continue"].tap()

        let name = app.textFields["invitation.knownAs"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let join = app.buttons["invitation.identity.continue"]
        XCTAssertFalse(join.isEnabled)
        name.tap()
        name.typeText("Rosa Klein")
        let email = app.textFields["invitation.email"]
        email.tap()
        email.typeText("rosa@example")
        XCTAssertFalse(app.buttons["invitation.identity.continue"].isEnabled, "Not an address yet")
        email.typeText(".com")
        capture(app, "Who you are")
        join.tap()

        XCTAssertTrue(app.staticTexts["Keep your data flowing"].waitForExistence(timeout: 5))
        capture(app, "Keep your data flowing")
        app.buttons["reminders.decline"].tap()

        XCTAssertTrue(app.navigationBars["What you share"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Northside Strength"].exists)
        capture(app, "What you share")
        XCTAssertFalse(says("Covered by", in: app).exists, "nobody is told who pays")
        for _ in 0..<5 where !app.buttons["Pause"].isHittable { app.swipeUp() }
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Paused"].isHittable, "It says so where Pause was tapped")
        capture(app, "Paused")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(card(in: app).waitForExistence(timeout: 5))
        capture(app, "Connections with a gym")

        card(in: app).tap()
        for _ in 0..<5 where !app.buttons["Leave"].isHittable { app.swipeUp() }
        app.buttons["Leave"].tap()
        capture(app, "Leave")
        app.sheets.buttons["Leave"].firstMatch.exists
            ? app.sheets.buttons["Leave"].firstMatch.tap() : app.buttons.matching(identifier: "Leave").element(boundBy: 1).tap()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 5))
        XCTAssertFalse(card(in: app).waitForExistence(timeout: 2))
    }

    func testAStudyAsksForItsConsentFormFirst() {
        let app = launch()
        open("PREVIEWSTUDY", in: app)
        XCTAssertTrue(app.staticTexts["Share your sleep with this study"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["invitation.agreement"].exists)
        capture(app, "Invitation from a study")
        app.buttons["invitation.continue"].tap()
        XCTAssertTrue(app.navigationBars["Consent form"].waitForExistence(timeout: 5))
        capture(app, "Consent form")
        app.buttons["invitation.consent.continue"].tap()
        XCTAssertTrue(app.staticTexts["Share your data with Harbor Sleep Study?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["invitation.agreement"].isHittable)
        capture(app, "Sharing with a study")
        app.buttons["invitation.privacy"].tap()
        XCTAssertTrue(app.navigationBars["Privacy details"].waitForExistence(timeout: 5))
        capture(app, "Privacy details of a study")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["invitation.continue"].waitForExistence(timeout: 5))
    }
}
