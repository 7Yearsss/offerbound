import XCTest

/// Walks the main screens with seeded demo data and keeps a screenshot of each.
/// CI exports the attachments (`.github/workflows/ios.yml`, screens job); they double as App Store drafts.
@MainActor
final class ScreenshotTests: XCTestCase {
    func testMainScreens() {
        continueAfterFailure = true
        let app = launch(["-demo"])

        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 15), "Today never appeared")
        settle()
        snap("01-today", app)

        app.swipeUp()
        settle()
        snap("02-today-plan", app)
        app.swipeDown()

        tab("Path", app)
        snap("03-path", app)
        let point = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'point-'")).firstMatch
        if point.waitForExistence(timeout: 3) {
            point.tap()
            settle()
            snap("04-point", app)
            app.navigationBars.buttons.firstMatch.tap()
            settle()
        }

        let search = app.textFields["Search topics"]
        if search.waitForExistence(timeout: 3) {
            search.tap()
            search.typeText("cache")
            settle()
            snap("04b-path-search", app)
            app.buttons["Clear search"].tap()
        }

        tab("Progress", app)
        snap("05-progress", app)
        app.swipeUp()
        settle()
        snap("06-progress-more", app)

        tab("Interview", app)
        snap("07-interview", app)
        if app.buttons["mock-setup"].waitForExistence(timeout: 3) {
            app.buttons["mock-setup"].tap()
            settle()
            app.buttons["Demanding"].firstMatch.tap()
            settle(0.5)
            snap("07a-interview-setup", app)
            app.buttons["Done"].tap()
            settle()
            snap("07c-interview-demanding", app)
        }
        let pastMock = app.buttons["past-mock"].firstMatch
        for _ in 0..<3 where !pastMock.isHittable { app.swipeUp(); settle(0.5) }
        if pastMock.isHittable {
            pastMock.tap()
            settle(1.5)
            snap("07b-past-mock-report", app)
            app.buttons["Done"].tap()
            settle()
        }
        app.swipeDown()
        settle()
        if app.buttons["start-mock"].waitForExistence(timeout: 3) {
            app.buttons["start-mock"].tap()
            settle(1.5)
            snap("08-mock", app)
            dismissCover(app)
        }

        tab("Progress", app)
        if app.buttons["Account"].waitForExistence(timeout: 3) {
            app.buttons["Account"].tap()
            settle()
            snap("09-settings", app)
        }
    }

    func testPracticeFlow() {
        continueAfterFailure = true
        let app = launch(["-demo"])
        tab("Interview", app)
        let mic = app.buttons["Answer this question"]
        XCTAssertTrue(mic.waitForExistence(timeout: 5), "Quick practice has no question")
        mic.tap()
        settle(1.5)
        snap("20-question", app)

        let type = app.buttons["Type instead"]
        guard type.waitForExistence(timeout: 3) else { return }
        type.tap()
        settle()
        app.typeText("""
        I would start from the requirements and the trade-off. Use a cache in front of the database with a TTL, \
        invalidate on write, and protect against a stampede with a lock or request coalescing. \
        Measure the hit rate and p99 latency, and fall back to the database if the cache is down.
        """)
        settle()
        snap("21-typing", app)
        app.buttons["Done"].tap()
        settle()
        snap("22-review", app)
        let feedback = app.buttons["Get feedback"]
        if feedback.waitForExistence(timeout: 3) {
            feedback.tap()
            settle(2.5)
            snap("23-feedback", app)
            app.swipeUp()
            settle()
            snap("24-feedback-more", app)
        }
    }

    /// The AI layer over offline feedback, from the scripted stream (-demoAI): grades flip, a stronger version
    /// writes itself, tips follow.
    func testAIFeedback() {
        continueAfterFailure = true
        let app = launch(["-demo", "-demoAI"])
        tab("Interview", app)
        let mic = app.buttons["Answer this question"]
        XCTAssertTrue(mic.waitForExistence(timeout: 5))
        mic.tap()
        settle(1.5)
        let type = app.buttons["Type instead"]
        guard type.waitForExistence(timeout: 3) else { return stuck("no Type instead", app) }
        type.tap()
        settle()
        app.typeText("I would put a cache in front of the database with a TTL and invalidate it on every write.")
        app.buttons["Done"].tap()
        settle()
        let feedback = app.buttons["Get feedback"]
        guard feedback.waitForExistence(timeout: 3) else { return stuck("no Get feedback", app) }
        feedback.tap()
        settle(1.2)
        snap("26-ai-grading", app)
        settle(3)
        snap("27-ai-graded", app)
        app.swipeUp()
        settle(1.5)
        snap("28-ai-rewrite", app)
        settle(4)
        app.swipeUp()
        settle()
        snap("29-ai-tips", app)
        XCTAssertEqual(app.state, .runningForeground)

        dismissCover(app)
        tab("Progress", app)
        guard app.buttons["Account"].waitForExistence(timeout: 3) else { return }
        app.buttons["Account"].tap()
        let materials = app.buttons["materials"]
        guard materials.waitForExistence(timeout: 3) else { return stuck("no Materials row", app) }
        materials.tap()
        settle(1.5)
        snap("30-materials", app)
        app.swipeUp()
        settle()
        snap("31-materials-more", app)

        app.swipeDown()
        let write = app.buttons["write-questions"]
        guard write.waitForExistence(timeout: 3) else { return XCTFail("No write-questions button") }
        write.tap()
        let question = app.buttons["personal-question"].firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 6))
        settle()
        snap("32-materials-questions", app)
        question.tap()
        settle(1.5)
        snap("33-personal-practice", app)
    }

    /// Start answering asks for speech and microphone access; the answers arrive on background queues.
    /// This once crashed on device (a main-actor closure run off the main thread), so it's walked here.
    func testSpokenAnswerStarts() {
        continueAfterFailure = true
        let app = launch(["-demo"])
        tab("Interview", app)
        let mic = app.buttons["Answer this question"]
        XCTAssertTrue(mic.waitForExistence(timeout: 5))
        mic.tap()
        settle(1.5)
        let start = app.buttons["Start answering"]
        guard start.waitForExistence(timeout: 3) else { return XCTFail("No Start answering button") }
        start.tap()

        // Answer every system permission alert that appears (speech, then microphone).
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let allow = springboard.buttons.matching(NSPredicate(format: "label IN {'Allow', 'OK'}")).firstMatch
            guard allow.waitForExistence(timeout: 4) else { break }
            allow.tap()
            settle(1)
        }
        settle(2)
        XCTAssertEqual(app.state, .runningForeground, "The app quit after Start answering")
        snap("25-speaking", app)
        note("speaking", app)
    }

    func testMockInterviewTyped() {
        continueAfterFailure = true
        let app = launch(["-demo"])
        tab("Interview", app)
        let start = app.buttons["start-mock"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        start.tap()
        settle(1.5)
        let short = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '10 minutes'")).firstMatch
        if short.waitForExistence(timeout: 3) { short.tap() }
        app.buttons["Start"].firstMatch.tap()
        let type = app.buttons["Type answers"]
        if type.waitForExistence(timeout: 5) { type.tap() }

        let field = app.textFields["Your answer"]
        for turn in 0..<7 {
            if app.buttons["Done"].exists { break }
            guard field.waitForExistence(timeout: 40) else { break }
            settle(0.5)
            if turn == 0 { snap("30-mock-question", app) }
            note("turn \(turn)", app)
            field.tap()
            field.typeText("First I'd clarify the requirements and the trade-off, then measure latency and failure modes, and pick the simplest design that holds.")
            if turn == 0 { snap("31-mock-typing", app) }
            app.buttons["Done answering"].tap()
            settle(1)
        }
        if app.buttons["Done"].waitForExistence(timeout: 30) {
            settle(1.5)
            snap("32-mock-report", app)
            note("report", app)
            app.swipeUp()
            settle()
            snap("33-mock-report-more", app)
        }
    }

    func testOnboarding() {
        continueAfterFailure = true
        let app = launch(["-demo", "-onboarding"])
        settle(2)
        snap("10-onboarding", app)
        for index in 0..<7 {
            if app.buttons["Backend"].exists { app.buttons["Backend"].tap() }
            let next = app.buttons.matching(NSPredicate(format: "label IN {'Get started', 'Continue', 'Skip', 'Build my plan'}")).firstMatch
            guard next.waitForExistence(timeout: 2), next.isHittable else { break }
            next.tap()
            settle(index == 5 ? 2.5 : 1)
            snap(String(format: "%02d-onboarding-step", 11 + index), app)
        }
    }

    // MARK: - Helpers

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments + ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    private func tab(_ name: String, _ app: XCUIApplication) {
        let button = app.tabBars.buttons[name]
        // A scrolled page shrinks the tab bar to one button (iOS 26); scrolling back up restores it.
        for _ in 0..<3 where !(button.exists && button.isHittable) {
            app.swipeDown()
            settle(0.5)
        }
        if button.waitForExistence(timeout: 3) {
            button.tap()
        } else {
            app.buttons[name].firstMatch.tap()
        }
        settle()
    }

    private func dismissCover(_ app: XCUIApplication) {
        for label in ["Close", "Cancel", "Done", "xmark", "End"] where app.buttons[label].exists {
            app.buttons[label].tap()
            settle()
            return
        }
        app.swipeDown(velocity: .fast)
        settle()
    }

    /// Entrance animations run for under a second; wait them out so shots are stable.
    private func settle(_ seconds: TimeInterval = 1) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    /// Every visible text on screen, kept as a text attachment for debugging flows on CI.
    private func note(_ name: String, _ app: XCUIApplication) {
        let texts = app.staticTexts.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }
        let attachment = XCTAttachment(string: texts.joined(separator: " | "))
        attachment.name = "note-" + name.replacingOccurrences(of: " ", with: "-")
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// A flow that can't go on: the screen and its texts are kept, and the test fails with the reason.
    private func stuck(_ reason: String, _ app: XCUIApplication) {
        snap("stuck-" + reason.replacingOccurrences(of: " ", with: "-"), app)
        note("stuck", app)
        XCTFail(reason)
    }

    private func snap(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
