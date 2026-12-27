//
//  AdaptiveRIRUITests.swift
//  AdaptiveRIRUITests
//
//  Smoke test: onboarding → build a plan → log one set → see it in History.
//
//  Every wait is an upper bound, never a sleep: the test moves on the moment
//  the element is ready. The bound is generous because the first render in a
//  fresh simulator compiles Metal shaders and is slow on a busy machine.
//

import XCTest

final class AdaptiveRIRUITests: XCTestCase {

    /// Upper bound for anything that appears or settles after a tap.
    private let patience: TimeInterval = 30

    override func setUpWithError() throws {
        continueAfterFailure = false

        // Safety net for any system alert that still shows up (Health,
        // notifications, …): decline it rather than let it eat a tap.
        addUIInterruptionMonitor(withDescription: "System alert") { alert in
            for label in ["Don’t Allow", "Don't Allow", "Not Now", "Cancel", "OK"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            return false
        }
    }

    func testOnboardToFirstLoggedWorkout() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--uitest",
            // Rest alerts would ask for notification permission the first time
            // a set is completed; the system alert then blocks the next tap.
            "-restAlerts", "NO",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()

        // Onboarding: three pages, then the builder.
        let next = ready(app.buttons["onboardingNext"])
        next.tap()
        ready(next).tap()
        ready(next).tap()

        // Step 1: all four lifts are on by default; enter a max for each.
        for (lift, value) in [("squat", "140"), ("bench", "100"), ("deadlift", "180"), ("ohp", "60")] {
            let field = ready(app.textFields["max-\(lift)"])
            field.tap()
            field.typeText(value)
        }
        // The decimal pad has no return key; dismiss it from the toolbar.
        let keyboardDone = app.keyboards.buttons["Done"].firstMatch
        if keyboardDone.waitForExistence(timeout: 5) { keyboardDone.tap() }
        ready(app.buttons["continueLifts"]).tap()

        // Step 2: 4 days is the default; pick Upper / Lower.
        ready(app.buttons["split-upper-lower-4"]).tap()

        // Step 3: create.
        ready(app.buttons["createPlanConfirm"]).tap()

        // Today shows the first workout.
        ready(app.buttons["startWorkout"]).tap()

        // Complete the first set and finish.
        let completeSet = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Complete set'")).firstMatch
        ready(completeSet).tap()
        ready(app.buttons["finishWorkout"]).tap()

        // Only one set is ticked, so the app asks before ending the workout.
        ready(app.buttons["Finish anyway"]).tap()

        // The summary sheet appears; Done closes it and the workout.
        let finish = app.buttons["finishWorkout"]
        ready(app.buttons["summaryDone"]).tap()

        // The sheet and the full-screen workout dismiss one after the other;
        // the tab bar underneath can't take a tap until both are gone.
        XCTAssertTrue(finish.waitForNonExistence(timeout: patience), "The workout screen never closed")

        // The session is in History (Profile tab → Workout history).
        ready(app.buttons["tab-profile"], hittable: true).tap()
        ready(app.descendants(matching: .any)["historyLink"].firstMatch).tap()
        XCTAssertTrue(app.staticTexts["Upper A"].firstMatch.waitForExistence(timeout: patience),
                      "The finished session is missing from History")
    }

    // MARK: - Helpers

    /// Waits until the element exists, then returns it. Elements inside a
    /// scroll view may be off screen or under the keyboard; `tap()` scrolls
    /// them into view, so existence is the right bar. Pass `hittable: true`
    /// for fixed controls (the tab bar) that must be tappable as they are.
    @discardableResult
    private func ready(_ element: XCUIElement, hittable: Bool = false,
                       file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let format = hittable ? "exists == true AND hittable == true" : "exists == true"
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: patience)
        XCTAssertEqual(result, .completed, "\(element) never became \(hittable ? "tappable" : "available")", file: file, line: line)
        return element
    }
}
