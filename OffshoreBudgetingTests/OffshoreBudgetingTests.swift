//
//  OffshoreBudgetingTests.swift
//  OffshoreBudgetingTests
//
//  Created by Michael Brown on 1/20/26.
//

import Foundation
import SwiftData
import Testing
@testable import Offshore

struct OffshoreBudgetingTests {

    private func makeContext() throws -> ModelContext {
        let schema = Schema([
            Workspace.self,
            Budget.self,
            Card.self,
            BudgetCardLink.self,
            Category.self,
            Preset.self,
            BudgetPresetLink.self,
            BudgetCategoryLimit.self,
            PlannedExpense.self,
            VariableExpense.self,
            AllocationAccount.self,
            ExpenseAllocation.self,
            AllocationSettlement.self,
            IncomeSeries.self,
            ImportMerchantRule.self,
            MarinaChatSession.self,
            Income.self
        ])

        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: config)
        return ModelContext(container)
    }

    @Test func nextIncomeIgnoresOtherWorkspacesAndReceivedIncomeAcrossMidnight() throws {
        let context = try makeContext()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8)))
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        let later = try #require(calendar.date(byAdding: .day, value: 2, to: today))
        let workspace = Workspace(name: "Personal", hexColor: "#000000")
        let otherWorkspace = Workspace(name: "Work", hexColor: "#000000")
        context.insert(workspace)
        context.insert(otherWorkspace)
        let expected = Income(source: "Invoice", amount: 100, date: today, isPlanned: true, workspace: workspace)
        context.insert(expected)
        context.insert(Income(source: "Pay", amount: 100, date: later, isPlanned: true, workspace: workspace))
        context.insert(Income(source: "Other", amount: 100, date: tomorrow, isPlanned: true, workspace: otherWorkspace))
        try context.save()

        let days = try #require(NextIncomeWidgetSnapshotBuilder.buildDays(
            modelContext: context, workspaceID: workspace.id, now: today, calendar: calendar
        ))
        #expect(days[0].nextIncomeDate == today)
        #expect(days[1].date == tomorrow)
        #expect(days[1].date.timeIntervalSince(days[0].date) == 23 * 60 * 60)
        #expect(days[1].nextIncomeDate == later)
        #expect(days[3].nextIncomeDate == nil)

        expected.isPlanned = false
        try context.save()
        let updatedDays = try #require(NextIncomeWidgetSnapshotBuilder.buildDays(
            modelContext: context, workspaceID: workspace.id, now: today, calendar: calendar
        ))
        #expect(updatedDays[0].nextIncomeDate == later)
    }

    @Test func import_PositiveUnsignedAmountDefaultsToExpense() {
        let categories = [
            Category(name: "Transportation-Fuel", hexColor: "#000000")
        ]

        let parsed = ParsedCSV(
            headers: ["Date", "Description", "Amount", "Category"],
            rows: [
                ["11/10/2025", "ARCO#82639", "45.44", "Transportation-Fuel"]
            ]
        )

        let rows = ExpenseCSVImportMapper.map(
            csv: parsed,
            categories: categories,
            existingExpenses: [],
            existingPlannedExpenses: [],
            existingIncomes: [],
            learnedRules: [:]
        )

        #expect(rows.count == 1)
        #expect(rows[0].kind == .expense)
        #expect(rows[0].bucket == .ready)
        #expect(rows[0].selectedCategory?.name == "Transportation-Fuel")
    }

    @Test func import_PaymentHeuristicMarksCreditWhenUnsigned() {
        let parsed = ParsedCSV(
            headers: ["Date", "Description", "Amount", "Category"],
            rows: [
                ["11/10/2025", "Payment - Thank You", "45.44", ""]
            ]
        )

        let rows = ExpenseCSVImportMapper.map(
            csv: parsed,
            categories: [],
            existingExpenses: [],
            existingPlannedExpenses: [],
            existingIncomes: [],
            learnedRules: [:]
        )

        #expect(rows.count == 1)
        #expect(rows[0].kind == .credit)
        #expect(rows[0].bucket == .payment)
    }

    @Test func import_DirectDepositStaysIncomeWhenUnsigned() {
        let parsed = ParsedCSV(
            headers: ["Date", "Description", "Amount", "Category"],
            rows: [
                ["11/10/2025", "Direct Deposit Payroll", "2817.83", ""]
            ]
        )

        let rows = ExpenseCSVImportMapper.map(
            csv: parsed,
            categories: [],
            existingExpenses: [],
            existingPlannedExpenses: [],
            existingIncomes: [],
            learnedRules: [:]
        )

        #expect(rows.count == 1)
        #expect(rows[0].kind == .income)
        #expect(rows[0].bucket == .payment)
    }

    @Test func variableExpense_SpendingAmountIgnoresCreditsButLedgerRemainsSigned() {
        let debit = VariableExpense(
            descriptionText: "Groceries",
            amount: 42.13,
            kindRaw: VariableExpenseKind.debit.rawValue,
            transactionDate: .now
        )
        let credit = VariableExpense(
            descriptionText: "Refund",
            amount: 15.27,
            kindRaw: VariableExpenseKind.credit.rawValue,
            transactionDate: .now
        )
        let adjustment = VariableExpense(
            descriptionText: "Daily Cash Adjustment",
            amount: 7.41,
            kindRaw: VariableExpenseKind.adjustment.rawValue,
            transactionDate: .now
        )

        #expect(debit.spendingAmount() == 42.13)
        #expect(credit.spendingAmount() == 0)
        #expect(adjustment.spendingAmount() == 0)
        #expect(debit.ledgerSignedAmount() == 42.13)
        #expect(credit.ledgerSignedAmount() == -15.27)
        #expect(adjustment.ledgerSignedAmount() == 7.41)
    }

    @Test func import_DailyCashAdjustmentDefaultsToAdjustment() {
        let parsed = ParsedCSV(
            headers: ["Date", "Description", "Amount", "Category"],
            rows: [
                ["11/10/2025", "Daily Cash Adjustment", "1.06", ""]
            ]
        )

        let rows = ExpenseCSVImportMapper.map(
            csv: parsed,
            categories: [],
            existingExpenses: [],
            existingPlannedExpenses: [],
            existingIncomes: [],
            learnedRules: [:]
        )

        #expect(rows.count == 1)
        #expect(rows[0].kind == .adjustment)
        #expect(rows[0].bucket == .payment)
    }

    @Test func import_UsesDebitCreditColumnsForSignWhenPresent() {
        let parsed = ParsedCSV(
            headers: ["Date", "Description", "Debit", "Credit"],
            rows: [
                ["11/10/2025", "ARCO#82639", "45.44", ""]
            ]
        )

        let rows = ExpenseCSVImportMapper.map(
            csv: parsed,
            categories: [],
            existingExpenses: [],
            existingPlannedExpenses: [],
            existingIncomes: [],
            learnedRules: [:]
        )

        #expect(rows.count == 1)
        #expect(rows[0].kind == .expense)
        #expect(rows[0].finalAmount == 45.44)
    }

    @Test func import_PutsInPossibleDuplicatesWhenMatchesPlannedExpense() {
        let cal = Calendar(identifier: .gregorian)
        let date = cal.date(from: DateComponents(year: 2025, month: 11, day: 10))!

        let category = Category(name: "Transportation-Fuel", hexColor: "#000000")
        let planned = PlannedExpense(
            title: "Transportation-Fuel",
            plannedAmount: 45.44,
            expenseDate: date,
            card: nil,
            category: category
        )

        let parsed = ParsedCSV(
            headers: ["Date", "Description", "Amount", "Category"],
            rows: [
                ["11/10/2025", "ARCO#82639", "45.44", "Transportation-Fuel"]
            ]
        )

        let rows = ExpenseCSVImportMapper.map(
            csv: parsed,
            categories: [category],
            existingExpenses: [],
            existingPlannedExpenses: [planned],
            existingIncomes: [],
            learnedRules: [:]
        )

        #expect(rows.count == 1)
        #expect(rows[0].bucket == ExpenseCSVImportBucket.possibleDuplicate)
        #expect(rows[0].includeInImport == false)
    }

    @Test func import_PutsInPossibleDuplicatesWhenNearDateMatchesPlannedExpenseEvenIfCSVCategoryDoesNotMap() {
        let cal = Calendar(identifier: .gregorian)
        let plannedDate = cal.date(from: DateComponents(year: 2025, month: 11, day: 10))!
        let csvDate = cal.date(from: DateComponents(year: 2025, month: 11, day: 11))!

        let bills = Category(name: "Bills & Utilities", hexColor: "#000000")
        let planned = PlannedExpense(
            title: "Phone Bill",
            plannedAmount: 120.00,
            expenseDate: plannedDate,
            card: nil,
            category: bills
        )

        let parsed = ParsedCSV(
            headers: ["Date", "Description", "Amount", "Category"],
            rows: [
                ["11/11/2025", "T-MOBILE", "120.00", "Phone"]
            ]
        )

        let rows = ExpenseCSVImportMapper.map(
            csv: parsed,
            categories: [bills],
            existingExpenses: [],
            existingPlannedExpenses: [planned],
            existingIncomes: [],
            learnedRules: [:]
        )

        #expect(rows.count == 1)
        #expect(cal.startOfDay(for: rows[0].finalDate) == cal.startOfDay(for: csvDate))
        #expect(rows[0].bucket == ExpenseCSVImportBucket.possibleDuplicate)
        #expect(rows[0].includeInImport == false)
    }

    @Test func import_PutsInPossibleDuplicatesWhenNearDateMatchesExistingExpenseEvenIfMerchantDiffers() {
        let cal = Calendar(identifier: .gregorian)
        let existingDate = cal.date(from: DateComponents(year: 2025, month: 11, day: 10))!

        let bills = Category(name: "Bills & Utilities", hexColor: "#000000")
        let existing = VariableExpense(
            descriptionText: "Phone Bill",
            amount: 120.00,
            transactionDate: existingDate,
            workspace: nil,
            card: nil,
            category: bills
        )

        let parsed = ParsedCSV(
            headers: ["Date", "Description", "Amount", "Category"],
            rows: [
                ["11/11/2025", "T-MOBILE", "120.00", "Phone"]
            ]
        )

        let rows = ExpenseCSVImportMapper.map(
            csv: parsed,
            categories: [bills],
            existingExpenses: [existing],
            existingPlannedExpenses: [],
            existingIncomes: [],
            learnedRules: [:]
        )

        #expect(rows.count == 1)
        #expect(rows[0].bucket == ExpenseCSVImportBucket.possibleDuplicate)
        #expect(rows[0].includeInImport == false)
    }

    @Test func import_ChaseFormatDoesNotGetTreatedAsAppleCard() {
        let parsed = ParsedCSV(
            headers: ["Transaction Date", "Post Date", "Description", "Category", "Type", "Amount", "Memo"],
            rows: [
                ["11/26/2025", "11/27/2025", "AMAZON MKTPL*B296F3UD2", "Shopping", "Sale", "-41.31", ""]
            ]
        )

        let rows = ExpenseCSVImportMapper.map(
            csv: parsed,
            categories: [],
            existingExpenses: [],
            existingPlannedExpenses: [],
            existingIncomes: [],
            learnedRules: [:]
        )

        #expect(rows.count == 1)
        #expect(rows[0].finalAmount == 41.31)
        #expect(rows[0].kind == .expense)
    }

    @Test func importMode_IncomeOnlyBlocksExpenseRows() {
        let parsed = ParsedCSV(
            headers: ["Date", "Description", "Amount", "Category", "Type"],
            rows: [
                ["02/10/2026", "Safeway", "50.00", "Groceries", "expense"],
                ["02/10/2026", "Direct Deposit", "2817.83", "", "income"]
            ]
        )

        let mapped = ExpenseCSVImportMapper.map(
            csv: parsed,
            categories: [],
            existingExpenses: [],
            existingPlannedExpenses: [],
            existingIncomes: [],
            learnedRules: [:]
        )
        let adjusted = ExpenseCSVImportViewModel.applyImportModeRules(
            mapped,
            mode: .incomeOnly
        )

        #expect(adjusted.count == 2)

        let expenseRow = adjusted.first { $0.kind == .expense }
        let incomeRow = adjusted.first { $0.kind == .income }

        #expect(expenseRow?.isBlocked == true)
        #expect(expenseRow?.includeInImport == false)
        #expect(expenseRow?.blockedReason == String(localized: "Expense, credit, and adjustment rows are skipped when importing from Income."))

        #expect(incomeRow?.isBlocked == false)
        #expect(incomeRow?.includeInImport == true)
    }

    @Test func importMode_CardTransactionsDoesNotBlockExpenseRows() {
        let parsed = ParsedCSV(
            headers: ["Date", "Description", "Amount", "Category", "Type"],
            rows: [
                ["02/10/2026", "Safeway", "50.00", "Groceries", "expense"]
            ]
        )

        let category = Category(name: "Groceries", hexColor: "#000000")
        let mapped = ExpenseCSVImportMapper.map(
            csv: parsed,
            categories: [category],
            existingExpenses: [],
            existingPlannedExpenses: [],
            existingIncomes: [],
            learnedRules: [:]
        )
        let adjusted = ExpenseCSVImportViewModel.applyImportModeRules(
            mapped,
            mode: .cardTransactions
        )

        #expect(adjusted.count == 1)
        #expect(adjusted[0].kind == .expense)
        #expect(adjusted[0].isBlocked == false)
        #expect(adjusted[0].blockedReason == nil)
    }

    @MainActor
    @Test func importSelection_SelectAllRequiresIndividualDuplicateSelection() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "Personal", hexColor: "#000000")
        let card = Card(name: "Visa", workspace: workspace)
        let groceries = Category(name: "Groceries", hexColor: "#00AA00", workspace: workspace)
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 2, day: 10)))
        context.insert(workspace)
        context.insert(card)
        context.insert(groceries)
        context.insert(VariableExpense(
            descriptionText: "Repeated Charge",
            amount: 50,
            transactionDate: date,
            workspace: workspace,
            card: card,
            category: groceries
        ))
        try context.save()

        let vm = ExpenseCSVImportViewModel(mode: .cardTransactions)
        vm.prepare(workspace: workspace, modelContext: context)
        vm.loadClipboard(
            text: """
            Date,Description,Amount,Category,Type
            02/10/2026,Fresh Market,30,Groceries,expense
            02/10/2026,Repeated Charge,50,Groceries,expense
            02/10/2026,Unclassified,80,,expense
            02/10/2026,Needs Split,95,Groceries,expense
            02/10/2026,Missing Amount,0,Groceries,expense
            """,
            workspace: workspace,
            card: card,
            modelContext: context
        )

        let ready = try #require(vm.readyRows.first { $0.originalDescriptionText == "Fresh Market" })
        let duplicate = try #require(vm.possibleDuplicateRows.first)
        let missingCategory = try #require(vm.needsMoreDataRows.first)
        let needsSplit = try #require(vm.readyRows.first { $0.originalDescriptionText == "Needs Split" })
        let missingAmount = try #require(vm.rows.first { $0.originalDescriptionText == "Missing Amount" })
        #expect(vm.selectedRowIDs == [ready.id, needsSplit.id])

        vm.toggleRowSelection(duplicate.id)
        #expect(vm.selectedRowIDs == [ready.id, needsSplit.id, duplicate.id])
        vm.toggleRowSelection(ready.id)
        vm.toggleRowSelection(missingCategory.id)
        vm.toggleRowSelection(missingAmount.id)
        #expect(vm.selectedRowIDs == [needsSplit.id, duplicate.id])

        vm.setReconciliationAction(rowID: needsSplit.id, action: .split)
        vm.setSelectedRowIDs([])
        #expect(!vm.canCommit)
        #expect(vm.canSelectAll)

        vm.selectAll()
        #expect(vm.selectedRowIDs == [ready.id])
        #expect(!vm.canSelectAll)

        vm.setSelectedRowIDs([ready.id, duplicate.id, missingCategory.id, needsSplit.id, missingAmount.id])
        #expect(vm.selectedRowIDs == [ready.id, duplicate.id])
        vm.selectAll()
        #expect(vm.selectedRowIDs == [ready.id, duplicate.id])

        vm.setSelectedRowIDs([])
        #expect(vm.selectedRowIDs.isEmpty)
        #expect(vm.rows.allSatisfy { !$0.includeInImport })
        #expect(!vm.canCommit)

        vm.selectAll()
        vm.setCategory(rowID: missingCategory.id, category: groceries)
        #expect(vm.canSelectAll)
        vm.selectAll()
        #expect(vm.selectedRowIDs == [ready.id, missingCategory.id])
        #expect(vm.selectedCountsByKind == [.expense: 2])
        vm.commitImport(workspace: workspace, card: card, modelContext: context)

        let expenses = try context.fetch(FetchDescriptor<VariableExpense>())
        #expect(expenses.map(\.descriptionText).sorted() == ["Fresh Market", "Repeated Charge", "Unclassified"])
    }

    @MainActor
    @Test func importSelection_IncomeSkipsExpensesAndCommitsOnlySelectedIncome() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "Personal", hexColor: "#000000")
        context.insert(workspace)
        try context.save()

        let vm = ExpenseCSVImportViewModel(mode: .incomeOnly)
        vm.prepare(workspace: workspace, modelContext: context)
        vm.loadClipboard(
            text: """
            Date,Description,Amount,Category,Type
            02/10/2026,Direct Deposit,1000,,income
            02/10/2026,Invoice,250,,income
            02/10/2026,Groceries,40,,expense
            """,
            workspace: workspace,
            card: nil,
            modelContext: context
        )

        let income = try #require(vm.paymentRows.first)
        let skipped = try #require(vm.blockedRows.first)
        #expect(vm.selectedRowIDs.count == 2)
        vm.setSelectedRowIDs([])
        vm.selectAll()
        #expect(vm.selectedRowIDs.count == 2)
        #expect(!vm.selectedRowIDs.contains(skipped.id))

        vm.setSelectedRowIDs([income.id, skipped.id, UUID()])
        #expect(vm.selectedRowIDs == [income.id])
        #expect(vm.selectedCountsByKind == [.income: 1])
        #expect(vm.blockedRows.count == 1)
        vm.commitImport(workspace: workspace, card: nil, modelContext: context)

        let incomes = try context.fetch(FetchDescriptor<Income>())
        #expect(incomes.count == 1)
        #expect(incomes.first?.source == income.finalMerchant)
        #expect(incomes.first?.isPlanned == false)
    }

    @MainActor
    @Test func importRow_ReconciliationActionSwitchingClearsInactiveState() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "WS", hexColor: "#3B82F6")
        let card = Card(name: "Visa", workspace: workspace)
        let category = Category(name: "Groceries", hexColor: "#00AA00", workspace: workspace)
        let splitAccount = AllocationAccount(name: "Split Account", workspace: workspace)
        let offsetAccount = AllocationAccount(name: "Offset Account", workspace: workspace)

        context.insert(workspace)
        context.insert(card)
        context.insert(category)
        context.insert(splitAccount)
        context.insert(offsetAccount)
        try context.save()

        let vm = ExpenseCSVImportViewModel(mode: .cardTransactions)
        vm.prepare(workspace: workspace, modelContext: context)
        vm.loadClipboard(
            text: "Date,Description,Amount,Category\n02/10/2026,Safeway,50.00,Groceries",
            workspace: workspace,
            card: card,
            modelContext: context
        )

        let rowID = try #require(vm.rows.first?.id)

        vm.setReconciliationAction(rowID: rowID, action: .split)
        vm.setSplitAccount(rowID: rowID, account: splitAccount)
        vm.setSplitAmount(rowID: rowID, amountText: "20")

        vm.setReconciliationAction(rowID: rowID, action: .offset)

        let offsetRow = try #require(vm.rows.first)
        #expect(offsetRow.reconciliationAction == .offset)
        #expect(offsetRow.selectedSplitAccount == nil)
        #expect(offsetRow.splitAmountText.isEmpty)
        #expect(offsetRow.selectedOffsetAccount?.id == splitAccount.id)

        vm.setOffsetAccount(rowID: rowID, account: offsetAccount)
        vm.setOffsetAmount(rowID: rowID, amountText: "15")
        vm.setReconciliationAction(rowID: rowID, action: .none)

        let clearedRow = try #require(vm.rows.first)
        #expect(clearedRow.reconciliationAction == .none)
        #expect(clearedRow.selectedSplitAccount == nil)
        #expect(clearedRow.splitAmountText.isEmpty)
        #expect(clearedRow.selectedOffsetAccount == nil)
        #expect(clearedRow.offsetAmountText.isEmpty)
    }

    @MainActor
    @Test func importCommit_SplitCreatesAllocation() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "WS", hexColor: "#3B82F6")
        let card = Card(name: "Visa", workspace: workspace)
        let category = Category(name: "Groceries", hexColor: "#00AA00", workspace: workspace)
        let account = AllocationAccount(name: "Partner", workspace: workspace)

        context.insert(workspace)
        context.insert(card)
        context.insert(category)
        context.insert(account)
        try context.save()

        let vm = ExpenseCSVImportViewModel(mode: .cardTransactions)
        vm.prepare(workspace: workspace, modelContext: context)
        vm.loadClipboard(
            text: "Date,Description,Amount,Category\n02/10/2026,Safeway,50.00,Groceries",
            workspace: workspace,
            card: card,
            modelContext: context
        )

        let rowID = try #require(vm.rows.first?.id)
        vm.setReconciliationAction(rowID: rowID, action: .split)
        vm.setSplitAccount(rowID: rowID, account: account)
        vm.setSplitAmount(rowID: rowID, amountText: "20")

        vm.commitImport(workspace: workspace, card: card, modelContext: context)

        let expense = try #require(try context.fetch(FetchDescriptor<VariableExpense>()).first)
        let allocation = try #require(try context.fetch(FetchDescriptor<ExpenseAllocation>()).first)

        #expect(expense.amount == 50)
        #expect(expense.allocation?.id == allocation.id)
        #expect(allocation.allocatedAmount == 20)
        #expect(allocation.account?.id == account.id)
    }

    @MainActor
    @Test func importCommit_OffsetCreatesSettlementAndPreservesExpenseAmount() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "WS", hexColor: "#3B82F6")
        let card = Card(name: "Visa", workspace: workspace)
        let category = Category(name: "Groceries", hexColor: "#00AA00", workspace: workspace)
        let account = AllocationAccount(name: "Partner", workspace: workspace)
        let seedSettlement = AllocationSettlement(
            date: Date(),
            note: "Seed",
            amount: 30,
            workspace: workspace,
            account: account
        )

        context.insert(workspace)
        context.insert(card)
        context.insert(category)
        context.insert(account)
        context.insert(seedSettlement)
        try context.save()

        let vm = ExpenseCSVImportViewModel(mode: .cardTransactions)
        vm.prepare(workspace: workspace, modelContext: context)
        vm.loadClipboard(
            text: "Date,Description,Amount,Category\n02/10/2026,Safeway,50.00,Groceries",
            workspace: workspace,
            card: card,
            modelContext: context
        )

        let rowID = try #require(vm.rows.first?.id)
        vm.setReconciliationAction(rowID: rowID, action: .offset)
        vm.setOffsetAccount(rowID: rowID, account: account)
        vm.setOffsetAmount(rowID: rowID, amountText: "20")

        vm.commitImport(workspace: workspace, card: card, modelContext: context)

        let expense = try #require(try context.fetch(FetchDescriptor<VariableExpense>()).first)
        let settlements = try context.fetch(FetchDescriptor<AllocationSettlement>())
        let offsetSettlement = try #require(settlements.first { $0.expense?.id == expense.id })

        #expect(expense.amount == 50)
        #expect(expense.spendingAmount() == 50)
        #expect(expense.ledgerDisplayAmount() == 50)
        #expect(SavingsMathService.variableBudgetImpactAmount(for: expense) == 50)
        #expect(expense.offsetSettlement?.id == offsetSettlement.id)
        #expect(offsetSettlement.amount == -20)
        #expect(offsetSettlement.account?.id == account.id)
        #expect(AllocationLedgerService.balance(for: account) == 10)
    }

    @MainActor
    @Test func importCommit_FullOffsetPreservesExpenseSpendAndCreditsReconciliation() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "WS", hexColor: "#3B82F6")
        let card = Card(name: "Visa", workspace: workspace)
        let category = Category(name: "Groceries", hexColor: "#00AA00", workspace: workspace)
        let account = AllocationAccount(name: "Partner", workspace: workspace)
        let seedSettlement = AllocationSettlement(
            date: Date(),
            note: "Seed",
            amount: 100,
            workspace: workspace,
            account: account
        )

        context.insert(workspace)
        context.insert(card)
        context.insert(category)
        context.insert(account)
        context.insert(seedSettlement)
        try context.save()

        let vm = ExpenseCSVImportViewModel(mode: .cardTransactions)
        vm.prepare(workspace: workspace, modelContext: context)
        vm.loadClipboard(
            text: "Date,Description,Amount,Category\n02/10/2026,Safeway,100.00,Groceries",
            workspace: workspace,
            card: card,
            modelContext: context
        )

        let rowID = try #require(vm.rows.first?.id)
        vm.setReconciliationAction(rowID: rowID, action: .offset)
        vm.setOffsetAccount(rowID: rowID, account: account)
        vm.setOffsetAmount(rowID: rowID, amountText: "100")

        vm.commitImport(workspace: workspace, card: card, modelContext: context)

        let expense = try #require(try context.fetch(FetchDescriptor<VariableExpense>()).first)
        let settlements = try context.fetch(FetchDescriptor<AllocationSettlement>())
        let settlement = try #require(settlements.first { $0.expense?.id == expense.id })

        #expect(expense.amount == 100)
        #expect(expense.spendingAmount() == 100)
        #expect(expense.ledgerDisplayAmount() == 100)
        #expect(expense.ledgerSignedAmount() == 100)
        #expect(SavingsMathService.variableBudgetImpactAmount(for: expense) == 100)
        #expect(expense.offsetSettlement?.id == settlement.id)
        #expect(settlement.amount == -100)
        #expect(settlement.account?.id == account.id)
        #expect(AllocationLedgerService.balance(for: account) == 0)
    }

    @MainActor
    @Test func importCommit_CreditCreatesCreditLedgerEntryInsteadOfIncome() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "WS", hexColor: "#3B82F6")
        let card = Card(name: "Visa", workspace: workspace)

        context.insert(workspace)
        context.insert(card)
        try context.save()

        let vm = ExpenseCSVImportViewModel(mode: .cardTransactions)
        vm.prepare(workspace: workspace, modelContext: context)
        vm.loadClipboard(
            text: "Date,Description,Amount,Category\n02/10/2026,Payment - Thank You,50.00,",
            workspace: workspace,
            card: card,
            modelContext: context
        )

        let row = try #require(vm.rows.first)
        #expect(row.kind == .credit)

        vm.commitImport(workspace: workspace, card: card, modelContext: context)

        let expenses = try context.fetch(FetchDescriptor<VariableExpense>())
        let incomes = try context.fetch(FetchDescriptor<Income>())

        let savedExpense = try #require(expenses.first)
        #expect(savedExpense.kind == .credit)
        #expect(savedExpense.amount == 50)
        #expect(savedExpense.card?.id == card.id)
        #expect(incomes.isEmpty)
    }

    @MainActor
    @Test func importCommit_AdjustmentCreatesAdjustmentLedgerEntry() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "WS", hexColor: "#3B82F6")
        let card = Card(name: "Apple Card", workspace: workspace)

        context.insert(workspace)
        context.insert(card)
        try context.save()

        let vm = ExpenseCSVImportViewModel(mode: .cardTransactions)
        vm.prepare(workspace: workspace, modelContext: context)
        vm.loadClipboard(
            text: "Date,Description,Amount,Category\n02/10/2026,Daily Cash Adjustment,1.06,",
            workspace: workspace,
            card: card,
            modelContext: context
        )

        let row = try #require(vm.rows.first)
        #expect(row.kind == .adjustment)

        vm.commitImport(workspace: workspace, card: card, modelContext: context)

        let expenses = try context.fetch(FetchDescriptor<VariableExpense>())
        let savedExpense = try #require(expenses.first)
        #expect(savedExpense.kind == .adjustment)
        #expect(savedExpense.amount == 1.06)
    }
}
