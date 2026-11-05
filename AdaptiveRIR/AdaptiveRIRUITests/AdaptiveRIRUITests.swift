//
//  AdaptiveRIRUITests.swift
//  AdaptiveRIRUITests
//
//  Smoke test: onboarding → build a plan → log one set → see it in History.
//

import XCTest

final class AdaptiveRIRUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testOnboardToFirstLoggedWorkout() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitest"]
        app.launch()

        // Onboarding: three pages, then the builder.
        let next = app.buttons["onboardingNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap(); next.tap(); next.tap()

        // Step 1: all four lifts are on by default; enter a max for each.
        for (lift, value) in [("squat", "140"), ("bench", "100"), ("deadlift", "180"), ("ohp", "60")] {
            let field = app.textFields["max-\(lift)"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(value)
        }
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 2) { done.tap() }
        app.buttons["continueLifts"].tap()

        // Step 2: 4 days is the default; pick Upper / Lower.
        let split = app.buttons["split-upper-lower-4"]
        XCTAssertTrue(split.waitForExistence(timeout: 5))
        split.tap()

        // Step 3: create.
        let create = app.buttons["createPlanConfirm"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()

        // Today shows the first workout.
        let start = app.buttons["startWorkout"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()

        // Complete the first set and finish.
        let completeSet = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Complete set'")).firstMatch
        XCTAssertTrue(completeSet.waitForExistence(timeout: 5))
        completeSet.tap()

        let finish = app.buttons["finishWorkout"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        finish.tap()

        // The summary sheet appears; Done closes it and the workout.
        let summaryDone = app.buttons["summaryDone"]
        XCTAssertTrue(summaryDone.waitForExistence(timeout: 5))
        summaryDone.tap()

        // The session is in History (Profile tab → Workout history).
        app.buttons["tab-profile"].tap()
        let history = app.buttons["historyLink"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.tap()
        XCTAssertTrue(app.staticTexts["Upper A"].firstMatch.waitForExistence(timeout: 5))
    }
}
