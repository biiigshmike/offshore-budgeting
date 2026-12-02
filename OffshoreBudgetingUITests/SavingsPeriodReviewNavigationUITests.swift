import XCTest

@MainActor
final class SavingsPeriodReviewNavigationUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    #if targetEnvironment(macCatalyst) && !OFFSHORE_SCREENSHOTS
    func testMacReviewTodayBudgetEditRefreshesPeriodTotalsOnReturn() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTesting", "-uiTestScenarioBudgetMenus", "-uiTestInMemoryBudgetMenus", "-uiTestCategoryGoalHistory",
            "-tips_seenKeys", "tip.home.v1,tip.budgetdetail.v1",
            "-general_defaultBudgetingPeriod", "monthly", "-general_currencyCode", "USD",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        app.launch()
        let reviewToday = app.buttons["Review Today"].firstMatch
        XCTAssertTrue(reviewToday.waitForExistence(timeout: 15))
        reviewToday.tap()
        let reviewLink = app.descendants(matching: .any)["reviewToday.periodReview"].firstMatch
        if !reviewLink.waitForExistence(timeout: 5) {
            let mainWindow = app.windows["SceneWindow"]
            if mainWindow.exists, !mainWindow.isEnabled {
                throw XCTSkip("Catalyst XCTest exposed the disabled main window without the presented Review Today sheet.")
            }
            XCTFail("Review Today did not present Period Review.\n\(app.debugDescription)")
            return
        }
        reviewLink.tap()
        try openHistoricalPeriod(in: app)

        let acknowledgement = app.switches["savings.periodReview.acknowledged"]
        reveal(acknowledgement, in: app)
        acknowledgement.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let confirm = app.buttons["savings.periodReview.confirm"]
        XCTAssertTrue(confirm.isEnabled)

        openHistoricalBudget(in: app, scrollTowardTop: true)
        try editHistoricalExpense(in: app)
        app.buttons["BackButton"].firstMatch.tap()

        reveal(app.staticTexts["-$425.00"], in: app, scrollTowardTop: true)
        XCTAssertTrue(app.staticTexts["-$1,325.00"].exists, app.debugDescription)
        XCTAssertTrue(confirm.exists)
        XCTAssertFalse(confirm.isEnabled)

        openHistoricalBudget(in: app)
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Review Period"].waitForExistence(timeout: 5))
    }
    #endif

    func testReviewTodayBudgetOpensAndCanBeReopened() throws {
        let app = try launchApp()
        app.buttons["home.reviewToday"].tap()
        let reviewLink = app.buttons["reviewToday.periodReview"]
        XCTAssertTrue(reviewLink.waitForExistence(timeout: 5))
        reviewLink.tap()
        try openHistoricalPeriod(in: app)

        for _ in 0..<2 {
            openHistoricalBudget(in: app)
            let budget = app.navigationBars["History 1"]
            let back = budget.buttons["Review Period"]
            XCTAssertTrue(back.isHittable)
            back.tap()
            XCTAssertTrue(app.navigationBars["Review Period"].waitForExistence(timeout: 5))
        }
    }

    func testSavingsBudgetEditRefreshesPeriodTotalsOnReturn() throws {
        let app = try launchApp()
        app.tabBars.buttons["Accounts"].tap()
        app.buttons["accounts.destination.savings"].tap()
        let reviewLink = app.buttons["savings.openPeriodReview"]
        reveal(reviewLink, in: app)
        reviewLink.tap()
        try openHistoricalPeriod(in: app)
        XCTAssertTrue(app.staticTexts["-$300.00"].exists, app.debugDescription)

        let acknowledgement = app.switches["savings.periodReview.acknowledged"]
        reveal(acknowledgement, in: app)
        acknowledgement.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let confirm = app.buttons["savings.periodReview.confirm"]
        XCTAssertTrue(confirm.isEnabled)

        openHistoricalBudget(in: app, scrollTowardTop: true)
        try editHistoricalExpense(in: app)

        app.navigationBars["History 1"].buttons["Review Period"].tap()
        XCTAssertTrue(app.navigationBars["Review Period"].waitForExistence(timeout: 5))
        reveal(app.staticTexts["-$425.00"], in: app, scrollTowardTop: true)
        XCTAssertTrue(app.staticTexts["-$1,325.00"].exists, app.debugDescription)
        XCTAssertTrue(confirm.exists)
        XCTAssertFalse(confirm.isEnabled)
    }

    private func editHistoricalExpense(in app: XCUIApplication) throws {
        let expense = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Historical variable")).firstMatch
        reveal(expense, in: app)
        expense.tap()

        let editor = app.navigationBars["Edit Expense"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let amount = app.textFields["Amount"]
        let originalAmount = try XCTUnwrap(amount.value as? String)
        amount.tap()
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: originalAmount.count) + "425")
        editor.buttons["Save"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
    }

    private func launchApp() throws -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTesting", "-uiTestingReset", "-uiTestScenarioBudgetMenus", "-uiTestCategoryGoalHistory",
            "-tips_seenKeys", "tip.home.v1,tip.budgets.v1,tip.budgetdetail.v1,tip.cards.v1,tip.income.v1",
            "-general_defaultBudgetingPeriod", "monthly", "-general_currencyCode", "USD",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 15))
        try XCTSkipUnless(app.tabBars.buttons["Accounts"].exists, "This regression test uses the phone layout.")
        return app
    }

    private func openHistoricalPeriod(in app: XCUIApplication) throws {
        XCTAssertTrue(app.navigationBars["Period Review"].waitForExistence(timeout: 5))
        let calendar = Calendar.current
        let currentMonth = try XCTUnwrap(calendar.dateInterval(of: .month, for: .now))
        let previousMonth = try XCTUnwrap(calendar.date(byAdding: .month, value: -1, to: currentMonth.start))
        let startLabel = previousMonth.formatted(.dateTime.month(.abbreviated).day().year().locale(Locale(identifier: "en_US")))
        let period = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", startLabel)).firstMatch
        reveal(period, in: app)
        period.tap()
        XCTAssertTrue(app.navigationBars["Review Period"].waitForExistence(timeout: 5))
    }

    private func openHistoricalBudget(in app: XCUIApplication, scrollTowardTop: Bool = false) {
        let row = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "savings.periodReview.budget.", "History 1"
        )).firstMatch
        reveal(row, in: app, scrollTowardTop: scrollTowardTop)
        row.tap()
        XCTAssertTrue(app.navigationBars["History 1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Budget Actions"].waitForExistence(timeout: 5))
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, scrollTowardTop: Bool = false) {
        let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        for _ in 0..<6 {
            if element.exists, element.isHittable { return }
            let start = scrollTowardTop ? upper : lower
            let end = scrollTowardTop ? lower : upper
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(element.isHittable, "Couldn’t reveal \(element).\n\(app.debugDescription)")
    }
}
