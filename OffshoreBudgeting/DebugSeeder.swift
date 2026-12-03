//
//  DebugSeeder.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/31/26.
//

import Foundation
import SwiftData

#if DEBUG
enum DebugSeeder {

    // MARK: - Run control

    @discardableResult
    static func runIfNeeded(container: ModelContainer, forceReset: Bool, beforeSave: () throws -> Void = {}) throws -> UUID {
        guard DebugScreenshotMode.isEnabled,
              container.configurations.count == 1,
              container.configurations.allSatisfy({ DebugScreenshotMode.owns($0) }) else {
            StartupDiagnostics.log("seed refused: container is not the isolated screenshot store")
            throw ScreenshotStartupError.invalidStore
        }
        StartupDiagnostics.log("seed requested forceReset=\(forceReset)")
        defer { StartupDiagnostics.logWorkspaceCount(container: container, stage: "after seed attempt") }
        StartupDiagnostics.logWorkspaceCount(container: container, stage: "before seed")

        let context = ModelContext(container)
        context.autosaveEnabled = false
        do {
            let useAppStoreRefresh = ProcessInfo.processInfo.arguments.contains("-appStoreRefresh")
            let workspaces = try context.fetch(FetchDescriptor<Workspace>())
            let restoreFullSeed = !useAppStoreRefresh && isOriginalAppStoreRefreshSeed(workspaces)
            let reset = forceReset || restoreFullSeed
            if reset {
                if restoreFullSeed {
                    StartupDiagnostics.log("seed restoring full screenshot data after the App Store refresh fixture")
                }
                StartupDiagnostics.log("seed resetting screenshot store records")
                try wipeAllData(context: context)
            }
            if reset || workspaces.isEmpty {
                if useAppStoreRefresh {
                    try seedAppStoreRefreshData(context: context)
                } else {
                    try seedSampleData(context: context)
                }
            } else {
                StartupDiagnostics.log("seed reusing existing screenshot workspace")
                try applyPinnedHomeOrderForExistingWorkspace(context: context)
                try refreshScreenshotSavingsForExistingWorkspace(context: context, now: Date())
            }
            try beforeSave()
            try context.save()
            let workspaceID = try ScreenshotStartupCoordinator.validate(container: container)
            StartupDiagnostics.log("seed save and validation succeeded workspaceID=\(workspaceID)")
            _ = ensureDebugImportSampleCSV(modelContext: context)
            _ = ensureDebugMonarchImportSampleCSV()
            _ = ensureDebugYNABImportSampleArchive()
            _ = ensureDebugCopilotImportSampleCSV()
            return workspaceID
        } catch {
            context.rollback()
            StartupDiagnostics.log("seed failed; rolled back pending changes error=\(String(reflecting: error)) details=\((error as NSError).userInfo)")
            throw error
        }
    }

    // MARK: - Debug Import CSV

    static var isScreenshotModeEnabledForDebugTools: Bool {
        DebugScreenshotMode.isEnabled
    }

    static func ensureDebugImportSampleCSV(container: ModelContainer) -> URL? {
        let context = ModelContext(container)
        return ensureDebugImportSampleCSV(modelContext: context)
    }

    static func ensureDebugImportSampleCSV(modelContext: ModelContext) -> URL? {
        guard isScreenshotModeEnabledForDebugTools else { return nil }

        return writeDebugImportCSV(makeMixedDebugImportCSV(modelContext: modelContext), fileName: debugImportCSVFileName)
    }

    static func ensureDebugMonarchImportSampleCSV() -> URL? {
        guard isScreenshotModeEnabledForDebugTools else { return nil }

        return writeDebugImportCSV(monarchImportSampleCSV, fileName: "Monarch Sample.csv")
    }

    static func ensureDebugCopilotImportSampleCSV() -> URL? {
        guard isScreenshotModeEnabledForDebugTools else { return nil }

        return writeDebugImportCSV(CopilotImportTestFixture.contents, fileName: CopilotImportTestFixture.fileName)
    }

    static func ensureDebugYNABImportSampleArchive() -> URL? {
        guard isScreenshotModeEnabledForDebugTools else { return nil }

        do {
            let url = try applicationSupportDirectory().appendingPathComponent(YNABImportTestFixture.fullExportFileName)
            try YNABImportTestFixture.fullExportArchive().write(to: url, options: .atomic)
            return url
        } catch {
            StartupDiagnostics.log("DebugSeeder failed to write the YNAB sample: \(error)")
            return nil
        }
    }

    private static func writeDebugImportCSV(_ csv: String, fileName: String) -> URL? {
        do {
            let appSupport = try applicationSupportDirectory()
            let fileURL = appSupport.appendingPathComponent(fileName)
            try csv.write(to: fileURL, atomically: true, encoding: .utf8)
            return fileURL
        } catch {
            StartupDiagnostics.log("DebugSeeder failed to write \(fileName): \(error)")
            return nil
        }
    }

    // MARK: - Home Pins

    private static func applyPinnedHomeOrderForExistingWorkspace(context: ModelContext) throws {
        let workspaces = try context.fetch(FetchDescriptor<Workspace>())
        guard let workspace = pickPinnedWorkspace(from: workspaces) else {
            throw ScreenshotStartupError.missingSampleData
        }
        let cards = try context.fetch(FetchDescriptor<Card>()).filter { $0.workspace?.id == workspace.id }
        guard let checkingCardID = cardID(named: "checking", in: cards),
              let appleCardID = cardID(named: "applecard", in: cards),
              let amexCardID = cardID(named: "amex", in: cards) else {
            throw ScreenshotStartupError.missingSampleData
        }
        applyPinnedHomeOrder(workspaceID: workspace.id, checkingCardID: checkingCardID, appleCardID: appleCardID, amexCardID: amexCardID)
        if (workspace.budgets ?? []).contains(where: { $0.name == appStorePaydayBudgetName }) {
            applyAppStoreHomeOrder(workspaceID: workspace.id)
        }
    }

    private static func refreshScreenshotSavingsForExistingWorkspace(context: ModelContext, now: Date) throws {
        let workspaces = try context.fetch(FetchDescriptor<Workspace>())
        guard let workspace = pickPinnedWorkspace(from: workspaces) else {
            throw ScreenshotStartupError.missingSampleData
        }
        // The fixed App Store story has its own ledger. Do not regenerate it
        // against the current calendar or add unrelated period-review fixtures.
        if (workspace.budgets ?? []).contains(where: { $0.name == appStorePaydayBudgetName }) { return }
        try seedScreenshotSavingsLedger(context: context, workspace: workspace, now: now)
    }

    private static func applyPinnedHomeOrder(
        workspaceID: UUID,
        checkingCardID: UUID,
        appleCardID: UUID,
        amexCardID: UUID
    ) {
        HomePinnedItemsStore(workspaceID: workspaceID).save([
            .widget(.income, .small),
            .widget(.categoryAvailability, .small),
            .widget(.spendTrends, .small),
            .card(checkingCardID, .small),
            .card(appleCardID, .small),
            .widget(.nextPlannedExpense, .small),
            .widget(.categorySpotlight, .small),
            .widget(.savingsOutlook, .small),
            .widget(.whatIf, .small),
            .card(amexCardID, .small)
        ])

        HomePinnedWidgetsStore(workspaceID: workspaceID).save([
            .income,
            .categoryAvailability,
            .spendTrends,
            .nextPlannedExpense,
            .categorySpotlight,
            .savingsOutlook,
            .whatIf
        ])

        HomePinnedCardsStore(workspaceID: workspaceID).save([
            checkingCardID,
            appleCardID,
            amexCardID
        ])
    }

    private static func pickPinnedWorkspace(from workspaces: [Workspace]) -> Workspace? {
        if let screenshotsWorkspace = workspaces.first(where: { $0.name.caseInsensitiveCompare("Personal") == .orderedSame }) {
            return screenshotsWorkspace
        }
        return workspaces.first
    }

    private static func cardID(named normalizedName: String, in cards: [Card]) -> UUID? {
        cards.first(where: { normalizedCardName($0.name) == normalizedName })?.id
    }

    private static func normalizedCardName(_ name: String) -> String {
        name.replacingOccurrences(of: " ", with: "").lowercased()
    }

    private static let debugImportCSVFileName: String = "DebugImportSample-Mixed.csv"

    private static let monarchImportSampleCSV = """
    Date,Merchant,Category,Account,Original Statement,Notes,Amount,Tags,Id
    2026-11-24,Harbor Market,Groceries,Apple Card,HARBOR MARKET,"Weekly groceries, including pantry staples",-67.82,,offshore-demo-purchase
    2026-11-25,Trail Outfitters,Shopping,Apple Card,TRAIL OUTFITTERS,Returned a jacket,18.75,Refund,offshore-demo-refund
    2026-11-25,Ferry Tickets,Travel,Travel Visa,FERRY TICKETS,Weekend trip,-24.00,,offshore-demo-travel
    2026-11-26,Acme Studio,Paycheck,Checking,ACME STUDIO PAYROLL,,1500.00,,offshore-demo-payroll
    2026-11-27,ACH Credit,,Checking,ACH CREDIT,Confirm whether this was a refund or income,45.00,,offshore-demo-inflow
    2026-11-27,Mobile Transfer,,Checking,MOBILE TRANSFER,Check what this transfer was for,-30.00,,offshore-demo-transfer-review
    2026-11-27,Card Payment,Credit Card Payment,Checking,CARD PAYMENT,Checking side of card payment,-49.07,,offshore-demo-payment-out
    2026-11-27,Card Payment,Credit Card Payment,Apple Card,CARD PAYMENT,Card side of card payment,49.07,,offshore-demo-payment-in
    """ + "\n"

    private static func applicationSupportDirectory() throws -> URL {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw CocoaError(.fileNoSuchFile)
        }
        try FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        return appSupport
    }

    private static func makeMixedDebugImportCSV(modelContext: ModelContext) -> String {
        let workspace = workspaceForDebugCSV(context: modelContext)
        if (workspace?.budgets ?? []).contains(where: { $0.name == "November 27 Payday" }) {
            return """
            Transaction Date,Posted Date,Description,Merchant,Category,Type,Amount
            11/26/2026,11/26/2026,Trader Joe's,Trader Joe's,Groceries,Purchase,-64.82
            11/26/2026,11/26/2026,Target,Target,Shopping,Purchase,-32.48
            11/26/2026,11/26/2026,Coffee Shop,Coffee Shop,Dining,Purchase,-6.50
            11/26/2026,11/26/2026,Metro,Metro,Transportation,Purchase,-25.00
            11/26/2026,11/26/2026,Internet,Internet,Utilities,Purchase,-80.00
            11/26/2026,11/26/2026,Pharmacy,Pharmacy,Health,Purchase,-18.75
            """ + "\n"
        }
        let duplicateExpense = firstDuplicateExpenseSeed(for: workspace)
        let duplicateIncome = firstDuplicateIncomeSeed(for: workspace)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "M/d/yyyy"

        let now = Date()
        let today = formatter.string(from: now)
        let fallbackDuplicateDate = formatter.string(from: Calendar.current.date(byAdding: .day, value: -2, to: now) ?? now)

        let duplicateExpenseDate = duplicateExpense.map { formatter.string(from: $0.date) } ?? fallbackDuplicateDate
        let duplicateIncomeDate = duplicateIncome.map { formatter.string(from: $0.date) } ?? today

        let duplicateExpenseMerchant = duplicateExpense?.merchant ?? "Trader Joe's"
        let duplicateExpenseCategory = duplicateExpense?.category ?? "Groceries"
        let duplicateExpenseAmount = csvAmountText(value: -(duplicateExpense?.amount ?? 124.65))

        let duplicateIncomeMerchant = duplicateIncome?.source ?? "Paycheck"
        let duplicateIncomeAmount = csvAmountText(value: duplicateIncome?.amount ?? 1492.37)

        let header = "Transaction Date,Posted Date,Description,Merchant,Category,Type,Amount"
        let rows: [String] = [
            csvRow(
                transactionDate: today,
                postedDate: today,
                description: "Weekly Groceries",
                merchant: "Trader Joe's",
                category: "Groceries",
                type: "Purchase",
                amount: "-96.40"
            ),
            csvRow(
                transactionDate: today,
                postedDate: today,
                description: "Employer Deposit",
                merchant: "Paycheck",
                category: "Income",
                type: "Income",
                amount: "1502.18"
            ),
            csvRow(
                transactionDate: duplicateExpenseDate,
                postedDate: duplicateExpenseDate,
                description: "\(duplicateExpenseMerchant) duplicate check",
                merchant: duplicateExpenseMerchant,
                category: duplicateExpenseCategory,
                type: "Purchase",
                amount: duplicateExpenseAmount
            ),
            csvRow(
                transactionDate: duplicateIncomeDate,
                postedDate: duplicateIncomeDate,
                description: "\(duplicateIncomeMerchant) duplicate check",
                merchant: duplicateIncomeMerchant,
                category: "Income",
                type: "Income",
                amount: duplicateIncomeAmount
            ),
            csvRow(
                transactionDate: "1/1/2026",
                postedDate: "1/1/2026",
                description: "Uncategorized mystery transaction",
                merchant: "",
                category: "",
                type: "Purchase",
                amount: ""
            )
        ]

        return ([header] + rows).joined(separator: "\n") + "\n"
    }

    private static func workspaceForDebugCSV(context: ModelContext) -> Workspace? {
        do {
            let workspaces = try context.fetch(FetchDescriptor<Workspace>())
            return pickPinnedWorkspace(from: workspaces)
        } catch {
            return nil
        }
    }

    private static func firstDuplicateExpenseSeed(for workspace: Workspace?) -> (date: Date, merchant: String, amount: Double, category: String)? {
        guard let workspace else { return nil }
        guard let expense = (workspace.variableExpenses ?? []).first(where: { $0.amount > 0 }) else { return nil }

        return (
            date: expense.transactionDate,
            merchant: expense.descriptionText,
            amount: expense.amount,
            category: expense.category?.name ?? "Groceries"
        )
    }

    private static func firstDuplicateIncomeSeed(for workspace: Workspace?) -> (date: Date, source: String, amount: Double)? {
        guard let workspace else { return nil }
        guard let income = (workspace.incomes ?? []).first(where: { !$0.isPlanned && $0.amount > 0 }) else { return nil }

        return (
            date: income.date,
            source: income.source,
            amount: income.amount
        )
    }

    private static func csvAmountText(value: Double) -> String {
        String(format: "%.2f", value)
    }

    private static func csvRow(
        transactionDate: String,
        postedDate: String,
        description: String,
        merchant: String,
        category: String,
        type: String,
        amount: String
    ) -> String {
        [
            csvField(transactionDate),
            csvField(postedDate),
            csvField(description),
            csvField(merchant),
            csvField(category),
            csvField(type),
            csvField(amount)
        ].joined(separator: ",")
    }

    private static func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }

    // MARK: - Wipe

    private static func wipeAllData(context: ModelContext) throws {
        SpendingSessionStore.end()

        try deleteAll(Income.self, context: context)
        try deleteAll(IncomeSeries.self, context: context)

        try deleteAll(ExpenseAllocation.self, context: context)
        try deleteAll(AllocationSettlement.self, context: context)
        try deleteAll(AllocationAccount.self, context: context)
        try deleteAll(SavingsLedgerEntry.self, context: context)
        try deleteAll(SavingsAccount.self, context: context)

        try deleteAll(VariableExpense.self, context: context)
        try deleteAll(PlannedExpense.self, context: context)

        try deleteAll(BudgetCategoryLimit.self, context: context)
        try deleteAll(BudgetPresetLink.self, context: context)
        try deleteAll(BudgetCardLink.self, context: context)

        try deleteAll(Preset.self, context: context)
        try deleteAll(Category.self, context: context)
        try deleteAll(Card.self, context: context)
        try deleteAll(Budget.self, context: context)

        try deleteAll(ImportMerchantRule.self, context: context)
        try deleteAll(AssistantAliasRule.self, context: context)
        try deleteAll(MarinaChatSession.self, context: context)
        try deleteAll(Workspace.self, context: context)
    }

    private static func deleteAll<T: PersistentModel>(_ type: T.Type, context: ModelContext) throws {
        let items = try context.fetch(FetchDescriptor<T>())
        for item in items {
            context.delete(item)
        }
    }

    // MARK: - Seed Data

    private static func seedSampleData(context: ModelContext) throws {
        let cal = Calendar.current
        let now = Date()
        // Workspace
        let workspace = Workspace(name: "Personal", hexColor: "#3B82F6")
        context.insert(workspace)

        // Categories
        let catHousing = Category(name: "Housing", hexColor: "#6366F1", workspace: workspace)
        let catUtilities = Category(name: "Utilities", hexColor: "#14B8A6", workspace: workspace)
        let catGroceries = Category(name: "Groceries", hexColor: "#22C55E", workspace: workspace)
        let catDining = Category(name: "Dining", hexColor: "#F97316", workspace: workspace)
        let catServices = Category(name: "Services", hexColor: "#A855F7", workspace: workspace)
        let catTransport = Category(name: "Transport", hexColor: "#0EA5E9", workspace: workspace)
        let catEntertainment = Category(name: "Entertainment", hexColor: "#E11D48", workspace: workspace)
        let catShopping = Category(name: "Shopping", hexColor: "#F59E0B", workspace: workspace)
        let catHealth = Category(name: "Health", hexColor: "#10B981", workspace: workspace)

        let categories: [Category] = [
            catHousing, catUtilities, catGroceries, catDining, catServices,
            catTransport, catEntertainment, catShopping, catHealth
        ]
        categories.forEach { context.insert($0) }

        // Cards
        let cardChecking = Card(name: "Checking", theme: "sunset", effect: "plastic", workspace: workspace)
        let cardVisa = Card(name: "Apple Card", theme: "periwinkle", effect: "glass", workspace: workspace)
        let cardAmex = Card(name: "AmEx", theme: "aster", effect: "holographic", workspace: workspace)
        [cardChecking, cardVisa, cardAmex].forEach { context.insert($0) }

        applyPinnedHomeOrder(
            workspaceID: workspace.id,
            checkingCardID: cardChecking.id,
            appleCardID: cardVisa.id,
            amexCardID: cardAmex.id
        )

        // Presets
        let presetRent = Preset(title: "Rent", plannedAmount: 1500, workspace: workspace)
        let presetInternet = Preset(title: "Internet", plannedAmount: 80, workspace: workspace)
        let presetGym = Preset(title: "Gym", plannedAmount: 45, workspace: workspace)
        let presetInsurance = Preset(title: "Insurance", plannedAmount: 120, workspace: workspace)
        let presetStreaming = Preset(title: "Streaming", plannedAmount: 25, workspace: workspace)

        let presets: [Preset] = [presetRent, presetInternet, presetGym, presetInsurance, presetStreaming]
        presets.forEach { context.insert($0) }

        presetRent.defaultCard = cardChecking
        presetRent.defaultCategory = catHousing
        presetInternet.defaultCard = cardChecking
        presetInternet.defaultCategory = catUtilities
        presetGym.defaultCard = cardVisa
        presetGym.defaultCategory = catHealth
        presetInsurance.defaultCard = cardChecking
        presetInsurance.defaultCategory = catHealth
        presetStreaming.defaultCard = cardVisa
        presetStreaming.defaultCategory = catEntertainment

        // Budgets
        let currentMonthStart = startOfMonth(containing: now, calendar: cal)
        let currentMonthEnd = endOfMonth(containing: now, calendar: cal)

        let currentBudget = Budget(
            name: BudgetNameSuggestion.suggestedName(start: currentMonthStart, end: currentMonthEnd, calendar: cal),
            startDate: currentMonthStart,
            endDate: currentMonthEnd,
            workspace: workspace
        )
        context.insert(currentBudget)

        let pastMonth1Date = cal.date(byAdding: .month, value: -1, to: now) ?? now
        let pastMonth2Date = cal.date(byAdding: .month, value: -2, to: now) ?? now

        let pastBudget1 = makeMonthlyBudget(containing: pastMonth1Date, workspace: workspace, calendar: cal)
        let pastBudget2 = makeMonthlyBudget(containing: pastMonth2Date, workspace: workspace, calendar: cal)

        context.insert(pastBudget1)
        context.insert(pastBudget2)

        let prevYearDate = cal.date(byAdding: .year, value: -1, to: now) ?? now
        let prevYearStart = startOfYear(containing: prevYearDate, calendar: cal)
        let prevYearEnd = endOfYear(containing: prevYearDate, calendar: cal)

        let yearlyBudget = Budget(
            name: BudgetNameSuggestion.suggestedName(start: prevYearStart, end: prevYearEnd, calendar: cal),
            startDate: prevYearStart,
            endDate: prevYearEnd,
            workspace: workspace
        )
        context.insert(yearlyBudget)

        let nextMonthDate = cal.date(byAdding: .month, value: 1, to: now) ?? now
        let futureMonthlyBudget = makeMonthlyBudget(containing: nextMonthDate, workspace: workspace, calendar: cal)
        context.insert(futureMonthlyBudget)

        let nextQuarterStart = startOfNextQuarter(after: now, calendar: cal)
        let nextQuarterEnd = cal.date(byAdding: DateComponents(month: 3, day: -1), to: nextQuarterStart) ?? nextQuarterStart

        let futureQuarterlyBudget = Budget(
            name: BudgetNameSuggestion.suggestedName(start: nextQuarterStart, end: nextQuarterEnd, calendar: cal),
            startDate: nextQuarterStart,
            endDate: nextQuarterEnd,
            workspace: workspace
        )
        context.insert(futureQuarterlyBudget)

        let allBudgets: [Budget] = [
            currentBudget, pastBudget1, pastBudget2, yearlyBudget, futureMonthlyBudget, futureQuarterlyBudget
        ]

        // Link cards to all budgets
        for budget in allBudgets {
            context.insert(BudgetCardLink(budget: budget, card: cardChecking))
            context.insert(BudgetCardLink(budget: budget, card: cardVisa))
            context.insert(BudgetCardLink(budget: budget, card: cardAmex))
        }

        // Assign presets to monthly + quarterly (skip yearly)
        let presetBudgets: [Budget] = [currentBudget, pastBudget1, pastBudget2, futureMonthlyBudget, futureQuarterlyBudget]
        for budget in presetBudgets {
            context.insert(BudgetPresetLink(budget: budget, preset: presetRent))
            context.insert(BudgetPresetLink(budget: budget, preset: presetInternet))
            context.insert(BudgetPresetLink(budget: budget, preset: presetGym))
            context.insert(BudgetPresetLink(budget: budget, preset: presetInsurance))
            context.insert(BudgetPresetLink(budget: budget, preset: presetStreaming))
        }

        // Category limits (Double literals)
        applyCategoryLimits(
            context: context,
            budget: currentBudget,
            limits: [
                (catGroceries, 520.0),
                (catDining, 320.0),
                (catServices, 260.0),
                (catTransport, 220.0),
                (catEntertainment, 180.0),
                (catShopping, 260.0),
                (catHealth, 220.0),
                (catUtilities, 220.0)
            ]
        )

        applyCategoryLimits(
            context: context,
            budget: futureMonthlyBudget,
            limits: [
                (catGroceries, 540.0),
                (catDining, 330.0),
                (catServices, 260.0),
                (catTransport, 220.0),
                (catEntertainment, 180.0),
                (catShopping, 260.0),
                (catHealth, 220.0),
                (catUtilities, 220.0)
            ]
        )

        // Planned expenses per budget
        seedMonthlyPlannedExpenses(
            context: context,
            budget: pastBudget2,
            monthStart: pastBudget2.startDate,
            workspace: workspace,
            cardChecking: cardChecking,
            cardVisa: cardVisa,
            presets: (presetRent, presetInternet, presetGym, presetInsurance, presetStreaming),
            categories: (catHousing, catUtilities, catHealth, catEntertainment),
            actualsMatchPlanned: true
        )

        seedMonthlyPlannedExpenses(
            context: context,
            budget: pastBudget1,
            monthStart: pastBudget1.startDate,
            workspace: workspace,
            cardChecking: cardChecking,
            cardVisa: cardVisa,
            presets: (presetRent, presetInternet, presetGym, presetInsurance, presetStreaming),
            categories: (catHousing, catUtilities, catHealth, catEntertainment),
            actualsMatchPlanned: true
        )

        // Current month: a couple planned items not paid yet
        seedMonthlyPlannedExpenses(
            context: context,
            budget: currentBudget,
            monthStart: currentBudget.startDate,
            workspace: workspace,
            cardChecking: cardChecking,
            cardVisa: cardVisa,
            presets: (presetRent, presetInternet, presetGym, presetInsurance, presetStreaming),
            categories: (catHousing, catUtilities, catHealth, catEntertainment),
            actualsMatchPlanned: false
        )

        // Future month: planned only
        seedMonthlyPlannedExpensesFuture(
            context: context,
            budget: futureMonthlyBudget,
            monthStart: futureMonthlyBudget.startDate,
            workspace: workspace,
            cardChecking: cardChecking,
            cardVisa: cardVisa,
            presets: (presetRent, presetInternet, presetGym, presetInsurance, presetStreaming),
            categories: (catHousing, catUtilities, catHealth, catEntertainment)
        )

        // Quarterly: planned only for each month
        seedQuarterlyPlannedExpensesFuture(
            context: context,
            budget: futureQuarterlyBudget,
            quarterStart: futureQuarterlyBudget.startDate,
            workspace: workspace,
            cardChecking: cardChecking,
            cardVisa: cardVisa,
            presets: (presetRent, presetInternet, presetGym, presetInsurance, presetStreaming),
            categories: (catHousing, catUtilities, catHealth, catEntertainment),
            calendar: cal
        )

        // Variable expenses across ranges
        let variableRanges: [(start: Date, end: Date)] = [
            (pastBudget2.startDate, pastBudget2.endDate),
            (pastBudget1.startDate, pastBudget1.endDate),
            (currentBudget.startDate, currentBudget.endDate),
            (futureMonthlyBudget.startDate, futureMonthlyBudget.endDate),
            (futureQuarterlyBudget.startDate, futureQuarterlyBudget.endDate)
        ]

        for range in variableRanges {
            seedVariableExpenses(
                context: context,
                workspace: workspace,
                rangeStart: range.start,
                rangeEnd: range.end,
                cardChecking: cardChecking,
                cardVisa: cardVisa,
                cardAmex: cardAmex,
                categories: (catGroceries, catDining, catServices, catTransport, catEntertainment, catShopping, catHealth, catUtilities),
                calendar: cal
            )
        }

        // Yearly budget: enough to make charts interesting
        seedYearlyIncomeAndSpending(
            context: context,
            workspace: workspace,
            yearStart: yearlyBudget.startDate,
            yearEnd: yearlyBudget.endDate,
            cardChecking: cardChecking,
            cardVisa: cardVisa,
            categories: (catGroceries, catDining, catServices, catTransport, catEntertainment, catShopping, catHealth, catUtilities),
            calendar: cal
        )

        // Income for visible range (realistic planned vs actual with cents)
        seedIncomeForRange(
            context: context,
            workspace: workspace,
            rangeStart: pastBudget2.startDate,
            rangeEnd: futureQuarterlyBudget.endDate,
            cardChecking: cardChecking,
            calendar: cal
        )

        seedSharedBalances(
            context: context,
            workspace: workspace,
            cardChecking: cardChecking,
            cardVisa: cardVisa,
            categories: (
                groceries: catGroceries,
                dining: catDining,
                transport: catTransport,
                entertainment: catEntertainment
            ),
            calendar: cal
        )

        try seedScreenshotSavingsLedger(context: context, workspace: workspace, now: now)
        seedExcursionModeActive(now: now)
    }

    // MARK: - Approved November 2026 App Store story

    private static let appStorePaydayBudgetName = "November 27 Payday"
    private static let appStoreHistoryBudgetName = "November at a Glance"

    // Automatic replacement is limited to the original two-budget demo workspace.
    private static func isOriginalAppStoreRefreshSeed(_ workspaces: [Workspace]) -> Bool {
        guard workspaces.count == 1, let workspace = workspaces.first,
              workspace.name == "Personal", let budgets = workspace.budgets, budgets.count == 2 else {
            return false
        }
        return Set(budgets.map(\.name)) == [appStorePaydayBudgetName, appStoreHistoryBudgetName]
    }

    /// Called only inside the isolated screenshot-store setup (or in-memory tests).
    /// Historical dashboard activity ends before the cross-month payday budget.
    static func seedAppStoreRefreshData(context: ModelContext) throws {
        let cal = Calendar.current
        func date(_ month: Int, _ day: Int) -> Date {
            safeDate(year: 2026, month: month, day: day, calendar: cal)
        }
        let workspace = Workspace(name: "Personal", hexColor: "#3B82F6")
        context.insert(workspace)
        let housing = Category(name: "Housing", hexColor: "#6366F1", workspace: workspace)
        let groceries = Category(name: "Groceries", hexColor: "#22C55E", workspace: workspace)
        let dining = Category(name: "Dining", hexColor: "#F97316", workspace: workspace)
        let shopping = Category(name: "Shopping", hexColor: "#F59E0B", workspace: workspace)
        let transport = Category(name: "Transportation", hexColor: "#0EA5E9", workspace: workspace)
        let utilities = Category(name: "Utilities", hexColor: "#14B8A6", workspace: workspace)
        let health = Category(name: "Health", hexColor: "#10B981", workspace: workspace)
        let entertainment = Category(name: "Entertainment", hexColor: "#E11D48", workspace: workspace)
        [housing, groceries, dining, shopping, transport, utilities, health, entertainment].forEach { context.insert($0) }
        let checking = Card(name: "Checking", theme: "sunset", effect: "plastic", workspace: workspace)
        let apple = Card(name: "Apple Card", theme: "periwinkle", effect: "glass", workspace: workspace)
        // Retain the existing screenshot session's required compatibility card.
        let amex = Card(name: "AmEx", theme: "aster", effect: "holographic", workspace: workspace)
        [checking, apple, amex].forEach { context.insert($0) }

        let payday = Budget(name: appStorePaydayBudgetName, startDate: date(11, 27), endDate: date(12, 10), workspace: workspace)
        let history = Budget(name: appStoreHistoryBudgetName, startDate: date(11, 1), endDate: date(11, 26), workspace: workspace)
        for budget in [payday, history] {
            context.insert(budget)
            context.insert(BudgetCardLink(budget: budget, card: checking))
            context.insert(BudgetCardLink(budget: budget, card: apple))
        }
        context.insert(Income(source: "Paycheck", amount: 3500, date: date(11, 27), isPlanned: true, workspace: workspace, card: checking))
        let upcoming: [(String, Double, Int, Int, Category, Card)] = [
            ("Groceries", 320, 11, 28, groceries, apple),
            ("Rent", 1000, 12, 1, housing, checking),
            ("Car Insurance", 135, 12, 3, transport, checking),
            ("Phone", 65, 12, 5, utilities, checking),
            ("Internet", 80, 12, 7, utilities, checking),
            ("Gym", 45, 12, 8, health, apple),
            ("Streaming", 15, 12, 9, entertainment, apple)
        ]
        for (title, amount, month, day, category, card) in upcoming {
            let preset = Preset(title: title, plannedAmount: amount, workspace: workspace)
            preset.defaultCard = card
            preset.defaultCategory = category
            context.insert(preset)
            context.insert(BudgetPresetLink(budget: payday, preset: preset))
            context.insert(PlannedExpense(title: title, plannedAmount: amount, expenseDate: date(month, day), workspace: workspace, card: card, category: category, sourcePresetID: preset.id, sourceBudgetID: payday.id))
        }
        applyCategoryLimits(context: context, budget: payday, limits: [
            (groceries, 400), (dining, 150), (shopping, 200), (transport, 200),
            (utilities, 160), (health, 100), (entertainment, 80)
        ])

        for day in [1, 15] {
            for planned in [true, false] {
                context.insert(Income(source: "Paycheck", amount: 2500, date: date(11, day), isPlanned: planned, workspace: workspace, card: checking))
            }
        }
        context.insert(PlannedExpense(title: "Rent", plannedAmount: 1000, actualAmount: 1000, expenseDate: date(11, 1), workspace: workspace, card: checking, category: housing, sourceBudgetID: history.id))
        for (title, amount, day, category) in [
            ("Phone", 65.0, 5, utilities), ("Internet", 80.0, 7, utilities),
            ("Gym", 45.0, 8, health), ("Streaming", 15.0, 9, entertainment)
        ] {
            context.insert(PlannedExpense(title: title, plannedAmount: amount, actualAmount: amount, expenseDate: date(11, day), workspace: workspace, card: checking, category: category, sourceBudgetID: history.id))
        }
        let transactions: [(String, Double, Int, Category)] = [
            ("Trader Joe's", 58.24, 3, groceries), ("Coffee Shop", 6.50, 5, dining),
            ("Target", 32.48, 8, shopping), ("Metro", 25, 10, transport),
            ("Trader Joe's", 72.18, 12, groceries), ("Lunch", 18.75, 16, dining),
            ("Target", 24.99, 19, shopping), ("Coffee Shop", 6.50, 22, dining),
            ("Trader Joe's", 48.36, 24, groceries),
            ("Costco", 115.32, 6, groceries), ("Whole Foods", 162.48, 14, groceries),
            ("Trader Joe's", 98.15, 21, groceries),
            ("Dinner", 44.80, 4, dining), ("Weekend Brunch", 62.40, 11, dining),
            ("Takeout", 38.25, 18, dining), ("Dinner with Friends", 56.75, 23, dining),
            ("Target", 124.60, 7, shopping), ("Home Supplies", 84.95, 13, shopping),
            ("Bookstore", 49.50, 20, shopping),
            ("Gas", 72.30, 2, transport), ("Metro", 42, 15, transport),
            ("Parking", 35, 25, transport),
            ("Pharmacy", 28.40, 10, health), ("Health Supplies", 19.75, 17, health),
            ("Movie Night", 24, 12, entertainment), ("Music", 16, 22, entertainment)
        ]
        for (merchant, amount, day, category) in transactions {
            context.insert(VariableExpense(descriptionText: merchant, amount: amount, transactionDate: date(11, day), workspace: workspace, card: apple, category: category))
        }
        applyCategoryLimits(context: context, budget: history, limits: [
            (groceries, 1000), (dining, 350), (shopping, 400), (transport, 400),
            (utilities, 350), (health, 180), (entertainment, 120)
        ])
        let savings = SavingsAccountService.ensureSavingsAccount(for: workspace, modelContext: context)
        context.insert(SavingsLedgerEntry(date: date(10, 31), amount: 2400, note: "Savings carried forward", kindRaw: SavingsLedgerEntryKind.manualAdjustment.rawValue, workspace: workspace, account: savings))
        savings.didBackfillHistory = true
        savings.autoCaptureThroughDate = date(10, 31)
        SavingsAccountService.recalculateAccountTotal(savings)
        applyPinnedHomeOrder(workspaceID: workspace.id, checkingCardID: checking.id, appleCardID: apple.id, amexCardID: amex.id)
        applyAppStoreHomeOrder(workspaceID: workspace.id)
    }

    private static func applyAppStoreHomeOrder(workspaceID: UUID) {
        HomePinnedItemsStore(workspaceID: workspaceID).save([
            .widget(.income, .small), .widget(.nextPlannedExpense, .small),
            .widget(.categoryAvailability, .small), .widget(.savingsOutlook, .small),
            .widget(.spendTrends, .wide), .widget(.categorySpotlight, .wide)
        ])
    }

    // MARK: - Budgets helpers

    private static func makeMonthlyBudget(containing date: Date, workspace: Workspace, calendar: Calendar) -> Budget {
        let start = startOfMonth(containing: date, calendar: calendar)
        let end = endOfMonth(containing: date, calendar: calendar)
        return Budget(
            name: BudgetNameSuggestion.suggestedName(start: start, end: end, calendar: calendar),
            startDate: start,
            endDate: end,
            workspace: workspace
        )
    }

    // MARK: - Date helpers

    private static func startOfMonth(containing date: Date, calendar: Calendar) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    private static func endOfMonth(containing date: Date, calendar: Calendar) -> Date {
        let start = startOfMonth(containing: date, calendar: calendar)
        return calendar.date(byAdding: DateComponents(month: 1, day: -1), to: start) ?? start
    }

    private static func startOfYear(containing date: Date, calendar: Calendar) -> Date {
        let year = calendar.component(.year, from: date)
        return calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? date
    }

    private static func endOfYear(containing date: Date, calendar: Calendar) -> Date {
        let start = startOfYear(containing: date, calendar: calendar)
        return calendar.date(byAdding: DateComponents(year: 1, day: -1), to: start) ?? start
    }

    private static func startOfNextQuarter(after date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        let year = comps.year ?? calendar.component(.year, from: date)
        let month = comps.month ?? calendar.component(.month, from: date)

        let currentQuarterStartMonth: Int
        switch month {
        case 1...3: currentQuarterStartMonth = 1
        case 4...6: currentQuarterStartMonth = 4
        case 7...9: currentQuarterStartMonth = 7
        default: currentQuarterStartMonth = 10
        }

        let nextQuarterStartMonth = currentQuarterStartMonth + 3
        if nextQuarterStartMonth <= 12 {
            return calendar.date(from: DateComponents(year: year, month: nextQuarterStartMonth, day: 1)) ?? date
        } else {
            return calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? date
        }
    }

    private static func safeDate(year: Int, month: Int, day: Int, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }

    // MARK: - Limits

    private static func applyCategoryLimits(
        context: ModelContext,
        budget: Budget,
        limits: [(Category, Double)]
    ) {
        for (category, max) in limits {
            context.insert(BudgetCategoryLimit(minAmount: nil, maxAmount: max, budget: budget, category: category))
        }
    }

    // MARK: - Planned expenses (monthly)

    private static func seedMonthlyPlannedExpenses(
        context: ModelContext,
        budget: Budget,
        monthStart: Date,
        workspace: Workspace,
        cardChecking: Card,
        cardVisa: Card,
        presets: (rent: Preset, internet: Preset, gym: Preset, insurance: Preset, streaming: Preset),
        categories: (housing: Category, utilities: Category, health: Category, entertainment: Category),
        actualsMatchPlanned: Bool
    ) {
        let cal = Calendar.current

        func addPlanned(title: String, planned: Double, actual: Double, day: Int, category: Category, card: Card, presetID: UUID?) {
            let date = cal.date(byAdding: .day, value: max(0, day - 1), to: monthStart) ?? monthStart
            context.insert(PlannedExpense(
                title: title,
                plannedAmount: planned,
                actualAmount: actual,
                expenseDate: date,
                workspace: workspace,
                card: card,
                category: category,
                sourcePresetID: presetID,
                sourceBudgetID: budget.id
            ))
        }

        addPlanned(title: "Rent", planned: 1500, actual: 1500, day: 1, category: categories.housing, card: cardChecking, presetID: presets.rent.id)
        addPlanned(title: "Internet", planned: 80, actual: 80, day: 3, category: categories.utilities, card: cardChecking, presetID: presets.internet.id)

        let electricActual = actualsMatchPlanned ? 128 : 128
        addPlanned(title: "Electric", planned: 130, actual: Double(electricActual), day: 6, category: categories.utilities, card: cardChecking, presetID: nil)

        let waterActual = actualsMatchPlanned ? 55 : 55
        addPlanned(title: "Water", planned: 55, actual: Double(waterActual), day: 8, category: categories.utilities, card: cardChecking, presetID: nil)

        let carPaymentActual = actualsMatchPlanned ? 345 : 345
        addPlanned(title: "Car Payment", planned: 345, actual: Double(carPaymentActual), day: 10, category: categories.health, card: cardChecking, presetID: nil)

        let gymActual = actualsMatchPlanned ? 45 : 0
        addPlanned(title: "Gym", planned: 45, actual: Double(gymActual), day: 12, category: categories.health, card: cardVisa, presetID: presets.gym.id)

        let insuranceActual = actualsMatchPlanned ? 132 : 132
        addPlanned(title: "Insurance", planned: 132, actual: Double(insuranceActual), day: 15, category: categories.health, card: cardChecking, presetID: presets.insurance.id)

        let streamingActual = actualsMatchPlanned ? 25 : 0
        addPlanned(title: "Streaming", planned: 25, actual: Double(streamingActual), day: 19, category: categories.entertainment, card: cardVisa, presetID: presets.streaming.id)

        let loanActual = actualsMatchPlanned ? 210 : 210
        addPlanned(title: "Student Loan", planned: 210, actual: Double(loanActual), day: 22, category: categories.health, card: cardChecking, presetID: nil)

        let phoneActual = actualsMatchPlanned ? 78 : 78
        addPlanned(title: "Phone", planned: 78, actual: Double(phoneActual), day: 24, category: categories.utilities, card: cardChecking, presetID: nil)
    }

    private static func seedMonthlyPlannedExpensesFuture(
        context: ModelContext,
        budget: Budget,
        monthStart: Date,
        workspace: Workspace,
        cardChecking: Card,
        cardVisa: Card,
        presets: (rent: Preset, internet: Preset, gym: Preset, insurance: Preset, streaming: Preset),
        categories: (housing: Category, utilities: Category, health: Category, entertainment: Category)
    ) {
        let cal = Calendar.current

        func addPlanned(title: String, planned: Double, day: Int, category: Category, card: Card, presetID: UUID?) {
            let date = cal.date(byAdding: .day, value: max(0, day - 1), to: monthStart) ?? monthStart
            context.insert(PlannedExpense(
                title: title,
                plannedAmount: planned,
                actualAmount: 0,
                expenseDate: date,
                workspace: workspace,
                card: card,
                category: category,
                sourcePresetID: presetID,
                sourceBudgetID: budget.id
            ))
        }

        addPlanned(title: "Rent", planned: 1500, day: 1, category: categories.housing, card: cardChecking, presetID: presets.rent.id)
        addPlanned(title: "Internet", planned: 80, day: 3, category: categories.utilities, card: cardChecking, presetID: presets.internet.id)

        addPlanned(title: "Electric", planned: 130, day: 6, category: categories.utilities, card: cardChecking, presetID: nil)
        addPlanned(title: "Water", planned: 55, day: 8, category: categories.utilities, card: cardChecking, presetID: nil)
        addPlanned(title: "Car Payment", planned: 345, day: 10, category: categories.health, card: cardChecking, presetID: nil)

        addPlanned(title: "Gym", planned: 45, day: 12, category: categories.health, card: cardVisa, presetID: presets.gym.id)
        addPlanned(title: "Insurance", planned: 132, day: 15, category: categories.health, card: cardChecking, presetID: presets.insurance.id)
        addPlanned(title: "Streaming", planned: 25, day: 19, category: categories.entertainment, card: cardVisa, presetID: presets.streaming.id)

        addPlanned(title: "Student Loan", planned: 210, day: 22, category: categories.health, card: cardChecking, presetID: nil)
        addPlanned(title: "Phone", planned: 78, day: 24, category: categories.utilities, card: cardChecking, presetID: nil)
    }

    private static func seedQuarterlyPlannedExpensesFuture(
        context: ModelContext,
        budget: Budget,
        quarterStart: Date,
        workspace: Workspace,
        cardChecking: Card,
        cardVisa: Card,
        presets: (rent: Preset, internet: Preset, gym: Preset, insurance: Preset, streaming: Preset),
        categories: (housing: Category, utilities: Category, health: Category, entertainment: Category),
        calendar: Calendar
    ) {
        for monthOffset in 0..<3 {
            let monthDate = calendar.date(byAdding: .month, value: monthOffset, to: quarterStart) ?? quarterStart
            let monthStart = startOfMonth(containing: monthDate, calendar: calendar)

            seedMonthlyPlannedExpensesFuture(
                context: context,
                budget: budget,
                monthStart: monthStart,
                workspace: workspace,
                cardChecking: cardChecking,
                cardVisa: cardVisa,
                presets: presets,
                categories: categories
            )
        }
    }

    // MARK: - Variable expenses

    private static func seedVariableExpenses(
        context: ModelContext,
        workspace: Workspace,
        rangeStart: Date,
        rangeEnd: Date,
        cardChecking: Card,
        cardVisa: Card,
        cardAmex: Card,
        categories: (groceries: Category, dining: Category, services: Category, transport: Category, entertainment: Category, shopping: Category, health: Category, utilities: Category),
        calendar: Calendar
    ) {
        let days = max(1, calendar.dateComponents([.day], from: rangeStart, to: rangeEnd).day ?? 28)
        let month = calendar.component(.month, from: rangeStart)

        func day(_ d: Int) -> Date {
            let clamped = min(max(1, d), days)
            return calendar.date(byAdding: .day, value: clamped - 1, to: rangeStart) ?? rangeStart
        }

        func add(_ desc: String, _ amount: Double, _ date: Date, _ card: Card, _ category: Category) {
            context.insert(VariableExpense(
                descriptionText: desc,
                amount: amount,
                transactionDate: date,
                workspace: workspace,
                card: card,
                category: category
            ))
        }

        // Groceries (5)
        add("Trader Joe's", 124.65, day(3), cardVisa, categories.groceries)
        add("Safeway", 92.40, day(8), cardVisa, categories.groceries)
        add("Costco", 214.90, day(14), cardAmex, categories.groceries)
        add("Grocery Run", 89.15, day(20), cardVisa, categories.groceries)
        add("Quick Groceries", 34.22, day(26), cardVisa, categories.groceries)

        // Dining (5)
        add("Coffee", 9.85, day(4), cardVisa, categories.dining)
        add("Lunch", 22.60, day(7), cardVisa, categories.dining)
        add("Dinner", 58.40, day(11), cardAmex, categories.dining)
        add("Takeout", 31.20, day(18), cardVisa, categories.dining)
        add("Brunch", 44.10, day(23), cardAmex, categories.dining)

        // Transport (4)
        add("Uber", 28.40, day(6), cardVisa, categories.transport)
        add("Gas", 68.25, day(10), cardChecking, categories.transport)
        add("Parking", 14.00, day(15), cardVisa, categories.transport)
        add("Gas", 64.10, day(25), cardChecking, categories.transport)

        // Utilities type stuff (2)
        add("Household Supplies", 42.18, day(9), cardAmex, categories.utilities)
        add("Mobile Add-On", 18.99, day(16), cardChecking, categories.utilities)

        // Services (2)
        add("Haircut", 85.00, day(12), cardChecking, categories.services)
        add("Car Wash", 18.00, day(21), cardChecking, categories.services)

        // Shopping (3)
        add("Target", 88.30, day(5), cardAmex, categories.shopping)
        add("Amazon", 62.49, day(17), cardVisa, categories.shopping)
        add("Home Stuff", 54.99, day(28), cardAmex, categories.shopping)

        // Entertainment (2)
        add("Movie", 26.00, day(13), cardVisa, categories.entertainment)
        add("Concert / Event", 74.00, day(24), cardAmex, categories.entertainment)

        // Health (2)
        add("Pharmacy", 32.40, day(19), cardChecking, categories.health)
        add("Copay", 45.00, day(27), cardChecking, categories.health)

        // Deterministic "life hits" so some months go negative
        if month % 2 == 0 {
            add("Car Repair", 520.00, day(22), cardChecking, categories.services)
        }

        if month % 3 == 0 {
            add("Medical", 260.00, day(29), cardChecking, categories.health)
        }

        if month % 4 == 0 {
            add("Weekend Trip", 420.00, day(30), cardVisa, categories.entertainment)
        }

        if month % 5 == 0 {
            add("Vet / Pet", 185.00, day(2), cardChecking, categories.health)
        }
    }

    // MARK: - Income

    private static func seedIncomeForRange(
        context: ModelContext,
        workspace: Workspace,
        rangeStart: Date,
        rangeEnd: Date,
        cardChecking: Card,
        calendar: Calendar
    ) {
        // Realistic paychecks:
        // Planned: 1500.00 and 1500.00 each month
        // Actual: slightly off with cents, month-to-month wobble
        // One month: second paycheck is delayed/missing

        var cursor = startOfMonth(containing: rangeStart, calendar: calendar)

        let nowMonthStart = startOfMonth(containing: Date(), calendar: calendar)
        let missingSecondPaycheckMonthStart = calendar.date(byAdding: .month, value: -2, to: nowMonthStart) ?? nowMonthStart

        while cursor <= rangeEnd {
            let monthStart = startOfMonth(containing: cursor, calendar: calendar)
            let monthEnd = endOfMonth(containing: cursor, calendar: calendar)

            if monthEnd < rangeStart {
                cursor = calendar.date(byAdding: .month, value: 1, to: cursor) ?? cursor
                continue
            }
            if monthStart > rangeEnd { break }

            let month = calendar.component(.month, from: monthStart)
            let year = calendar.component(.year, from: monthStart)

            // Deterministic cents wobble so screenshots are consistent.
            // derive cents from month/year so it "feels" random but never changes per run.
            func actualForPlanned(_ planned: Double, paycheckIndex: Int) -> Double {
                let seed = (year * 100) + (month * 10) + paycheckIndex
                let dollarsBump = Double((seed % 7) - 3) // -3 ... +3
                let centsBump = Double((seed * 37) % 97) / 100.0 // 0.00 ... 0.96

                // Slight underpayment bias most months, occasional tiny over.
                // Example: 1500 -> 1476.94 style results appear naturally.
                let baseDelta: Double
                switch seed % 5 {
                case 0: baseDelta = -22.00
                case 1: baseDelta = -13.00
                case 2: baseDelta = -7.00
                case 3: baseDelta = -28.00
                default: baseDelta = -10.00
                }

                let result = planned + baseDelta + dollarsBump + centsBump
                // Keep it sane
                return max(1200.00, min(1550.99, round(result * 100) / 100))
            }

            // Paycheck #1
            let p1Planned = 1500.00
            let p1Actual = actualForPlanned(p1Planned, paycheckIndex: 1)

            let p1PlannedDate = monthStart
            let p1ActualDate = monthStart

            context.insert(Income(
                source: "Paycheck",
                amount: p1Planned,
                date: p1PlannedDate,
                isPlanned: true,
                workspace: workspace,
                series: nil,
                card: cardChecking
            ))

            context.insert(Income(
                source: "Paycheck",
                amount: p1Actual,
                date: p1ActualDate,
                isPlanned: false,
                workspace: workspace,
                series: nil,
                card: cardChecking
            ))

            // Paycheck #2 (15th-ish)
            let midDay = min(15, calendar.component(.day, from: monthEnd))
            let p2PlannedDate = calendar.date(byAdding: .day, value: midDay - 1, to: monthStart) ?? monthStart
            let p2ActualDate = p2PlannedDate

            let p2Planned = 1500.00
            let p2Actual = actualForPlanned(p2Planned, paycheckIndex: 2)

            // Optional: one month missing second paycheck, but not catastrophic because expenses are already tight
            let shouldSkipSecondPaycheck = (monthStart == missingSecondPaycheckMonthStart)

            if !shouldSkipSecondPaycheck {
                context.insert(Income(
                    source: "Paycheck",
                    amount: p2Planned,
                    date: p2PlannedDate,
                    isPlanned: true,
                    workspace: workspace,
                    series: nil,
                    card: cardChecking
                ))

                context.insert(Income(
                    source: "Paycheck",
                    amount: p2Actual,
                    date: p2ActualDate,
                    isPlanned: false,
                    workspace: workspace,
                    series: nil,
                    card: cardChecking
                ))
            }

            // Side income every other month, small and believable
            if month % 2 == 1 {
                context.insert(Income(
                    source: "Side Hustle",
                    amount: 165.32,
                    date: calendar.date(byAdding: .day, value: 20, to: monthStart) ?? monthStart,
                    isPlanned: false,
                    workspace: workspace,
                    series: nil,
                    card: cardChecking
                ))
            }

            cursor = calendar.date(byAdding: .month, value: 1, to: cursor) ?? cursor
        }
    }

    private static func seedYearlyIncomeAndSpending(
        context: ModelContext,
        workspace: Workspace,
        yearStart: Date,
        yearEnd: Date,
        cardChecking: Card,
        cardVisa: Card,
        categories: (groceries: Category, dining: Category, services: Category, transport: Category, entertainment: Category, shopping: Category, health: Category, utilities: Category),
        calendar: Calendar
    ) {
        seedIncomeForRange(
            context: context,
            workspace: workspace,
            rangeStart: yearStart,
            rangeEnd: yearEnd,
            cardChecking: cardChecking,
            calendar: calendar
        )

        // Representative months per quarter
        let monthsToSeed = [1, 4, 7, 10]
        let year = calendar.component(.year, from: yearStart)

        for month in monthsToSeed {
            let monthDate = safeDate(year: year, month: month, day: 1, calendar: calendar)
            let mStart = startOfMonth(containing: monthDate, calendar: calendar)
            let mEnd = endOfMonth(containing: monthDate, calendar: calendar)

            seedVariableExpenses(
                context: context,
                workspace: workspace,
                rangeStart: mStart,
                rangeEnd: mEnd,
                cardChecking: cardChecking,
                cardVisa: cardVisa,
                cardAmex: cardVisa,
                categories: categories,
                calendar: calendar
            )
        }
    }

    // MARK: - Reconciliations

    private static func seedSharedBalances(
        context: ModelContext,
        workspace: Workspace,
        cardChecking: Card,
        cardVisa: Card,
        categories: (groceries: Category, dining: Category, transport: Category, entertainment: Category),
        calendar: Calendar
    ) {
        let now = Date()

        let alex = AllocationAccount(name: "Alex", hexColor: "#60A5FA", workspace: workspace)
        let jordan = AllocationAccount(name: "Jordan", hexColor: "#F97316", workspace: workspace)
        let casey = AllocationAccount(name: "Casey", hexColor: "#34D399", workspace: workspace)

        context.insert(alex)
        context.insert(jordan)
        context.insert(casey)

        let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: now) ?? now
        let threeDaysAgo = calendar.date(byAdding: .day, value: -3, to: now) ?? now
        let fiveDaysAgo = calendar.date(byAdding: .day, value: -5, to: now) ?? now
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        let nineDaysAgo = calendar.date(byAdding: .day, value: -9, to: now) ?? now
        let twelveDaysAgo = calendar.date(byAdding: .day, value: -12, to: now) ?? now
        let fourteenDaysAgo = calendar.date(byAdding: .day, value: -14, to: now) ?? now

        let dinnerExpense = VariableExpense(
            descriptionText: "Dinner Split",
            amount: 84.00,
            transactionDate: twelveDaysAgo,
            workspace: workspace,
            card: cardVisa,
            category: categories.dining
        )
        context.insert(dinnerExpense)

        let dinnerAllocation = ExpenseAllocation(
            allocatedAmount: 42.00,
            preservesGrossAmount: true,
            createdAt: twelveDaysAgo,
            updatedAt: twelveDaysAgo,
            workspace: workspace,
            account: alex,
            expense: dinnerExpense
        )
        context.insert(dinnerAllocation)
        dinnerExpense.allocation = dinnerAllocation

        context.insert(
            AllocationSettlement(
                date: fiveDaysAgo,
                note: "Paid me back via Zelle",
                amount: 30.00,
                workspace: workspace,
                account: alex
            )
        )

        let groceriesExpense = VariableExpense(
            descriptionText: "Groceries Run",
            amount: 96.00,
            transactionDate: fourteenDaysAgo,
            workspace: workspace,
            card: cardChecking,
            category: categories.groceries
        )
        context.insert(groceriesExpense)

        let groceriesAllocation = ExpenseAllocation(
            allocatedAmount: 48.00,
            preservesGrossAmount: true,
            createdAt: fourteenDaysAgo,
            updatedAt: fourteenDaysAgo,
            workspace: workspace,
            account: jordan,
            expense: groceriesExpense
        )
        context.insert(groceriesAllocation)
        groceriesExpense.allocation = groceriesAllocation

        let concertExpense = VariableExpense(
            descriptionText: "Concert Tickets",
            amount: 100.00,
            transactionDate: sevenDaysAgo,
            workspace: workspace,
            card: cardVisa,
            category: categories.entertainment
        )
        context.insert(concertExpense)

        let concertAllocation = ExpenseAllocation(
            allocatedAmount: 60.00,
            preservesGrossAmount: true,
            createdAt: sevenDaysAgo,
            updatedAt: sevenDaysAgo,
            workspace: workspace,
            account: jordan,
            expense: concertExpense
        )
        context.insert(concertAllocation)
        concertExpense.allocation = concertAllocation

        let concertOffset = AllocationSettlement(
            date: sevenDaysAgo,
            note: "Offset applied to Concert Tickets",
            amount: -20.00,
            workspace: workspace,
            account: jordan,
            expense: concertExpense
        )
        context.insert(concertOffset)
        concertExpense.offsetSettlement = concertOffset

        context.insert(
            AllocationSettlement(
                date: threeDaysAgo,
                note: "I paid Jordan cash",
                amount: -25.00,
                workspace: workspace,
                account: jordan
            )
        )

        let tripExpense = VariableExpense(
            descriptionText: "Road Trip Gas",
            amount: 70.00,
            transactionDate: nineDaysAgo,
            workspace: workspace,
            card: cardChecking,
            category: categories.transport
        )
        context.insert(tripExpense)

        let tripAllocation = ExpenseAllocation(
            allocatedAmount: 35.00,
            preservesGrossAmount: true,
            createdAt: nineDaysAgo,
            updatedAt: nineDaysAgo,
            workspace: workspace,
            account: casey,
            expense: tripExpense
        )
        context.insert(tripAllocation)
        tripExpense.allocation = tripAllocation

        context.insert(
            AllocationSettlement(
                date: twoDaysAgo,
                note: "I covered parking",
                amount: -50.00,
                workspace: workspace,
                account: casey
            )
        )
    }

    // MARK: - Savings (Screenshot Mode)

    private static func seedScreenshotSavingsLedger(
        context: ModelContext,
        workspace: Workspace,
        now: Date
    ) throws {
        guard isScreenshotModeEnabledForDebugTools else { return }

        let workspaceID = workspace.id
        let incomeDescriptor = FetchDescriptor<Income>(
            predicate: #Predicate<Income> { $0.workspace?.id == workspaceID }
        )
        let plannedDescriptor = FetchDescriptor<PlannedExpense>(
            predicate: #Predicate<PlannedExpense> { $0.workspace?.id == workspaceID }
        )
        let variableDescriptor = FetchDescriptor<VariableExpense>(
            predicate: #Predicate<VariableExpense> { $0.workspace?.id == workspaceID }
        )

        let incomes = try context.fetch(incomeDescriptor)
        let plannedExpenses = try context.fetch(plannedDescriptor)
        let variableExpenses = try context.fetch(variableDescriptor)

        let period = screenshotBudgetingPeriod()
        let range = period.defaultRange(containing: now, calendar: .current)
        let rangeStart = Calendar.current.startOfDay(for: range.start)
        let rangeEnd = Calendar.current.startOfDay(for: range.end)

        let actualIncomeTotal = incomes
            .filter { !$0.isPlanned && $0.date >= rangeStart && $0.date <= rangeEnd }
            .reduce(0.0) { $0 + $1.amount }

        let plannedImpactTotal = plannedExpenses
            .filter { $0.expenseDate >= rangeStart && $0.expenseDate <= rangeEnd }
            .reduce(0.0) { $0 + SavingsMathService.plannedBudgetImpactAmount(for: $1) }

        let variableImpactTotal = variableExpenses
            .filter { $0.transactionDate >= rangeStart && $0.transactionDate <= rangeEnd }
            .reduce(0.0) { $0 + SavingsMathService.variableBudgetImpactAmount(for: $1) }

        let periodChange = roundedToCents(actualIncomeTotal - (plannedImpactTotal + variableImpactTotal))

        let account = SavingsAccountService.ensureSavingsAccount(for: workspace, modelContext: context)
        for entry in account.entries ?? [] {
            context.delete(entry)
        }

        try seedScreenshotPeriodReviews(context: context, workspace: workspace, account: account, now: now)
        let openingBalance = (account.entries ?? [])
            .filter { !$0.isDeleted && $0.date < rangeStart }
            .sorted(using: [SortDescriptor(\.date), SortDescriptor(\.createdAt)])
            .reduce(0.0) { $0 + $1.amount }
        // Keep the calculated ending balance when it is high enough to show the recovery.
        let closingBalance = max(1_000, roundedToCents(openingBalance + periodChange))
        let balanceScale = max(abs(openingBalance), closingBalance)
        let balanceTargets = [
            roundedToCents(closingBalance * 0.70),
            -roundedToCents(balanceScale * 0.25),
            -roundedToCents(balanceScale * 0.48),
            0,
            -roundedToCents(balanceScale * 0.31),
            roundedToCents(closingBalance * 0.32),
            roundedToCents(closingBalance * 0.64),
            closingBalance
        ]
        let entryDates = screenshotSavingsEntryDates(
            from: rangeStart,
            to: rangeEnd,
            count: balanceTargets.count,
            calendar: .current
        )
        var previousBalance = openingBalance
        for (index, date) in entryDates.enumerated() {
            let lastTargetIndex = balanceTargets.count - 1
            let targetIndex = entryDates.count == 1 ? lastTargetIndex : index * lastTargetIndex / (entryDates.count - 1)
            let balance = balanceTargets[targetIndex]
            // Cancel the running balance exactly so the chart shows a gray zero marker.
            let amount = balance == 0 ? -previousBalance : roundedToCents(balance - previousBalance)
            let entry = SavingsLedgerEntry(
                date: date,
                amount: amount,
                note: "Screenshot seed \(index + 1)",
                kindRaw: SavingsLedgerEntryKind.manualAdjustment.rawValue,
                periodStartDate: rangeStart,
                periodEndDate: rangeEnd,
                createdAt: date,
                updatedAt: date,
                workspace: workspace,
                account: account
            )
            context.insert(entry)
            previousBalance += amount
        }

        account.didBackfillHistory = true
        account.autoCaptureThroughDate = rangeEnd
        account.requiresPeriodReview = true
        account.requiresPeriodReviewChangedAt = nil
        account.automaticPostingStartsAt = nil
        SavingsAccountService.recalculateAccountTotal(account)
    }

    /// Rebuild the demo review states along with the existing screenshot ledger on each launch.
    /// All callers are restricted to the isolated Screenshots.store by runIfNeeded.
    private static func seedScreenshotPeriodReviews(
        context: ModelContext,
        workspace: Workspace,
        account: SavingsAccount,
        now: Date
    ) throws {
        let calendar = Calendar.current
        let period = screenshotBudgetingPeriod()
        var cursor = SavingsAccountService.periodRange(containing: now, period: period)
        var recentRanges: [(start: Date, end: Date)] = []
        for _ in 0..<3 {
            guard let previousDay = calendar.date(byAdding: .day, value: -1, to: cursor.start) else { return }
            cursor = SavingsAccountService.periodRange(containing: previousDay, period: period)
            recentRanges.append(cursor)
        }
        let workspaceID = workspace.id
        let cards = try context.fetch(FetchDescriptor<Card>(predicate: #Predicate { $0.workspace?.id == workspaceID }))
        guard let card = cards.first(where: { normalizedCardName($0.name) == "checking" }) else {
            throw ScreenshotStartupError.missingSampleData
        }
        let incomes = try context.fetch(FetchDescriptor<Income>(predicate: #Predicate { $0.workspace?.id == workspaceID }))
        for range in recentRanges where !incomes.contains(where: {
            !$0.isPlanned && $0.date >= range.start && $0.date <= range.end
        }) {
            context.insert(Income(source: "Paycheck", amount: 2500, date: range.start,
                                  isPlanned: false, workspace: workspace, card: card))
        }

        let pendingRange = recentRanges[0]
        let planned = try context.fetch(FetchDescriptor<PlannedExpense>(predicate: #Predicate { $0.workspace?.id == workspaceID }))
        if !planned.contains(where: { $0.title == "Internet bill to review" && $0.expenseDate == pendingRange.start }) {
            context.insert(PlannedExpense(title: "Internet bill to review", plannedAmount: 80,
                                          expenseDate: pendingRange.start, workspace: workspace, card: card))
        }

        let changedRange = recentRanges[1]
        let lateTitle = "Late grocery purchase · period review demo"
        let variables = try context.fetch(FetchDescriptor<VariableExpense>(predicate: #Predicate { $0.workspace?.id == workspaceID }))
        // Recreate this one demo transaction after capturing the original approved inputs.
        for expense in variables where expense.descriptionText == lateTitle {
            VariableExpenseDeletionService.delete(expense, modelContext: context)
        }
        let reviews = try SavingsPeriodReviewService.summaries(
            workspaceID: workspaceID, defaultBudgetingPeriodRaw: period.rawValue,
            modelContext: context, now: now
        )
        for review in reviews where review.start != pendingRange.start {
            let isCorrected = review.start == recentRanges[2].start
            let entry = SavingsLedgerEntry(
                date: review.end, amount: isCorrected ? 0 : review.calculatedAmount,
                note: SavingsAccountService.periodCloseNote(start: review.start, end: review.end),
                kindRaw: SavingsLedgerEntryKind.periodClose.rawValue,
                periodStartDate: review.start, periodEndDate: review.end,
                reviewedAt: calendar.date(byAdding: .second, value: 1, to: review.end),
                reviewedCalculatedAmount: review.calculatedAmount,
                reviewedInputFingerprint: review.inputFingerprint,
                correctedCloseAmount: isCorrected ? 0 : nil,
                correctionExplanation: isCorrected
                    ? "I fell behind on this period and could not reconstruct the records. No Savings was carried forward."
                    : nil,
                workspace: workspace, account: account
            )
            context.insert(entry)
        }
        context.insert(VariableExpense(descriptionText: lateTitle, amount: 75,
                                       transactionDate: changedRange.start, workspace: workspace, card: card))
    }

    private static func screenshotBudgetingPeriod() -> DefaultBudgetingPeriod {
        let raw = UserDefaults.standard.string(forKey: "general_defaultBudgetingPeriod")
            ?? BudgetingPeriod.monthly.rawValue
        return DefaultBudgetingPeriod(rawValue: raw)
    }

    private static func screenshotSavingsEntryDates(
        from start: Date,
        to end: Date,
        count: Int,
        calendar: Calendar
    ) -> [Date] {
        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.startOfDay(for: end)
        let spanDays = max(0, calendar.dateComponents([.day], from: startDay, to: endDay).day ?? 0)

        let intervals = min(spanDays, count - 1)
        guard intervals > 0 else { return [endDay] }
        return (0...intervals).compactMap { index in
            calendar.date(byAdding: .day, value: spanDays * index / intervals, to: startDay)
                .map { calendar.startOfDay(for: $0) }
        }
    }

    private static func roundedToCents(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    // MARK: - Excursion

    private static func seedExcursionModeActive(now: Date) {
        #if !targetEnvironment(macCatalyst)
        SpendingSessionStore.activate(hours: 2, now: now)

        Task { @MainActor in
            ShoppingModeManager.shared.refreshIfExpired(now: now)
        }
        #endif
    }
}
#endif
