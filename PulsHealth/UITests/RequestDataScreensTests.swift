import XCTest

/// Asking someone for data from Settings, over a made-up server
/// (`RequestDataPreview`), and what they see. Every screen is kept as a picture.
@MainActor
final class RequestDataScreensTests: XCTestCase {
    private func capture(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 1) // Let a transition finish first.
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name; picture.lifetime = .keepAlways; add(picture)
    }

    private func says(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func choose(_ category: String, _ type: String, on page: String, in app: XCUIApplication, capturing: Bool = false) {
        XCTAssertTrue(app.navigationBars[page].waitForExistence(timeout: 5))
        let row = app.buttons[category].firstMatch
        for _ in 0..<5 where !row.exists || !row.isHittable { app.swipeUp() }
        row.tap()
        let choice = app.buttons[type].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        for _ in 0..<5 where !choice.isHittable { app.swipeUp() }
        choice.tap()
        XCTAssertTrue(choice.wait(for: \.isSelected, toEqual: true, timeout: 5))
        if capturing { capture(app, page) }
        app.navigationBars[page].buttons["BackButton"].tap()
    }

    func testRequestingDataFromSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsPreviewRequestData", "YES", "-onboardingCompleted", "YES"]
        app.launch()
        let request = app.buttons["settings.requestData"]
        XCTAssertTrue(request.waitForExistence(timeout: 15))
        capture(app, "Settings")
        request.tap()

        let create = app.buttons["requestData.continue"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertFalse(create.isEnabled, "there is nothing to ask for yet")
        capture(app, "Request data, empty")
        app.buttons["requestData.raw"].tap()
        choose("Heart", "Heart Rate", on: "Raw Samples", in: app, capturing: true)
        app.buttons["requestData.aggregates"].tap()
        choose("Activity", "Steps", on: "Aggregates", in: app, capturing: true)
        XCTAssertTrue(says("one total a day", in: app).waitForExistence(timeout: 5))
        app.buttons["requestData.aggregates"].tap()
        XCTAssertTrue(app.navigationBars["Aggregates"].waitForExistence(timeout: 5))
        let activity = app.buttons["Activity"].firstMatch
        for _ in 0..<5 where !activity.exists || !activity.isHittable { app.swipeUp() }
        activity.tap()
        let menu = app.buttons["Steps aggregates"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        for _ in 0..<5 where !menu.isHittable { app.swipeUp() }
        menu.tap()
        let hourly = app.buttons["Hourly total"].firstMatch
        XCTAssertTrue(hourly.waitForExistence(timeout: 5))
        capture(app, "Aggregates, a type's menu")
        hourly.tap()
        app.buttons["More Options…"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Steps"].waitForExistence(timeout: 5))
        XCTAssertTrue(says("Hourly total", in: app).exists)
        capture(app, "Aggregates, a type's page")
        app.navigationBars["Steps"].buttons["BackButton"].tap()
        XCTAssertTrue(app.navigationBars["Aggregates"].waitForExistence(timeout: 5))
        app.navigationBars["Aggregates"].buttons["BackButton"].tap()
        XCTAssertTrue(says("one total a day and one total an hour", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(create.isEnabled, "the rest is optional")

        app.buttons["requestData.destination"].tap()
        XCTAssertTrue(app.navigationBars["Destination"].waitForExistence(timeout: 5))
        XCTAssertTrue(says("puls.home.example", in: app).exists)
        XCTAssertTrue(says("PulsHealth server", in: app).exists)
        XCTAssertTrue(says("Another server", in: app).exists)
        capture(app, "Destination")
        app.navigationBars["Destination"].buttons["BackButton"].tap()

        let name = app.textFields["Your name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Sam\n")
        capture(app, "Request data, filled in")
        create.tap()
        XCTAssertTrue(app.staticTexts["Your request is ready"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.images["PulsHealth request QR code"].exists)
        XCTAssertTrue(app.buttons["requestLink.share"].isHittable)
        XCTAssertTrue(app.buttons["Share QR Code"].isHittable)
        capture(app, "Request link")
        app.navigationBars.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    /// The PulsHealth server takes a month's value like one's own server does.
    func testAskingThePulsHealthServerForMonthlyValues() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsPreviewRequestData", "YES", "-onboardingCompleted", "YES"]
        app.launch()
        let request = app.buttons["settings.requestData"]
        XCTAssertTrue(request.waitForExistence(timeout: 15))
        request.tap()
        app.buttons["requestData.aggregates"].tap()
        XCTAssertTrue(app.navigationBars["Aggregates"].waitForExistence(timeout: 5))
        let activity = app.buttons["Activity"].firstMatch
        for _ in 0..<5 where !activity.exists || !activity.isHittable { app.swipeUp() }
        activity.tap()
        let steps = app.buttons["Steps"].firstMatch
        XCTAssertTrue(steps.waitForExistence(timeout: 5))
        for _ in 0..<5 where !steps.isHittable { app.swipeUp() }
        steps.tap()
        let menu = app.buttons["Steps aggregates"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        for _ in 0..<5 where !menu.isHittable { app.swipeUp() }
        menu.tap()
        let monthly = app.buttons["Monthly total"].firstMatch
        XCTAssertTrue(monthly.waitForExistence(timeout: 5))
        monthly.tap()
        app.buttons["Daily total"].firstMatch.tap()
        app.buttons["More Options…"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Steps"].waitForExistence(timeout: 5))
        app.navigationBars["Steps"].buttons["BackButton"].tap()
        XCTAssertTrue(app.navigationBars["Aggregates"].waitForExistence(timeout: 5))
        app.navigationBars["Aggregates"].buttons["BackButton"].tap()
        XCTAssertTrue(says("one total a month", in: app).waitForExistence(timeout: 5))

        app.buttons["requestData.destination"].tap()
        XCTAssertTrue(app.navigationBars["Destination"].waitForExistence(timeout: 5))
        says("PulsHealth server", in: app).tap()
        if app.navigationBars["Destination"].exists { app.navigationBars["Destination"].buttons["BackButton"].tap() }
        XCTAssertTrue(app.navigationBars["Request data"].waitForExistence(timeout: 5))
        capture(app, "Request data, monthly to the PulsHealth server")
        XCTAssertFalse(says("The PulsHealth server takes", in: app).exists)
        XCTAssertTrue(app.buttons["requestData.continue"].isEnabled)
    }

    /// Export's second button asks someone else for what is chosen there.
    func testRequestingDataFromExport() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsInitialTab", "export", "-onboardingCompleted", "YES"]
        app.launch()
        let tab = app.tabBars.buttons["Export"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        let ask = app.buttons["export.request"]
        XCTAssertTrue(ask.waitForExistence(timeout: 5))
        XCTAssertFalse(ask.isEnabled, "there is nothing to ask for yet")
        says("Raw Samples", in: app).tap()
        choose("Heart", "Heart Rate", on: "Raw Samples", in: app)
        says("Aggregates", in: app).tap()
        choose("Activity", "Steps", on: "Aggregates", in: app)
        let export = app.buttons["Create Export"]
        XCTAssertTrue(export.waitForExistence(timeout: 5))
        XCTAssertTrue(ask.isEnabled)
        capture(app, "Export, with Send a Request")
        XCTAssertTrue(export.isHittable)
        XCTAssertTrue(ask.isHittable)
        XCTAssertFalse(export.frame.intersects(ask.frame), "\(export.frame) and \(ask.frame)")
        XCTAssertLessThanOrEqual(ask.frame.maxY, app.tabBars.firstMatch.frame.minY, "clear of the tab bar without scrolling")
        app.buttons["JSON"].firstMatch.tap()
        ask.tap()

        let create = app.buttons["requestData.continue"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["One time"].isSelected)
        XCTAssertTrue(says("Heart Rate", in: app).exists)
        XCTAssertTrue(says("They choose", in: app).exists)
        XCTAssertTrue(create.isEnabled)
        capture(app, "Request data, from Export")
        let json = app.buttons["JSON"].firstMatch
        for _ in 0..<3 where !json.exists || !json.isHittable { app.swipeUp() }
        XCTAssertTrue(json.isSelected)
        create.tap()
        XCTAssertTrue(app.staticTexts["Your request is ready"].waitForExistence(timeout: 15))
        capture(app, "Request link, from Export")
        app.navigationBars.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Export"].waitForExistence(timeout: 5))
        XCTAssertTrue(export.waitForExistence(timeout: 5), "asking starts no export")
        XCTAssertTrue(export.isEnabled)
        XCTAssertFalse(app.buttons["New Export"].exists)
    }

    /// Custom holds a number of days or two dates, and a request takes it over.
    func testANumberOfDaysOnExport() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsInitialTab", "export", "-onboardingCompleted", "YES"]
        app.launch()
        let tab = app.tabBars.buttons["Export"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        XCTAssertTrue(app.buttons["7 days"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["90 days"].exists)
        XCTAssertTrue(app.buttons["30 days"].isSelected)
        capture(app, "Export, 30 days")

        app.buttons["Custom"].firstMatch.tap()
        let days = app.textFields["export.days"]
        XCTAssertTrue(days.waitForExistence(timeout: 5))
        XCTAssertEqual(days.value as? String, "14")
        capture(app, "Export, last days")
        app.steppers.buttons.element(boundBy: 1).tap()
        XCTAssertEqual(days.value as? String, "15")
        days.tap()
        days.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "21")
        capture(app, "Export, typing a number of days")
        app.toolbars.buttons["Done"].firstMatch.tap()
        XCTAssertEqual(days.value as? String, "21")
        XCTAssertFalse(app.keyboards.firstMatch.exists)

        app.buttons["Dates"].firstMatch.tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(days.exists)
        capture(app, "Export, dates")
        app.buttons["Last days"].firstMatch.tap()
        XCTAssertEqual(days.value as? String, "21", "the number is kept")
    }

    /// Share with someone opens the page Settings opens, and Done comes back.
    func testRequestingDataFromShareWithSomeone() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsInitialTab", "sync", "-onboardingCompleted", "YES"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 15))
        if app.buttons["Dismiss"].exists { app.buttons["Dismiss"].tap() }
        app.navigationBars.buttons["Add a connection"].tap()
        app.buttons["Share with someone"].tap()
        let ask = app.buttons["Ask someone for their data"]
        XCTAssertTrue(ask.waitForExistence(timeout: 5))
        capture(app, "Share with someone")
        ask.tap()
        XCTAssertTrue(app.navigationBars["Request data"].waitForExistence(timeout: 5))
        capture(app, "Request data, from Share with someone")
        app.buttons["One time"].tap()
        app.buttons["requestData.raw"].tap()
        choose("Heart", "Heart Rate", on: "Raw Samples", in: app)

        app.buttons["requestData.destination"].tap()
        XCTAssertTrue(app.navigationBars["Destination"].waitForExistence(timeout: 5))
        app.buttons["Another server"].firstMatch.tap()
        XCTAssertTrue(app.textFields["Server URL"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Destination"].waitForExistence(timeout: 5))
        says("They choose", in: app).tap()

        XCTAssertTrue(app.navigationBars["Request data"].waitForExistence(timeout: 5))
        app.buttons["requestData.continue"].tap()
        XCTAssertTrue(app.staticTexts["Your request is ready"].waitForExistence(timeout: 15))
        app.navigationBars.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Share with someone"].waitForExistence(timeout: 5))
    }

    func testAskingForOneCopy() {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsPreviewRequestData", "YES", "-onboardingCompleted", "YES"]
        app.launch()
        let request = app.buttons["settings.requestData"]
        XCTAssertTrue(request.waitForExistence(timeout: 15))
        request.tap()
        let once = app.buttons["One time"]
        XCTAssertTrue(once.waitForExistence(timeout: 5))
        once.tap()
        XCTAssertTrue(says("Through", in: app).waitForExistence(timeout: 5))
        app.buttons["requestData.raw"].tap()
        choose("Heart", "Heart Rate", on: "Raw Samples", in: app)
        capture(app, "Request data, one time")

        app.buttons["requestData.destination"].tap()
        XCTAssertTrue(app.navigationBars["Destination"].waitForExistence(timeout: 5))
        XCTAssertFalse(says("PulsHealth server", in: app).exists, "it takes no single copies")
        capture(app, "Destination, one time")
        says("Your email", in: app).tap()
        XCTAssertTrue(app.navigationBars["Request data"].waitForExistence(timeout: 5))
        let email = app.textFields["Email"]
        for _ in 0..<5 where !email.exists || !email.isHittable { app.swipeUp() }
        email.tap()
        email.typeText("sam@example.com\n")
        let options = app.buttons["More options"]
        for _ in 0..<5 where !options.exists || !options.isHittable { app.swipeUp() }
        capture(app, "Request data, your email")
        options.tap()
        XCTAssertTrue(app.switches["Zip into one file"].waitForExistence(timeout: 5) || says("Layout", in: app).exists)
        capture(app, "Request data, more options")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Request data"].waitForExistence(timeout: 5))
        app.buttons["requestData.continue"].tap()
        XCTAssertTrue(app.staticTexts["Your request is ready"].waitForExistence(timeout: 15))
        capture(app, "Request link, a file")
    }

    /// A file for an email address: who asks, where it goes, and each switch.
    func testTheOtherPersonSeesTheEmailAFileGoesTo() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsInitialTab", "sync", "-onboardingCompleted", "YES"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 15))
        if app.buttons["Dismiss"].exists { app.buttons["Dismiss"].tap() }
        let day = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        let expires = Int(Date().timeIntervalSince1970 + 7 * 86_400) * 1_000
        let json = """
            {"version":1,"id":"fc4060c4-3049-4656-aa4a-85f4c50c7c87","title":"Request from Sam","requester":"Sam",\
            "purpose":"For our running challenge","contact":"sam@example.com","email":"sam@example.com","format":"csv",\
            "startDay":"\(Date(timeIntervalSinceNow: -14 * 86_400).formatted(day))","endDay":"\(Date(timeIntervalSinceNow: -86_400).formatted(day))",\
            "expiresAt":\(expires),"workouts":["enhanced","routes"],\
            "metrics":[{"type":"HKWorkoutTypeIdentifier"},{"type":"HKQuantityTypeIdentifierHeartRate"}]}
            """
        let data = Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        app.open(try XCTUnwrap(URL(string: "puls://request?data=\(data)")))
        XCTAssertTrue(says("For our running challenge", in: app).waitForExistence(timeout: 15))
        XCTAssertTrue(says("sam@example.com", in: app).isHittable, "in sight before anything is scrolled")
        XCTAssertTrue(says("GPS routes", in: app).exists)
        capture(app, "The other person's screen, a file")
        app.swipeUp()
        XCTAssertTrue(says("How often", in: app).waitForExistence(timeout: 5))
        capture(app, "The other person's screen, a file, lower half")
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
    }

    func testTheOtherPersonSeesWhoAsksForACopy() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsInitialTab", "sync", "-onboardingCompleted", "YES"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 15))
        if app.buttons["Dismiss"].exists { app.buttons["Dismiss"].tap() }
        // Recent days, so that every plan can send them whenever this runs.
        let day = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        let from = Date(timeIntervalSinceNow: -14 * 86_400).formatted(day)
        let to = Date(timeIntervalSinceNow: -86_400).formatted(day)
        app.open(try XCTUnwrap(URL(string: "puls://once?url=https%3A%2F%2Fpuls.home.example&token=synthetic-test-token"
            + "&user=5ea4d000-0000-4000-8000-000000000001&types=HKQuantityTypeIdentifierHeartRate"
            + "&from=\(from)&to=\(to)&name=Sam&message=For%20our%20running%20challenge")))
        XCTAssertTrue(app.staticTexts["Send a copy of your data to Sam?"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["puls.home.example"].isHittable)
        XCTAssertTrue(says("For our running challenge", in: app).exists)
        capture(app, "The other person's screen, one time")
        app.navigationBars["Request"].buttons["Cancel"].tap()
    }

    func testTheOtherPersonSeesWhoAsksAndTheServer() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-PulsInitialTab", "sync", "-onboardingCompleted", "YES"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 15))
        if app.buttons["Dismiss"].exists { app.buttons["Dismiss"].tap() }
        app.open(try XCTUnwrap(URL(string: "puls://pair?url=https%3A%2F%2Fpuls.home.example&token=synthetic-test-token"
            + "&user=5ea4d000-0000-4000-8000-000000000001&types=HKQuantityTypeIdentifierHeartRate"
            + "&daily=HKQuantityTypeIdentifierStepCount&aggregates=HKQuantityTypeIdentifierStepCount%3Asum%3Ahour&name=Sam&message=For%20our%20running%20challenge")))
        XCTAssertTrue(app.staticTexts["Send your data to Sam?"].waitForExistence(timeout: 15))
        XCTAssertTrue(says("One total a day, and one total an hour", in: app).exists)
        XCTAssertTrue(app.staticTexts["puls.home.example"].isHittable, "a name never stands in for the address")
        XCTAssertTrue(says("Not verified", in: app).isHittable)
        XCTAssertTrue(says("For our running challenge", in: app).exists)
        capture(app, "The other person's screen")
        app.navigationBars["Request"].buttons["Cancel"].tap()
    }
}
