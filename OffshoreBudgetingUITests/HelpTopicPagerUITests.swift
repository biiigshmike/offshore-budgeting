import XCTest

@MainActor
final class HelpTopicPagerUITests: XCTestCase {
    func testPagerCrossesEverySectionBoundaryInBothDirections() throws {
        let app = try launchHelp()
        let boundaries = [
            ("Introduction", "Excursion Mode", "Home"),
            ("Home", "Home Dashboard Widgets", "Budgets"),
            ("Budgets", "Calculations", "Income"),
            ("Income", "Calculations", "Accounts"),
            ("Accounts", "Offshore Savings", "Settings")
        ]

        let sectionHeading = app.staticTexts["helpTopicDestination"]
        let back = app.buttons["helpPagerBack"]
        let next = app.buttons["helpPagerNext"]
        for (section, lastTopic, nextSection) in boundaries {
            openTopic(lastTopic, in: section, app: app)
            XCTAssertTrue(app.navigationBars[lastTopic].waitForExistence(timeout: 5))
            XCTAssertEqual(sectionHeading.label, section)
            XCTAssertTrue(next.isEnabled)
            XCTAssertEqual(next.label, "Next, \(nextSection), Overview")
            next.tap()

            let overview = app.navigationBars["Overview"]
            XCTAssertTrue(overview.waitForExistence(timeout: 5))
            XCTAssertEqual(sectionHeading.label, nextSection)
            XCTAssertTrue(sectionHeading.isHittable)
            XCTAssertTrue(back.isEnabled)
            XCTAssertEqual(back.label, "Back, \(section), \(lastTopic)")
            back.tap()
            XCTAssertTrue(app.navigationBars[lastTopic].waitForExistence(timeout: 5))
            XCTAssertEqual(sectionHeading.label, section)

            next.tap()
            XCTAssertTrue(overview.waitForExistence(timeout: 5))
            overview.buttons.firstMatch.tap()
            let sectionBar = app.navigationBars[section]
            XCTAssertTrue(sectionBar.waitForExistence(timeout: 5))
            sectionBar.buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Help"].waitForExistence(timeout: 5))
        }
    }

    func testFirstTopicDisablesBackAndLastTopicReturnsToContents() throws {
        let app = try launchHelp()
        openTopic("The Building Blocks", in: "Introduction", app: app)
        let back = app.buttons["helpPagerBack"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertFalse(back.isEnabled)
        XCTAssertTrue(app.buttons["helpPagerNext"].isEnabled)

        app.navigationBars["The Building Blocks"].buttons.firstMatch.tap()
        app.navigationBars["Introduction"].buttons.firstMatch.tap()
        openTopic("Workspaces", in: "Settings", app: app)
        assertReturnToHelp(in: app)
    }

    func testSectionBoundaryButtonsStackAtLargestAccessibilityTextSize() throws {
        let app = try launchHelp(extraArguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        openTopic("Offshore Savings", in: "Accounts", app: app)

        let back = app.buttons["helpPagerBack"]
        let next = app.buttons["helpPagerNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(back.isHittable)
        XCTAssertTrue(next.isHittable)
        XCTAssertLessThan(back.frame.maxY, next.frame.minY)
        attachScreenshot("Help section boundary at largest text size")
        next.tap()
        XCTAssertTrue(app.navigationBars["Overview"].waitForExistence(timeout: 5))
    }

    func testLastSearchResultReturnsToUnfilteredContents() throws {
        let app = try launchHelp()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("How do I back up a workspace?")

        let result = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Workspaces")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        reveal(result, app: app)
        result.tap()
        let openTopic = app.buttons["helpOpenTopic.settings-workspaces"]
        XCTAssertTrue(openTopic.waitForExistence(timeout: 5))
        reveal(openTopic, app: app)
        openTopic.tap()

        let workspaces = app.navigationBars["Workspaces"]
        XCTAssertTrue(workspaces.waitForExistence(timeout: 5))
        workspaces.buttons.firstMatch.tap()
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertEqual(search.value as? String, "How do I back up a workspace?")
        reveal(openTopic, app: app)
        openTopic.tap()

        assertReturnToHelp(in: app)
        XCTAssertFalse(result.exists)
    }

    func testLastTopicReturnsToContentsInsideHelpSheet() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTesting", "-uiTestingReset", "-uiTestScenarioWorkspaceProgress", "-uiTestProgressHandoff",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        app.launch()

        let help = app.buttons["Open Help Guide"]
        reveal(help, app: app)
        help.tap()
        openTopic("Workspaces", in: "Settings", app: app)
        assertReturnToHelp(in: app)
        app.navigationBars["Help"].buttons["Close"].tap()
        XCTAssertTrue(help.waitForExistence(timeout: 5))
    }

    func testExplanationRemainsReadableWhenSelectingScreenshotsAndClosingFullscreen() throws {
        let app = try launchHelp()
        openTopic("Customization", in: "Home", app: app)

        let explanation = app.staticTexts["helpSectionBody.home-customization-edit-home"]
        XCTAssertTrue(explanation.waitForExistence(timeout: 5))
        let fullExplanation = explanation.label
        XCTAssertTrue(fullExplanation.hasPrefix("On iPhone or iPad, choose Edit on Home"))
        XCTAssertTrue(fullExplanation.contains("On Mac, Edit opens the editor beside Home."))

        let firstImage = app.buttons["helpMedia.home-customization-edit-home-1"]
        let secondImage = app.buttons["helpMedia.home-customization-edit-home-2"]
        reveal(secondImage, app: app)
        XCTAssertLessThan(explanation.frame.minY, firstImage.frame.minY)
        secondImage.tap()

        let caption = app.staticTexts["helpMediaCaption.home-customization-edit-home"]
        XCTAssertTrue(caption.label.hasPrefix("Drag items in Pinned on Dashboard."))
        XCTAssertEqual(explanation.label, fullExplanation)

        secondImage.tap()
        let fullscreenCaption = app.staticTexts["Drag pinned items into your preferred order."]
        XCTAssertTrue(fullscreenCaption.waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(secondImage.waitForExistence(timeout: 5))
        XCTAssertEqual(explanation.label, fullExplanation)

        for _ in 0..<6 where !explanation.isHittable {
            app.swipeDown()
        }
        XCTAssertTrue(explanation.isHittable)
        attachScreenshot("Help explanation and screenshots")
    }

    func testSearchOpensMatchingSectionAndPagerReturnsToTop() throws {
        let app = try launchHelp()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Filter Expenses")

        let result = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Budget Details")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        reveal(result, app: app)
        result.tap()
        let openTopic = app.buttons["helpOpenTopic.budgets-budget-details"]
        XCTAssertTrue(openTopic.waitForExistence(timeout: 5))
        reveal(openTopic, app: app)
        openTopic.tap()

        XCTAssertTrue(app.navigationBars["Budget Details"].waitForExistence(timeout: 5))
        let matchedHeading = app.staticTexts["helpSectionHeading.budgets-details-filter-expenses"]
        XCTAssertTrue(matchedHeading.waitForExistence(timeout: 5))
        XCTAssertTrue(matchedHeading.isHittable)
        XCTAssertFalse(app.staticTexts["helpSectionHeading.budgets-details-add-expense"].isHittable)
        XCTAssertTrue(app.staticTexts["helpSectionBody.budgets-details-filter-expenses"].label.hasPrefix("Use Categories, the expense type picker, or Search"))
        attachScreenshot("Help search matching section")

        app.buttons["helpPagerNext"].tap()
        XCTAssertTrue(app.navigationBars["Category Goals"].waitForExistence(timeout: 5))
        app.buttons["helpPagerBack"].tap()
        XCTAssertTrue(app.navigationBars["Budget Details"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["helpSectionHeading.budgets-details-add-expense"].isHittable)
    }

    func testPagerStaysSeparateFromTabsAndKeepsTopicAcrossRotation() throws {
        continueAfterFailure = false
        let device = XCUIDevice.shared
        device.orientation = .portrait
        defer { device.orientation = .portrait }

        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTesting", "-uiTestingReset", "-uiTestScenarioWorkspaceProgress",
            "-tips_seenKeys", "tip.home.v1,tip.budgets.v1,tip.cards.v1,tip.income.v1,tip.budgetdetail.v1",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        app.launch()

        let settingsTab = app.tabBars.buttons["Settings"]
        try XCTSkipUnless(settingsTab.waitForExistence(timeout: 10), "This test uses the iPhone tab layout.")
        settingsTab.tap()
        for title in ["settings_help", "Introduction", "Planned Expenses"] {
            let row = app.buttons[title].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
        }

        let back = app.buttons["helpPagerBack"]
        let next = app.buttons["helpPagerNext"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(next.isHittable)
        XCTAssertFalse(app.tabBars.buttons["helpPagerNext"].exists)
        attachScreenshot("Help portrait footer")

        device.orientation = .landscapeLeft
        XCTAssertTrue(app.navigationBars["Planned Expenses"].exists)
        XCTAssertTrue(settingsTab.exists)
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(back.isHittable)
        XCTAssertFalse(app.tabBars.buttons["helpPagerNext"].exists)
        attachScreenshot("Help landscape footer")
        next.tap()
        XCTAssertTrue(app.navigationBars["Variable Expenses"].waitForExistence(timeout: 5))

        device.orientation = .portrait
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Variable Expenses"].exists)
        back.tap()
        XCTAssertTrue(app.navigationBars["Planned Expenses"].waitForExistence(timeout: 5))
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launchHelp(extraArguments: [String] = []) throws -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTesting", "-uiTestingReset", "-uiTestScenarioWorkspaceProgress",
            "-tips_seenKeys", "tip.home.v1,tip.budgets.v1,tip.cards.v1,tip.income.v1,tip.budgetdetail.v1",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ] + extraArguments
        app.launch()
        let settingsTab = app.tabBars.buttons["Settings"]
        try XCTSkipUnless(settingsTab.waitForExistence(timeout: 10), "This test uses the iPhone tab layout.")
        settingsTab.tap()
        let help = app.buttons["settings_help"].firstMatch
        reveal(help, app: app)
        help.tap()
        return app
    }

    private func openTopic(_ title: String, in destination: String, app: XCUIApplication) {
        for label in [destination, title] {
            let row = app.collectionViews.buttons[label].firstMatch
            reveal(row, app: app)
            row.tap()
        }
    }

    private func assertReturnToHelp(in app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["Workspaces"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["helpPagerBack"].isEnabled)
        XCTAssertFalse(app.buttons["helpPagerNext"].exists)
        let returnToHelp = app.buttons["helpPagerReturnToHelp"]
        XCTAssertTrue(returnToHelp.isHittable)
        XCTAssertEqual(returnToHelp.label, "Return to Help")
        returnToHelp.tap()
        XCTAssertTrue(app.navigationBars["Help"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.searchFields.firstMatch.exists)
        XCTAssertTrue(app.collectionViews.buttons["Introduction"].firstMatch.exists)
    }

    private func reveal(_ element: XCUIElement, app: XCUIApplication) {
        for _ in 0..<6 where !element.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }
}
