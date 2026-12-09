//
//  OffshoreBudgetingUITests.swift
//  OffshoreBudgetingUITests
//
//  Created by Michael Brown on 1/20/26.
//

import XCTest

final class OffshoreBudgetingUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testOnboarding_iCloudExistingWorkspace_canSelectAndAdvance() throws {
        let app = makeAppForUITesting(
            scenario: "-uiTestScenarioICloudHasExistingWorkspace"
        )
        app.launch()

        app.buttons["Get Started"].tap()
        chooseStartFresh(in: app)
        app.buttons["iCloud"].tap()

        let existingWorkspace = app.buttons["Existing iCloud Workspace"].firstMatch
        XCTAssertTrue(existingWorkspace.waitForExistence(timeout: 5))
        existingWorkspace.tap()

        app.buttons["Next"].tap()

        let nextStepTitle = privacyStepTitle(in: app, usesICloud: true)
        XCTAssertTrue(nextStepTitle.waitForExistence(timeout: 5))
    }

    @MainActor
    func testOnboarding_reselectingICloud_preservesWorkspaceAndCanAdvance() throws {
        let app = makeAppForUITesting(scenario: "-uiTestScenarioICloudHasExistingWorkspace")
        app.launch()

        app.buttons["Get Started"].tap()
        chooseStartFresh(in: app)
        app.buttons["iCloud"].tap()
        XCTAssertTrue(app.buttons["Existing iCloud Workspace"].firstMatch.waitForExistence(timeout: 5))

        app.buttons["Add Workspace"].tap()
        let nameField = app.textFields["Name"].firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("Retained Workspace")
        app.buttons["Save"].tap()

        let retainedWorkspace = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "Retained Workspace")
        ).firstMatch
        XCTAssertTrue(retainedWorkspace.waitForExistence(timeout: 5))

        app.buttons["Back"].tap()
        XCTAssertTrue(app.staticTexts["onboarding.storageHeading"].waitForExistence(timeout: 5))
        app.buttons["iCloud"].tap()

        XCTAssertTrue(retainedWorkspace.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Existing iCloud Workspace"].firstMatch.exists)
        app.buttons["Next"].tap()
        XCTAssertTrue(privacyStepTitle(in: app, usesICloud: true).waitForExistence(timeout: 5))
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }

    @MainActor
    func testOnboarding_iCloudTimeout_thenAddWorkspace_canAdvance() throws {
        let app = makeAppForUITesting(
            scenario: "-uiTestScenarioICloudEmpty"
        )
        app.launch()

        app.buttons["Get Started"].tap()
        chooseStartFresh(in: app)
        app.buttons["iCloud"].tap()

        let slowLoadingTitle = app.staticTexts["Still Checking iCloud"].firstMatch
        XCTAssertTrue(slowLoadingTitle.waitForExistence(timeout: 10))

        app.buttons["Add Workspace"].tap()

        let nameField = app.textFields["Name"].firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("Personal")

        app.buttons["Save"].tap()

        let createdWorkspace = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Personal")).firstMatch
        XCTAssertTrue(createdWorkspace.waitForExistence(timeout: 5))

        app.buttons["Next"].tap()

        let nextStepTitle = privacyStepTitle(in: app, usesICloud: true)
        XCTAssertTrue(nextStepTitle.waitForExistence(timeout: 5))
    }

    @MainActor
    func testOnboarding_iCloudDelayedWorkspace_keepsLoadingUntilWorkspaceArrives() throws {
        let app = makeAppForUITesting(
            scenario: "-uiTestScenarioICloudDelayedWorkspace"
        )
        app.launch()

        app.buttons["Get Started"].tap()
        chooseStartFresh(in: app)
        app.buttons["iCloud"].tap()

        let loadingTitle = app.staticTexts["Setting Up iCloud Sync"].firstMatch
        XCTAssertTrue(loadingTitle.waitForExistence(timeout: 3))

        let emptyStateTitle = app.staticTexts["No iCloud Workspaces Found"].firstMatch
        XCTAssertFalse(emptyStateTitle.exists)

        let delayedWorkspace = app.buttons["Delayed iCloud Workspace"].firstMatch
        XCTAssertTrue(delayedWorkspace.waitForExistence(timeout: 15))
        XCTAssertFalse(emptyStateTitle.exists)
        XCTAssertFalse(app.staticTexts["Personal"].exists)
        XCTAssertFalse(app.staticTexts["Work"].exists)
    }

    @MainActor
    func testOnboarding_localFlow_doesNotCreateStarterBudget() throws {
        let app = makeAppForUITesting(
            scenario: "-uiTestScenarioICloudEmpty"
        )
        app.launchArguments += ["-tips_seenKeys", "tip.home.v1,tip.budgets.v1"]
        app.launch()

        app.buttons["Get Started"].tap()
        chooseStartFresh(in: app)
        let onDeviceButton = app.buttons["On Device"].firstMatch
        XCTAssertTrue(onDeviceButton.waitForExistence(timeout: 5))
        onDeviceButton.tap()

        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Personal")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Work")).firstMatch.exists)
        XCTAssertFalse(app.buttons["Start with Personal"].exists)
        XCTAssertFalse(app.staticTexts["No Workspaces Yet"].exists)

        app.buttons["Next"].tap()
        XCTAssertTrue(privacyStepTitle(in: app, usesICloud: false).waitForExistence(timeout: 5))

        app.buttons["Next"].tap()
        XCTAssertTrue(onboardingStepTitle("Categories", in: app).waitForExistence(timeout: 5))

        app.buttons["Next"].tap()
        XCTAssertTrue(onboardingStepTitle("Cards", in: app).waitForExistence(timeout: 5))
        app.buttons["Next"].tap()
        XCTAssertTrue(app.alerts["Card Required"].waitForExistence(timeout: 5))
        app.alerts["Card Required"].buttons["OK"].tap()

        app.buttons["onboarding.emptyStateAdd"].tap()

        let cardNameField = app.textFields["Credit Card, Checking, or Cash"].firstMatch
        XCTAssertTrue(cardNameField.waitForExistence(timeout: 5))
        cardNameField.tap()
        cardNameField.typeText("Checking")
        app.buttons["Save"].tap()

        app.buttons["Next"].tap()
        XCTAssertTrue(onboardingStepTitle("Presets", in: app).waitForExistence(timeout: 5))

        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Back"].tap()
        XCTAssertTrue(onboardingStepTitle("Cards", in: app).waitForExistence(timeout: 5))
        app.buttons["Next"].tap()
        XCTAssertTrue(onboardingStepTitle("Presets", in: app).waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        let skip = app.buttons["workspaceProgressSkip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        let addBudget = app.buttons["workspaceProgressStep_budget"]
        for _ in 0..<4 where !addBudget.isHittable { app.swipeUp() }
        addBudget.tap()
        let budgetForm = app.navigationBars["Add Budget"]
        XCTAssertTrue(budgetForm.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["budget.cards"].label.contains("Checking"))
        budgetForm.buttons["Cancel"].tap()
        skip.tap()
        let releaseTitle = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "What’s New in ")).firstMatch
        if releaseTitle.waitForExistence(timeout: 3) {
            app.buttons["Continue"].firstMatch.tap()
        }

        let budgetsTab = app.tabBars.buttons["Budgets"].firstMatch
        XCTAssertTrue(budgetsTab.waitForExistence(timeout: 5))
        budgetsTab.tap()

        let emptyBudgetsTitle = app.staticTexts["No Budgets Yet"].firstMatch
        XCTAssertTrue(emptyBudgetsTitle.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["March 2026"].firstMatch.exists)
    }

    @MainActor
    func testOnboarding_copilotCanBeSkippedWithoutChoosingFile() {
        let app = makeAppForUITesting(scenario: "-uiTestScenarioWorkspaceProgress")
        app.launchArguments.append("-uiTestFreshBudgetingOnboarding")
        openHistoryOnboarding(source: "copilot", in: app)

        let skip = app.navigationBars.buttons["copilotImport.skip"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()

        XCTAssertTrue(privacyStepTitle(in: app, usesICloud: false).waitForExistence(timeout: 5))
        app.buttons["Back"].tap()
        XCTAssertTrue(onboardingStepTitle("Workspaces", in: app).waitForExistence(timeout: 5))
        app.buttons["Next"].tap()
        XCTAssertTrue(privacyStepTitle(in: app, usesICloud: false).waitForExistence(timeout: 5))
    }

    @MainActor
    func testOnboarding_statementsImportCreatesWorkspaceSetup() {
        let app = makeAppForUITesting(scenario: "-uiTestScenarioWorkspaceProgress")
        app.launchArguments += [
            "-uiTestFreshBudgetingOnboarding", "-uiTestUseStatementImportFixture",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        openHistoryOnboarding(source: "statements", in: app)

        let chooseFiles = app.buttons["statementsImport.chooseFile"].firstMatch
        XCTAssertTrue(chooseFiles.waitForExistence(timeout: 5))
        chooseFiles.tap()

        let commit = app.buttons["statementsImport.commit"].firstMatch
        XCTAssertTrue(commit.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        commit.tap()
        let confirm = app.alerts.buttons["Import"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        XCTAssertTrue(app.staticTexts["Imported into Personal"].waitForExistence(timeout: 5))
        let continueSetup = app.buttons["statementsImport.continue"].firstMatch
        XCTAssertTrue(continueSetup.waitForExistence(timeout: 5))
        continueSetup.tap()
        XCTAssertTrue(privacyStepTitle(in: app, usesICloud: false).waitForExistence(timeout: 5))
    }

    @MainActor
    func testOnboarding_statementsCanBeSkipped() {
        let app = makeAppForUITesting(scenario: "-uiTestScenarioWorkspaceProgress")
        app.launchArguments.append("-uiTestFreshBudgetingOnboarding")
        openHistoryOnboarding(source: "statements", in: app)

        let cancel = app.buttons["statementsImport.skip"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(privacyStepTitle(in: app, usesICloud: false).waitForExistence(timeout: 5))
    }

    @MainActor
    func testOnboarding_ynabRegisterReviewsIncomeAndFlagsPossibleDuplicatesOnReopen() {
        let app = makeAppForUITesting(scenario: "-uiTestScenarioWorkspaceProgress")
        app.launchArguments += [
            "-uiTestFreshBudgetingOnboarding", "-uiTestUseYNABImportFixture",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        openHistoryOnboarding(source: "ynab", in: app)

        let chooseFile = app.buttons["ynabImport.chooseFile"].firstMatch
        XCTAssertTrue(chooseFile.waitForExistence(timeout: 5))
        chooseFile.tap()

        let commit = app.navigationBars.buttons["ynabImport.commit"].firstMatch
        XCTAssertTrue(commit.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        assertNeedsAttention(in: app)

        classifyYNABDepositAsIncome(in: app)
        commit.tap()
        let confirmation = app.alerts["Import selected transactions?"]
        let importConfirmation = confirmation.buttons["Import"]
        XCTAssertTrue(importConfirmation.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmation.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Transactions ready: 5")).firstMatch.exists)
        importConfirmation.tap()

        let transactions = app.descendants(matching: .any).matching(identifier: "ynabImport.receipt.importedCount").firstMatch
        XCTAssertTrue(transactions.waitForExistence(timeout: 5))
        XCTAssertTrue(transactions.label.contains("5") || transactions.value as? String == "5" || transactions.staticTexts["5"].exists)
        app.navigationBars.buttons["ynabImport.continue"].firstMatch.tap()

        XCTAssertTrue(privacyStepTitle(in: app, usesICloud: false).waitForExistence(timeout: 5))
        app.buttons["Next"].tap()
        XCTAssertTrue(onboardingStepTitle("Categories", in: app).waitForExistence(timeout: 5))
        let importedCategories = app.descendants(matching: .any).matching(identifier: "onboarding.history.importedCategories").firstMatch
        XCTAssertTrue(importedCategories.waitForExistence(timeout: 5))
        XCTAssertTrue(importedCategories.label.contains("YNAB") || importedCategories.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "YNAB")).firstMatch.exists)

        app.buttons["Next"].tap()
        XCTAssertTrue(onboardingStepTitle("Cards", in: app).waitForExistence(timeout: 5))
        app.buttons["Next"].tap()
        XCTAssertTrue(onboardingStepTitle("Presets", in: app).waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        let skipProgress = app.buttons["workspaceProgressSkip"]
        if skipProgress.waitForExistence(timeout: 5) {
            skipProgress.tap()
        }
        openManageWorkspaces(in: app)
        chooseHistorySource("ynab", in: app)

        XCTAssertTrue(chooseFile.waitForExistence(timeout: 5))
        chooseFile.tap()
        classifyYNABDepositAsIncome(in: app)
        XCTAssertTrue(commit.exists)
        XCTAssertFalse(commit.isEnabled)
    }

    @MainActor
    func testOnboarding_ynabFullExportCreatesMonthlyBudgetsAndRecordedBills() {
        let app = makeAppForUITesting(scenario: "-uiTestScenarioWorkspaceProgress")
        app.launchArguments += [
            "-uiTestFreshBudgetingOnboarding", "-uiTestUseYNABFullExportFixture",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        openHistoryOnboarding(source: "ynab", in: app)

        let chooseFile = app.buttons["ynabImport.chooseFile"].firstMatch
        XCTAssertTrue(chooseFile.waitForExistence(timeout: 5))
        chooseFile.tap()

        let needsReview = app.buttons["ynabImport.summary.needsReview"].firstMatch
        XCTAssertTrue(needsReview.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(needsReview.value as? String, "1")
        needsReview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["Needs Attention"].firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 5))
        let deposit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Studio Deposit")).firstMatch
        XCTAssertTrue(deposit.wait(for: \.isHittable, toEqual: true, timeout: 5))
        classifyYNABDepositAsIncome(in: app, allowScrolling: false)

        let ready = app.buttons["ynabImport.summary.transactionsReady"].firstMatch
        revealYNABSummaryControl(ready, in: app)
        XCTAssertEqual(ready.value as? String, "8")
        XCTAssertFalse(needsReview.exists)

        for (row, heading) in [
            ("transactionsReady", "Ready to Import"),
            ("newCards", "Match Accounts to Cards"),
            ("newCategories", "Match Categories"),
            ("budgetsToCreate", "Monthly Budgets"),
            ("categoryLimits", "Monthly Budgets")
        ] {
            assertYNABSummaryJump(row, heading: heading, in: app)
        }

        let includeBudgets = app.switches["ynabImport.includeMonthlyBudgets"].firstMatch
        revealYNABSummaryControl(includeBudgets, in: app)
        includeBudgets.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertFalse(app.buttons["ynabImport.summary.budgetsToCreate"].exists)
        XCTAssertFalse(app.buttons["ynabImport.summary.categoryLimits"].exists)
        includeBudgets.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()

        let assign = app.switches["ynabImport.assignPreset"].firstMatch
        for _ in 0..<8 where !assign.isHittable { app.swipeUp() }
        XCTAssertTrue(assign.isHittable)
        XCTAssertEqual(assign.value as? String, "0")
        assign.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(assign.value as? String, "1")
        assertYNABSummaryJump("presetsSelected", heading: "Suggested Presets", in: app)

        let commit = app.navigationBars.buttons["ynabImport.commit"].firstMatch
        XCTAssertTrue(commit.isEnabled)
        commit.tap()
        let confirmation = app.alerts["Import selected changes?"]
        let importConfirmation = confirmation.buttons["Import"]
        XCTAssertTrue(importConfirmation.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmation.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Transactions ready: 8")).firstMatch.exists)
        XCTAssertTrue(confirmation.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Presets selected: 1")).firstMatch.exists)
        importConfirmation.tap()

        for (identifier, count) in [
            ("importedCount", "8"), ("budgets", "4"), ("limits", "3"), ("presets", "1"), ("recordedPayments", "3")
        ] {
            let item = app.descendants(matching: .any).matching(identifier: "ynabImport.receipt.\(identifier)").firstMatch
            for _ in 0..<5 where !item.exists { app.swipeUp() }
            XCTAssertTrue(item.exists)
            XCTAssertTrue(
                item.label.contains(count) || item.value as? String == count || item.staticTexts[count].exists,
                "Expected \(identifier) to contain \(count). Found \(item.label), value \(String(describing: item.value))."
            )
        }
        XCTAssertTrue(app.navigationBars.buttons["ynabImport.continue"].firstMatch.exists)
    }

    @MainActor
    func testOnboarding_copilotImportsBudgetsAndRecordedPresetPayments() {
        let app = makeAppForUITesting(scenario: "-uiTestScenarioWorkspaceProgress")
        app.launchArguments += [
            "-uiTestFreshBudgetingOnboarding", "-uiTestUseCopilotImportFixture",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        openHistoryOnboarding(source: "copilot", in: app)

        let header = app.navigationBars["Copilot Money"].firstMatch
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        XCTAssertTrue(header.buttons["copilotImport.skip"].firstMatch.exists)
        let commit = header.buttons["copilotImport.commit"].firstMatch
        XCTAssertTrue(commit.exists)
        XCTAssertFalse(commit.isEnabled)

        let exportHelp = app.buttons["copilotImport.exportHelp"].firstMatch
        XCTAssertTrue(exportHelp.waitForExistence(timeout: 5))
        XCTAssertEqual(exportHelp.label, "How to export from Copilot Money")
        exportHelp.tap()
        let helpHeader = app.navigationBars["Export Help"]
        XCTAssertTrue(helpHeader.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Tap Export your transactions."].exists)
        helpHeader.buttons["Close"].tap()
        XCTAssertTrue(header.waitForExistence(timeout: 5))

        let chooseFile = app.buttons["copilotImport.chooseFile"].firstMatch
        XCTAssertTrue(chooseFile.waitForExistence(timeout: 5))
        chooseFile.tap()
        XCTAssertTrue(commit.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        assertNeedsAttention(in: app)

        let assign = app.switches["copilotImport.assignPreset"].firstMatch
        for _ in 0..<8 where !assign.isHittable { app.swipeUp() }
        XCTAssertTrue(assign.isHittable)
        XCTAssertEqual(assign.value as? String, "0")
        assign.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(assign.value as? String, "1")

        commit.tap()
        let confirmation = app.alerts["Import selected changes?"]
        let importConfirmation = confirmation.buttons["Import"]
        XCTAssertTrue(importConfirmation.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmation.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Transactions ready: 6")).firstMatch.exists)
        XCTAssertTrue(confirmation.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Presets selected: 1")).firstMatch.exists)
        importConfirmation.tap()

        let continueSetup = app.navigationBars.buttons["copilotImport.continue"].firstMatch
        XCTAssertTrue(continueSetup.waitForExistence(timeout: 5))
        XCTAssertEqual(continueSetup.label, "Continue")
        let transactions = app.descendants(matching: .any)["copilotImport.receipt.importedCount"].firstMatch
        XCTAssertTrue(transactions.waitForExistence(timeout: 5), "The receipt should open at its transaction summary.")

        for (identifier, count) in [
            ("importedCount", "6"), ("budgets", "3"), ("limits", "0"), ("presets", "1"), ("recordedPayments", "3")
        ] {
            let item = app.descendants(matching: .any).matching(identifier: "copilotImport.receipt.\(identifier)").firstMatch
            for _ in 0..<5 where !item.exists { app.swipeUp() }
            XCTAssertTrue(item.exists)
            XCTAssertTrue(
                item.label.contains(count) || item.value as? String == count || item.staticTexts[count].exists,
                "Expected \(identifier) to contain \(count). Found \(item.label), value \(String(describing: item.value))."
            )
        }

        continueSetup.tap()
        XCTAssertTrue(privacyStepTitle(in: app, usesICloud: false).waitForExistence(timeout: 5))
    }

    @MainActor
    func testOnboarding_rocketMoneyImportsThePrefilledSetupWithOneConfirmation() {
        let app = makeAppForUITesting(scenario: "-uiTestScenarioWorkspaceProgress")
        app.launchArguments += [
            "-uiTestFreshBudgetingOnboarding", "-uiTestUseRocketMoneyImportFixture",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        openHistoryOnboarding(source: "rocketMoney", in: app)
        assertRocketMoneySampleReceipt(in: app, finishLabel: "Continue")
        XCTAssertTrue(privacyStepTitle(in: app, usesICloud: false).waitForExistence(timeout: 5))
    }

    @MainActor
    func testManageWorkspaces_toolbarActionsAreDirectlyAvailable() {
        let app = makeAppForUITesting(scenario: "-uiTestScenarioWorkspaceProgress")
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let skipProgress = app.buttons["workspaceProgressSkip"]
        if skipProgress.waitForExistence(timeout: 5) { skipProgress.tap() }
        openManageWorkspaces(in: app)

        let toolbar = app.navigationBars["Workspaces"]
        let importWorkspace = toolbar.buttons["Import Workspace File"]
        let importFrom = app.buttons["workspace.importFrom"]
        let importHistory = app.buttons["workspace.importHistory"]
        let exportWorkspace = toolbar.buttons["Export Workspace"]
        let addWorkspace = toolbar.buttons["Add Workspace"]
        for button in [importWorkspace, exportWorkspace, addWorkspace] {
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            XCTAssertTrue(button.isHittable)
        }

        addWorkspace.tap()
        let addSheet = app.navigationBars["Add Workspace"]
        XCTAssertTrue(addSheet.waitForExistence(timeout: 5))
        addSheet.buttons["Cancel"].tap()

        exportWorkspace.tap()
        let exportSheet = app.navigationBars["Export Workspace"]
        XCTAssertTrue(exportSheet.waitForExistence(timeout: 5))
        exportSheet.buttons["Cancel"].tap()

        importWorkspace.tap()
        let filePickerCancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(filePickerCancel.waitForExistence(timeout: 5))
        filePickerCancel.tap()
        XCTAssertTrue(toolbar.waitForExistence(timeout: 5))

        for _ in 0..<4 where !importFrom.isHittable { app.swipeUp() }
        XCTAssertTrue(importFrom.isHittable)
        XCTAssertEqual(importFrom.label, "Import from Another App")
        chooseHistorySource("copilot", in: app)
        XCTAssertTrue(app.buttons["copilotImport.chooseFile"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["copilotImport.chooseFile"].firstMatch.label, "Choose CSV")
        app.navigationBars.buttons["copilotImport.cancel"].firstMatch.tap()
        for _ in 0..<4 where !importHistory.isHittable { app.swipeUp() }
        XCTAssertTrue(importHistory.waitForExistence(timeout: 5))
        XCTAssertEqual(importHistory.label, "Past Imports")
        importHistory.tap()
        XCTAssertTrue(app.staticTexts["No imports yet"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testImportHistory_rocketMoneyCanCancelThenImportAndReviewDuplicates() {
        let app = makeAppForUITesting(scenario: "-uiTestScenarioWorkspaceProgress")
        app.launchArguments += ["-uiTestUseRocketMoneyImportFixture", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let skipProgress = app.buttons["workspaceProgressSkip"]
        if skipProgress.waitForExistence(timeout: 5) { skipProgress.tap() }
        openManageWorkspaces(in: app)
        chooseHistorySource("rocketMoney", in: app)

        let chooseFile = app.buttons["rocketMoneyImport.chooseFile"].firstMatch
        XCTAssertTrue(chooseFile.waitForExistence(timeout: 5))
        chooseFile.tap()
        let commit = app.navigationBars.buttons["rocketMoneyImport.commit"].firstMatch
        XCTAssertTrue(commit.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        app.navigationBars.buttons["rocketMoneyImport.cancel"].firstMatch.tap()

        chooseHistorySource("rocketMoney", in: app)
        assertRocketMoneySampleReceipt(in: app, finishLabel: "Done")

        app.buttons["workspace.importHistory"].tap()
        let savedReceipt = app.buttons["workspace.importReceipt"].firstMatch
        XCTAssertTrue(savedReceipt.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "workspace.importReceipt").count, 1)
        savedReceipt.tap()
        let receiptDetail = app.navigationBars["Rocket Money"]
        XCTAssertTrue(receiptDetail.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Transactions"].firstMatch.exists)
        receiptDetail.buttons.firstMatch.tap()
        app.navigationBars["Past Imports"].buttons["Close"].tap()

        chooseHistorySource("rocketMoney", in: app)
        XCTAssertTrue(chooseFile.waitForExistence(timeout: 5))
        chooseFile.tap()
        assertNeedsAttention(in: app)
        XCTAssertFalse(commit.isEnabled)
    }

    @MainActor
    private func assertRocketMoneySampleReceipt(in app: XCUIApplication, finishLabel: String) {
        let chooseFile = app.buttons["rocketMoneyImport.chooseFile"].firstMatch
        XCTAssertTrue(chooseFile.waitForExistence(timeout: 5))
        chooseFile.tap()
        let commit = app.navigationBars.buttons["rocketMoneyImport.commit"].firstMatch
        XCTAssertTrue(commit.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        let budgetsToCreate = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Monthly budgets to create")).firstMatch
        XCTAssertTrue(budgetsToCreate.waitForExistence(timeout: 5))
        let includeBudgets = app.switches["rocketMoneyImport.includeMonthlyBudgets"].firstMatch
        XCTAssertTrue(includeBudgets.isHittable)
        let budgetSwitch = includeBudgets.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
        budgetSwitch.tap()
        XCTAssertFalse(budgetsToCreate.exists)
        budgetSwitch.tap()
        XCTAssertTrue(budgetsToCreate.exists)
        assertNeedsAttention(in: app)
        commit.tap()
        let confirmation = app.alerts["Import selected changes?"].buttons["Import"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.tap()
        let finish = app.navigationBars.buttons["rocketMoneyImport.continue"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        XCTAssertEqual(finish.label, finishLabel)
        for (identifier, count) in [("importedCount", "6"), ("budgets", "3"), ("limits", "0"), ("presets", "0")] {
            let item = app.descendants(matching: .any).matching(identifier: "rocketMoneyImport.receipt.\(identifier)").firstMatch
            for _ in 0..<5 where !item.exists { app.swipeUp() }
            XCTAssertTrue(item.exists)
            XCTAssertTrue(item.label.contains(count) || item.value as? String == count || item.staticTexts[count].exists)
        }
        finish.tap()
    }

    #if OFFSHORE_SCREENSHOTS
    @MainActor
    func testScreenshots_preloadsTheSelectedHistoryProviderSample() {
        let app = XCUIApplication()
        app.launchEnvironment["OFFSHORE_UNIT_TEST_HOST"] = "0"
        app.launch()
        openManageWorkspaces(in: app)

        for (source, title, fileName) in [
            ("ynab", "YNAB", "YNAB Sample Full Export.zip"),
            ("copilot", "Copilot Money", "Copilot Money Sample.csv"),
            ("rocketMoney", "Rocket Money", "Rocket Money Sample.csv")
        ] {
            chooseHistorySource(source, in: app)
            let header = app.navigationBars[title].firstMatch
            XCTAssertTrue(header.waitForExistence(timeout: 8))
            let importButton = header.buttons["\(source)Import.commit"].firstMatch
            XCTAssertTrue(importButton.exists)
            let sampleFile = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", fileName)).firstMatch
            XCTAssertTrue(sampleFile.waitForExistence(timeout: 5))
            let assign = app.switches["\(source)Import.assignPreset"].firstMatch
            for _ in 0..<8 where !assign.isHittable { app.swipeUp() }
            XCTAssertTrue(assign.isHittable)
            XCTAssertEqual(assign.value as? String, "0")
            header.buttons["\(source)Import.cancel"].firstMatch.tap()
            XCTAssertTrue(app.buttons["workspace.importFrom"].firstMatch.waitForExistence(timeout: 5))
        }
    }
    #endif

    @MainActor
    func testOnboarding_storageHeadingAndRealDefaultWorkspaces() throws {
        let app = makeAppForUITesting(scenario: "-uiTestScenarioICloudEmpty")
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["Get Started"].tap()
        chooseStartFresh(in: app)
        let heading = app.staticTexts["onboarding.storageHeading"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        XCTAssertEqual(heading.label, "Where should Offshore save your data?")
        let storageScreenshot = XCTAttachment(screenshot: app.screenshot())
        storageScreenshot.name = "Storage heading on small iPhone"
        storageScreenshot.lifetime = .keepAlways
        add(storageScreenshot)
        app.buttons["On Device"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Personal")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Work")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["No Workspaces Yet"].exists)
        XCTAssertFalse(app.buttons["Start with Personal"].exists)
        let workspaceScreenshot = XCTAttachment(screenshot: app.screenshot())
        workspaceScreenshot.name = "Real default workspaces"
        workspaceScreenshot.lifetime = .keepAlways
        add(workspaceScreenshot)
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Work")).firstMatch.tap()
        app.buttons["Next"].tap()
        app.buttons["Back"].tap()
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Personal")).count, 1)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label != %@", "Work", "Add Workspace")).count, 1)
    }

    private func onboardingStepTitle(_ title: String, in app: XCUIApplication) -> XCUIElement {
        if #available(iOS 26.0, macCatalyst 26.0, *) {
            return app.navigationBars[title].firstMatch
        }
        return app.staticTexts[title].firstMatch
    }

    private func chooseStartFresh(in app: XCUIApplication) {
        let startFresh = app.buttons["onboarding.history.startFresh"]
        XCTAssertTrue(startFresh.waitForExistence(timeout: 5))
        startFresh.tap()
    }

    private func openHistoryOnboarding(source: String, in app: XCUIApplication) {
        app.launch()
        let getStarted = app.buttons["Get Started"].firstMatch
        XCTAssertTrue(getStarted.waitForExistence(timeout: 5))
        getStarted.tap()

        let sourceButton = app.buttons["onboarding.history.\(source)"]
        XCTAssertTrue(sourceButton.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboarding.history.ynab"].exists)
        XCTAssertTrue(app.buttons["onboarding.history.copilot"].exists)
        XCTAssertFalse(app.buttons["onboarding.history.monarch"].exists)
        sourceButton.tap()

        let onDevice = app.buttons["On Device"].firstMatch
        XCTAssertTrue(onDevice.waitForExistence(timeout: 5))
        onDevice.tap()

        XCTAssertTrue(onboardingStepTitle("Workspaces", in: app).waitForExistence(timeout: 5))
        let personal = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Personal")).firstMatch
        XCTAssertTrue(personal.waitForExistence(timeout: 5))
        personal.tap()
        app.buttons["Next"].tap()
    }

    private func openManageWorkspaces(in app: XCUIApplication) {
        let settings = app.tabBars.buttons["Settings"].firstMatch
        if settings.waitForExistence(timeout: 5) {
            if settings.isHittable {
                settings.tap()
            } else {
                settings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
        } else {
            app.buttons["Settings"].firstMatch.tap()
        }

        let workspaceMenu = app.navigationBars["Settings"].buttons["Workspaces"]
        if !workspaceMenu.waitForExistence(timeout: 3), settings.isHittable {
            settings.tap()
        }
        XCTAssertTrue(workspaceMenu.waitForExistence(timeout: 5))
        workspaceMenu.tap()
        app.buttons["Manage Workspaces"].firstMatch.tap()
    }

    private func chooseHistorySource(_ source: String, in app: XCUIApplication) {
        let importFrom = app.buttons["workspace.importFrom"].firstMatch
        for _ in 0..<4 where !importFrom.isHittable { app.swipeUp() }
        XCTAssertTrue(importFrom.isHittable)
        importFrom.tap()
        let title = switch source {
        case "ynab": "YNAB"
        case "copilot": "Copilot Money"
        default: "Rocket Money"
        }
        let sourceButton = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@", "workspace.importHistory.\(source)", title
        )).firstMatch
        XCTAssertTrue(sourceButton.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Monarch Money"].exists)
        sourceButton.tap()
    }

    private func classifyYNABDepositAsIncome(in app: XCUIApplication, allowScrolling: Bool = true) {
        let deposit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Studio Deposit")).firstMatch
        if allowScrolling {
            for _ in 0..<8 where !deposit.isHittable { app.swipeUp() }
        }
        XCTAssertTrue(deposit.isHittable)
        deposit.tap()
        let transactionType = app.buttons["ynabImport.transactionType"].firstMatch
        XCTAssertTrue(transactionType.waitForExistence(timeout: 5))
        transactionType.tap()
        app.buttons["Income"].firstMatch.tap()
        app.navigationBars["Studio Deposit"].buttons.firstMatch.tap()
    }

    private func revealYNABSummaryControl(_ control: XCUIElement, in app: XCUIApplication) {
        let summary = app.staticTexts["Import Summary"].firstMatch
        for _ in 0..<10 where !summary.isHittable { app.swipeDown() }
        for _ in 0..<4 where !control.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(control.isHittable)
    }

    private func assertYNABSummaryJump(_ row: String, heading: String, in app: XCUIApplication) {
        let button = app.buttons["ynabImport.summary.\(row)"].firstMatch
        revealYNABSummaryControl(button, in: app)
        button.tap()
        XCTAssertTrue(
            app.staticTexts[heading].firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 5),
            "Expected \(row) to scroll to \(heading)."
        )
    }

    private func assertNeedsAttention(in app: XCUIApplication) {
        let heading = app.staticTexts["Needs Attention"].firstMatch
        for _ in 0..<8 where !heading.isHittable { app.swipeUp() }
        XCTAssertTrue(heading.exists)
    }

    private func privacyStepTitle(in app: XCUIApplication, usesICloud: Bool) -> XCUIElement {
        if #available(iOS 26.0, macCatalyst 26.0, *) {
            return app.navigationBars["Privacy"].firstMatch
        }
        let title = usesICloud ? "Privacy, iCloud, and Notifications" : "Privacy and Notifications"
        return app.staticTexts[title].firstMatch
    }

    private func makeAppForUITesting(scenario: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTesting",
            "-uiTestingReset",
            "-uiTestingForceICloudAvailable",
            "-uiTestingUseLocalCloudStore",
            scenario
        ]
        return app
    }
}
