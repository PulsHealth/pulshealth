import XCTest

/// Every screen of PulsHealth Share with a made-up gym (`PreviewBusiness`),
/// from the typed code to leaving. Each is kept as a picture.
final class ShareScreensTests: XCTestCase {
    private func launch(_ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsPreviewBusiness", "YES"] + more
        app.launch()
        let field = app.textFields["code.field"], sharing = app.tabBars.buttons["Sharing"]
        for _ in 0..<40 where !field.exists && !sharing.exists { Thread.sleep(forTimeInterval: 0.5) }
        // Still in the gym that an earlier test joined.
        if sharing.exists { sharing.tap(); leave(app) }
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        return app
    }

    private func leave(_ app: XCUIApplication, capturing: Bool = false) {
        scroll(to: app.buttons["Leave"], in: app)
        if capturing { capture(app, "16 Pause and leave") }
        app.buttons["Leave"].tap()
        if capturing { capture(app, "17 Leave") }
        app.sheets.buttons["Leave"].firstMatch.exists
            ? app.sheets.buttons["Leave"].firstMatch.tap() : app.buttons.matching(identifier: "Leave").element(boundBy: 1).tap()
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 1) // Let a transition finish first.
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name; picture.lifetime = .keepAlways; add(picture)
    }

    private func scroll(to element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !element.isHittable { app.swipeUp() }
    }

    private func badge(_ tab: XCUIElement) -> String { tab.value as? String ?? "" }

    /// The whole app changes at once, right to left too, and the page stays.
    func testTheLanguageChangesAtOnce() {
        let app = launch()
        func choose(_ code: String) {
            let row = app.buttons["language.\(code)"]
            scroll(to: row, in: app)
            row.tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == %@ AND selected == true", "language.\(code)")).firstMatch
                .waitForExistence(timeout: 5), "Still on the page, with \(code) marked")
        }
        func close() { app.navigationBars.buttons.element(boundBy: app.navigationBars.buttons.count - 1).tap() }
        let entry = app.buttons["welcome.language"]
        func open() {
            XCTAssertTrue(entry.waitForExistence(timeout: 5))
            scroll(to: entry, in: app)
            entry.tap()
            XCTAssertTrue(app.buttons["language.iPhone"].waitForExistence(timeout: 5))
        }
        scroll(to: entry, in: app)
        capture(app, "40 First screen, English")
        open()
        capture(app, "41 Language, English")

        choose("de")
        capture(app, "42 Language, German")
        close()
        XCTAssertTrue(app.staticTexts["Öffne deine Einladung"].waitForExistence(timeout: 5))
        scroll(to: entry, in: app)
        capture(app, "43 First screen, German")
        open()

        choose("ar")
        capture(app, "44 Language, Arabic")
        XCTAssertGreaterThan(app.staticTexts["العربية"].firstMatch.frame.midX, app.frame.midX)
        close()
        XCTAssertTrue(app.staticTexts["افتح دعوتك"].waitForExistence(timeout: 5))
        scroll(to: entry, in: app)
        capture(app, "45 First screen, Arabic")
        open()

        for _ in 0..<3 { app.swipeDown(velocity: .slow) }
        if !app.buttons["language.iPhone"].exists { open() }
        choose("iPhone")
        close()
        XCTAssertTrue(app.staticTexts["Open your invitation"].waitForExistence(timeout: 5))
    }

    /// One that anyone can open, and one that needs a code.
    func testTheListLeadsToAnInvitation() {
        let app = launch()
        let study = app.buttons["open.1"]
        XCTAssertTrue(study.waitForExistence(timeout: 10))
        scroll(to: study, in: app)
        study.tap()
        XCTAssertTrue(app.staticTexts["Enter the code they gave you."].waitForExistence(timeout: 5))
        capture(app, "22 A code for the study")
        app.buttons["Cancel"].tap()
        let gym = app.buttons["open.0"]
        XCTAssertTrue(gym.waitForExistence(timeout: 5))
        scroll(to: gym, in: app)
        gym.tap()
        XCTAssertTrue(app.buttons["invitation.continue"].waitForExistence(timeout: 10))
    }

    /// Many types: categories that open, not 200 rows.
    func testAnInvitationForEverything() {
        for (size, code) in [("some", "PREVIEWSOME"), ("everything", "PREVIEWALL")] {
            let app = launch()
            func row(_ start: String) -> XCUIElement {
                app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
            }
            let field = app.textFields["code.field"]
            field.tap()
            field.typeText(code)
            app.buttons["code.continue"].tap()
            XCTAssertTrue(app.buttons["invitation.continue"].waitForExistence(timeout: 15))
            capture(app, "30 Asks for \(size)")
            XCTAssertFalse(row("Resting Heart Rate").exists)
            let heart = row("Heart, ")
            heart.tap()
            XCTAssertTrue(row("Resting Heart Rate").waitForExistence(timeout: 5))
            capture(app, "31 Asks for \(size), Heart open")
            heart.tap()
            XCTAssertTrue(row("Resting Heart Rate").waitForNonExistence(timeout: 5))
            let routes = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Workout routes'")).firstMatch
            // In the shorter list they are on screen already, and a swipe would take them off it.
            scroll(to: routes, in: app)
            XCTAssertTrue(routes.waitForExistence(timeout: 5), "Routes stay in sight, below Workouts")
            routes.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            XCTAssertEqual(routes.value as? String, "0")
            app.swipeUp(velocity: .slow)
            capture(app, "32 Asks for \(size), further down")
            app.terminate()
        }
    }

    /// The first screen and the code page, to look at in dark and with large text.
    func testTheListInDarkAndLargeText() {
        for (style, more) in [("dark", []), ("large", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])] {
            XCUIDevice.shared.appearance = style == "dark" ? .dark : .light
            let app = launch(more)
            let study = app.buttons["open.1"]
            XCTAssertTrue(study.waitForExistence(timeout: 10))
            capture(app, "23 Welcome \(style)")
            app.swipeUp()
            capture(app, "24 Welcome below \(style)")
            scroll(to: study, in: app)
            study.tap()
            XCTAssertTrue(app.staticTexts["Enter the code they gave you."].waitForExistence(timeout: 5))
            capture(app, "25 A code \(style)")
            app.terminate()
        }
        XCUIDevice.shared.appearance = .light
    }

    /// The inbox with its cards, to look at in dark and with large text.
    func testTheInboxInDark() {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        let app = launch()
        join(app)
        captureTheInbox(app, "dark")
        app.tabBars.buttons["Sharing"].tap()
        capture(app, "34 Sharing dark")
    }

    func testTheInboxInLargeText() {
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        join(app, isLarge: true)
        captureTheInbox(app, "large")
        app.tabBars.buttons["Sharing"].tap()
        capture(app, "34 Sharing large")
    }

    /// The question after a workout, while the iPhone is locked. Its buttons take a
    /// long press that a test does not manage; `ShareTests` covers their answers.
    func testTheLockScreenHasTheQuestion() {
        // Long enough to be in the background when the questions arrive.
        let app = launch(["-PulsPreviewInboxDelay", "12"])
        join(app, notifications: true)
        XCUIDevice.shared.press(.home)
        // Locked before they come, or they are only in Notification Center.
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func notification(_ text: String) -> XCUIElement {
            springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }
        let question = notification("How did it feel?"), stack = notification("Northside Strength")
        XCTAssertTrue(stack.waitForExistence(timeout: 25), "Announced while the app is not open")
        Thread.sleep(forTimeInterval: 2)
        // iOS puts those of one app on top of each other.
        if !question.isHittable { stack.tap() }
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        capture(springboard, "35 Lock screen")
    }

    /// Not Now while joining, and yes later from the inbox. iOS asks once for an
    /// installed app: with TEST_RUNNER_PULS_DENY on a new simulator, the test says
    /// no to iOS too, and the way back is Settings.
    func testNotificationsAfterNotNow() throws {
        let denies = ProcessInfo.processInfo.environment["PULS_DENY"] != nil
        let app = launch(), row = app.descendants(matching: .any)["inbox.notifications"].firstMatch
        guard join(app) else { throw XCTSkip("Another test said yes to notifications") }
        capture(app, "36 Inbox after Not Now")
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.exists, "The way back")
        capture(app, "37 Turn On Notifications")
        row.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let answer = springboard.buttons[denies ? "Don’t Allow" : "Allow"]
        XCTAssertTrue(answer.waitForExistence(timeout: 10), "iOS asks")
        answer.tap()
        if denies {
            Thread.sleep(forTimeInterval: 2)
            XCTAssertTrue(row.exists, "Still off")
            row.tap()
            let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
            let allows = settings.switches["Allow Notifications"].firstMatch
            if !allows.waitForExistence(timeout: 8) {
                // In a simulator the link only leads to the first page of Settings.
                for name in ["Apps", "PulsHealth Share", "Notifications"] {
                    let entry = settings.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
                    _ = entry.waitForExistence(timeout: 5)
                    for _ in 0..<8 where !(entry.exists && entry.isHittable) { settings.swipeUp() }
                    entry.tap()
                }
            }
            XCTAssertTrue(allows.waitForExistence(timeout: 10), "The app's own page in Settings")
            allows.switches.firstMatch.exists ? allows.switches.firstMatch.tap() : allows.tap()
            Thread.sleep(forTimeInterval: 1)
            capture(settings, "38 Notifications in Settings")
            app.activate()
        }
        XCTAssertTrue(row.waitForNonExistence(timeout: 10), "Gone once they are on")
        capture(app, "39 Notifications are on")
    }

    private func captureTheInbox(_ app: XCUIApplication, _ style: String) {
        let good = app.buttons["quick.Good"], energy = app.buttons["log.s4"]
        XCTAssertTrue(good.waitForExistence(timeout: 10))
        capture(app, "30 Inbox \(style)")
        scroll(to: good, in: app)
        good.tap()
        capture(app, "31 One tap \(style)")
        scroll(to: app.buttons["quick.details"], in: app)
        app.buttons["quick.details"].tap()
        XCTAssertTrue(app.buttons["No"].waitForExistence(timeout: 5))
        capture(app, "32 Add Details \(style)")
        app.buttons["Cancel"].tap()
        for _ in 0..<8 where !energy.isHittable { app.swipeUp(velocity: .slow) }
        capture(app, "33 Log anytime \(style)")
        energy.tap()
        XCTAssertTrue(app.buttons["Normal"].waitForExistence(timeout: 5))
        capture(app, "33 A log \(style)")
        app.buttons["Cancel"].tap()
    }

    /// - Returns: whether it asked about notifications.
    @discardableResult
    private func join(
        _ app: XCUIApplication, capturing: Bool = false, isLarge: Bool = false, notifications: Bool = false
    ) -> Bool {
        let field = app.textFields["code.field"]
        if capturing { capture(app, "01 Welcome") }
        XCTAssertFalse(app.buttons["code.continue"].isEnabled)
        field.tap()
        field.typeText("PREVIEWGYM")
        app.buttons["code.continue"].tap()
        XCTAssertTrue(app.staticTexts["Share your training with your coach"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["invitation.agreement"].isHittable, "Continue never shows without what it agrees to")
        if capturing { capture(app, "02 Invitation") }
        app.buttons["invitation.continue"].tap()
        let name = app.textFields["invitation.knownAs"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let email = app.textFields["invitation.email"]
        if !isLarge {
            XCTAssertLessThan(
                email.frame.maxY, app.buttons["invitation.identity.continue"].frame.minY, "Both fields show above the keyboard")
        }
        name.tap()
        name.typeText("Rosa Klein")
        scroll(to: email, in: app)
        email.tap()
        email.typeText("rosa@example")
        XCTAssertFalse(app.buttons["invitation.identity.continue"].isEnabled, "Not an address yet")
        email.typeText(".com")
        if capturing { capture(app, "03 Who you are") }
        app.buttons["invitation.identity.continue"].tap()
        // Not asked again once another test said yes.
        let isAsked = app.buttons["reminders.decline"].waitForExistence(timeout: 5)
        if capturing { XCTAssertTrue(isAsked); capture(app, "04 Notifications") }
        if isAsked, notifications {
            app.buttons["reminders.accept"].tap()
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
            if allow.waitForExistence(timeout: 10) { allow.tap() }
        } else if isAsked {
            app.buttons["reminders.decline"].tap()
        }
        XCTAssertTrue(app.navigationBars["Sharing"].waitForExistence(timeout: 20), "Whoever just joined sees the status")
        if capturing { capture(app, "05 Sharing") }
        if notifications { return isAsked }
        app.tabBars.buttons["Inbox"].tap()
        XCTAssertTrue(app.staticTexts["Weekly reflection"].waitForExistence(timeout: 20))
        return isAsked
    }

    func testFromACodeToLeaving() {
        let app = launch()
        join(app, capturing: true)
        capture(app, "05 Inbox")
        let inbox = app.tabBars.buttons["Inbox"]
        XCTAssertNotNil(badge(inbox).rangeOfCharacter(from: .decimalDigits), "It counts what waits")
        app.buttons["quick.Good"].tap()

        scroll(to: app.buttons["survey.start"], in: app)
        app.buttons["survey.start"].tap()
        XCTAssertTrue(app.buttons["survey.next"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["survey.next"].isEnabled)
        XCTAssertFalse(app.buttons["survey.skip"].exists, "The first one is required")
        app.buttons["7"].tap()
        capture(app, "06 A scale")
        app.buttons["survey.next"].tap()
        let text = app.descendants(matching: .any)["survey.text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        text.typeText("Right knee, a little")
        capture(app, "07 Words")
        app.buttons["survey.next"].tap()
        let number = app.textFields["survey.number"]
        XCTAssertTrue(number.waitForExistence(timeout: 5))
        number.typeText("78.5")
        capture(app, "08 A measurement")
        app.buttons["survey.skip"].tap()
        app.buttons["OK"].tap()
        capture(app, "09 A choice")
        app.buttons["survey.next"].tap()
        XCTAssertTrue(app.navigationBars["Check your answers"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Skipped"].exists)
        capture(app, "10 Check your answers")
        app.buttons["survey.send.continue"].tap()
        XCTAssertTrue(app.buttons["survey.done"].waitForExistence(timeout: 10))
        capture(app, "11 Sent")
        app.buttons["survey.done"].tap()

        let request = app.descendants(matching: .any)["home.request"].firstMatch
        XCTAssertTrue(request.waitForExistence(timeout: 5))
        scroll(to: request, in: app)
        request.tap()
        XCTAssertTrue(app.buttons["request.accept"].waitForExistence(timeout: 5))
        capture(app, "12 Share your sleep too")
        app.buttons["request.accept"].tap()

        XCTAssertTrue(app.staticTexts["Log anytime"].waitForExistence(timeout: 10))
        scroll(to: app.staticTexts["Messages"], in: app)
        capture(app, "13 Inbox with nothing to do")
        let empty = expectation(for: NSPredicate { _, _ in self.badge(inbox).isEmpty }, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [empty], timeout: 5), .completed, "Still \(badge(inbox)) with nothing to do")
        app.tabBars.buttons["Sharing"].tap()
        XCTAssertTrue(app.navigationBars["Sharing"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Sleep"].waitForExistence(timeout: 5), "What was added is listed")
        capture(app, "15 What you share")
        leave(app, capturing: true)
        XCTAssertTrue(app.textFields["code.field"].waitForExistence(timeout: 10), "Back at the start")
    }

    func testOneTapDetailsAndALog() {
        let app = launch()
        join(app)
        let good = app.buttons["quick.Good"]
        XCTAssertTrue(good.waitForExistence(timeout: 10))
        good.tap()
        XCTAssertTrue(app.descendants(matching: .any)["quick.chosen"].firstMatch.waitForExistence(timeout: 5))
        capture(app, "26 One tap")
        app.buttons["quick.details"].tap()
        XCTAssertTrue(app.staticTexts["Did anything hurt?"].waitForExistence(timeout: 5), "Not the first question again")
        app.buttons["No"].tap()
        capture(app, "27 A detail")
        app.buttons["survey.next"].tap()
        app.buttons["survey.skip"].tap()
        XCTAssertTrue(app.staticTexts["Good"].waitForExistence(timeout: 5))
        app.buttons["survey.send.continue"].tap()
        XCTAssertTrue(app.buttons["survey.done"].waitForExistence(timeout: 10))
        app.buttons["survey.done"].tap()
        XCTAssertTrue(good.waitForNonExistence(timeout: 5))

        let energy = app.buttons["log.s4"]
        XCTAssertTrue(energy.waitForExistence(timeout: 5))
        scroll(to: energy, in: app)
        capture(app, "28 Log anytime")
        energy.tap()
        XCTAssertTrue(app.buttons["Normal"].waitForExistence(timeout: 5))
        app.buttons["Normal"].tap()
        capture(app, "29 A log")
        app.buttons["survey.next"].tap()
        XCTAssertTrue(app.buttons["survey.done"].waitForExistence(timeout: 10), "One question goes at once")
        app.buttons["survey.done"].tap()
        XCTAssertTrue(energy.waitForExistence(timeout: 5), "It is there for the next time")
    }

    func testAWrongCodeSaysSo() {
        let app = launch()
        let field = app.textFields["code.field"]
        field.tap()
        field.typeText("NOTTHERE")
        app.buttons["code.continue"].tap()
        XCTAssertTrue(app.staticTexts["That invitation does not exist."].waitForExistence(timeout: 10))
        capture(app, "18 A wrong code")
        app.buttons["Not Now"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
    }

    func testALinkOpensTheInvitation() {
        let app = launch()
        app.open(URL(string: "pulsshare://join?host=app.pulshealth.com&code=PREVIEWSTUDY")!)
        XCTAssertTrue(app.staticTexts["Share your sleep with this study"].waitForExistence(timeout: 15))
        capture(app, "19 A study")
    }
}
