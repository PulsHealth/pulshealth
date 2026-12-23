import XCTest

/// Inviting someone to a made-up server (`PreviewInvitations`). Every screen is
/// kept as a picture.
final class InviteScreensTests: XCTestCase {
    private func capture(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 1) // Let a transition finish first.
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name; picture.lifetime = .keepAlways; add(picture)
    }

    func testInvitingSomeoneAndStoppingSomeoneElse() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsPreviewInvitations", "YES", "-onboardingCompleted", "YES"]
        app.launch()
        let invite = app.buttons["people.invite"]
        XCTAssertTrue(invite.waitForExistence(timeout: 15))
        capture(app, "Server with people")
        invite.tap()

        let name = app.textFields["invite.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Sam\n")
        capture(app, "Invite someone")
        app.buttons["invite.data"].tap()
        XCTAssertTrue(app.navigationBars["What they send"].waitForExistence(timeout: 5))
        app.buttons["Workouts"].firstMatch.tap()
        XCTAssertTrue(app.switches["GPS routes"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.switches["GPS routes"].value as? String, "0")
        capture(app, "What they send")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["invite.continue"].tap()
        let code = app.descendants(matching: .any)["Show QR Code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: 15))
        capture(app, "Share sheet")
        for _ in 0..<3 where !code.isHittable { app.swipeUp() }
        code.tap()
        XCTAssertTrue(app.images["Invitation QR code"].waitForExistence(timeout: 5))
        capture(app, "QR code")
        app.buttons["Done"].tap()

        let sam = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Sam'")).firstMatch
        XCTAssertTrue(sam.waitForExistence(timeout: 5))
        XCTAssertTrue(sam.label.contains("joined yet"))
        capture(app, "Server after inviting")

        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Alex'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Alex"].waitForExistence(timeout: 5))
        capture(app, "Person")
        app.buttons["Send a New Link"].tap()
        XCTAssertTrue(app.navigationBars["New link"].waitForExistence(timeout: 5))
        capture(app, "New link")
        app.buttons["Cancel"].tap()
        app.buttons["Stop Getting Their Data"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        capture(app, "Stop")
        app.alerts.buttons["Stop"].tap()
        let stopped = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Alex' AND label CONTAINS 'Stopped'")).firstMatch
        XCTAssertTrue(stopped.waitForExistence(timeout: 5))
        capture(app, "Server after stopping")
    }
}
