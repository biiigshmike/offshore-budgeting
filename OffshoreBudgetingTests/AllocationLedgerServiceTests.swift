import Foundation
import SwiftData
import Testing
@testable import Offshore

struct AllocationLedgerServiceTests {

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

    @MainActor
    @Test func rows_computeRunningBalanceAcrossFullHistory() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "WS", hexColor: "#3B82F6")
        let card = Card(name: "Visa", workspace: workspace)
        let category = Category(name: "Travel", hexColor: "#00AA00", workspace: workspace)
        let account = AllocationAccount(name: "Alex", workspace: workspace)

        let expenseOne = VariableExpense(
            descriptionText: "Dinner",
            amount: 40,
            kindRaw: VariableExpenseKind.debit.rawValue,
            transactionDate: Self.makeDate(year: 2026, month: 3, day: 10),
            workspace: workspace,
            card: card,
            category: category
        )
        let allocationOne = ExpenseAllocation(
            allocatedAmount: 25,
            workspace: workspace,
            account: account,
            expense: expenseOne
        )

        let expenseTwo = VariableExpense(
            descriptionText: "Concert",
            amount: 30,
            kindRaw: VariableExpenseKind.debit.rawValue,
            transactionDate: Self.makeDate(year: 2026, month: 3, day: 11),
            workspace: workspace,
            card: card,
            category: category
        )
        let allocationTwo = ExpenseAllocation(
            allocatedAmount: 15,
            workspace: workspace,
            account: account,
            expense: expenseTwo
        )

        let settlement = AllocationSettlement(
            date: Self.makeDate(year: 2026, month: 3, day: 12),
            note: "Venmo",
            amount: -10,
            workspace: workspace,
            account: account
        )

        context.insert(workspace)
        context.insert(card)
        context.insert(category)
        context.insert(account)
        context.insert(expenseOne)
        context.insert(expenseTwo)
        context.insert(allocationOne)
        context.insert(allocationTwo)
        context.insert(settlement)
        try context.save()

        let rows = AllocationLedgerService.rows(for: account)

        #expect(rows.map(\.title) == ["Venmo", "Concert", "Dinner"])
        #expect(rows.map(\.runningBalance) == [30, 40, 25])
        #expect(AllocationLedgerService.balance(for: account) == 30)
        #expect(AllocationLedgerService.chargeActivity(in: rows) == 40)
        #expect(
            AllocationLedgerService.chargeActivity(
                for: account,
                startDate: Self.makeDate(year: 2026, month: 3, day: 10),
                endDate: Self.makeDate(year: 2026, month: 3, day: 12)
            ) == 40
        )
    }

    @MainActor
    @Test func balances_excludeOrphanedChargesAndKeepFutureSettlementsInAllTime() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "WS", hexColor: "#3B82F6")
        let account = AllocationAccount(name: "Shared", workspace: workspace)
        let start = Self.makeDate(year: 2026, month: 10, day: 18)
        let end = Self.makeDate(year: 2026, month: 11, day: 1)
        let future = Self.makeDate(year: 2030, month: 1, day: 1)
        let variable = VariableExpense(
            descriptionText: "Dinner",
            amount: 40,
            transactionDate: start.addingTimeInterval(-1),
            workspace: workspace
        )
        let planned = PlannedExpense(title: "Rent", plannedAmount: 80, expenseDate: start, workspace: workspace)
        let orphan = ExpenseAllocation(allocatedAmount: 21.06, workspace: workspace, account: account)

        context.insert(workspace)
        context.insert(account)
        context.insert(variable)
        context.insert(planned)
        context.insert(orphan)
        context.insert(ExpenseAllocation(allocatedAmount: 20, workspace: workspace, account: account, expense: variable))
        context.insert(ExpenseAllocation(allocatedAmount: 50, workspace: workspace, account: account, plannedExpense: planned))
        context.insert(AllocationSettlement(
            date: start.addingTimeInterval(1), note: "Payment", amount: -15, workspace: workspace, account: account
        ))
        context.insert(AllocationSettlement(
            date: end.addingTimeInterval(-0.5), note: "Adjustment", amount: 5, workspace: workspace, account: account
        ))
        context.insert(AllocationSettlement(
            date: future, note: "Future payment", amount: -10, workspace: workspace, account: account
        ))
        try context.save()

        let rows = AllocationLedgerService.rows(for: account)
        let period = AllocationLedgerService.periodSummary(in: rows, during: start..<end)
        let allTime = AllocationLedgerService.periodSummary(in: rows, during: Date.distantPast..<Date.distantFuture)

        #expect(rows.map(\.linkedExpenseID).compactMap { $0 } == [planned.id, variable.id])
        #expect(rows.map(\.runningBalance) == [50, 60, 55, 70, 20])
        #expect(!rows.contains { $0.allocationID == orphan.id })
        #expect(try context.fetch(FetchDescriptor<ExpenseAllocation>()).contains { $0.id == orphan.id })
        #expect(period.openingBalance == 20)
        #expect(period.charges == 50)
        #expect(period.settlements == -10)
        #expect(period.closingBalance == 60)
        #expect(allTime.openingBalance == 0)
        #expect(allTime.charges == 70)
        #expect(allTime.settlements == -20)
        #expect(allTime.closingBalance == 50)
        #expect(AllocationLedgerService.balance(for: account) == rows.first?.runningBalance)
    }

    @MainActor
    @Test func expenseDeletion_removesLinkedAllocationsAndKeepsManualSettlements() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "WS", hexColor: "#3B82F6")
        let account = AllocationAccount(name: "Shared", workspace: workspace)
        let date = Self.makeDate(year: 2026, month: 10, day: 18)
        let variable = VariableExpense(descriptionText: "Dinner", amount: 40, transactionDate: date, workspace: workspace)
        let planned = PlannedExpense(title: "Rent", plannedAmount: 80, expenseDate: date, workspace: workspace)

        context.insert(workspace)
        context.insert(account)
        context.insert(variable)
        context.insert(planned)
        context.insert(ExpenseAllocation(allocatedAmount: 20, workspace: workspace, account: account, expense: variable))
        context.insert(ExpenseAllocation(allocatedAmount: 50, workspace: workspace, account: account, plannedExpense: planned))
        context.insert(AllocationSettlement(date: date, note: "Payment", amount: -15, workspace: workspace, account: account))
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<ExpenseAllocation>()) == 2)
        #expect(AllocationLedgerService.balance(for: account) == 55)

        VariableExpenseDeletionService.delete(variable, modelContext: context)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<ExpenseAllocation>()) == 1)
        #expect(AllocationLedgerService.balance(for: account) == 35)

        PlannedExpenseDeletionService.delete(planned, modelContext: context)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<ExpenseAllocation>()) == 0)
        #expect(AllocationLedgerService.rows(for: account).map(\.type) == [.settlement])
        #expect(AllocationLedgerService.balance(for: account) == -15)
    }

    @MainActor
    @Test func rows_useAscendingIDTiebreakWhenComputingSameDayRunningBalance() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "WS", hexColor: "#3B82F6")
        let card = Card(name: "Visa", workspace: workspace)
        let category = Category(name: "Shared", hexColor: "#00AA00", workspace: workspace)
        let account = AllocationAccount(name: "Jamie", workspace: workspace)
        let date = Self.makeDate(year: 2026, month: 3, day: 12)

        let allocationAID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let allocationBID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

        let expenseA = VariableExpense(
            descriptionText: "Alpha",
            amount: 20,
            kindRaw: VariableExpenseKind.debit.rawValue,
            transactionDate: date,
            workspace: workspace,
            card: card,
            category: category
        )
        let expenseB = VariableExpense(
            descriptionText: "Bravo",
            amount: 20,
            kindRaw: VariableExpenseKind.debit.rawValue,
            transactionDate: date,
            workspace: workspace,
            card: card,
            category: category
        )
        let allocationA = ExpenseAllocation(
            id: allocationAID,
            allocatedAmount: 5,
            workspace: workspace,
            account: account,
            expense: expenseA
        )
        let allocationB = ExpenseAllocation(
            id: allocationBID,
            allocatedAmount: 7,
            workspace: workspace,
            account: account,
            expense: expenseB
        )

        context.insert(workspace)
        context.insert(card)
        context.insert(category)
        context.insert(account)
        context.insert(expenseA)
        context.insert(expenseB)
        context.insert(allocationA)
        context.insert(allocationB)
        try context.save()

        let rows = AllocationLedgerService.rows(for: account)

        #expect(rows.map(\.title) == ["Bravo", "Alpha"])
        #expect(rows.map(\.runningBalance) == [12, 5])
    }

    @MainActor
    @Test func periodSummary_includesCarryInAndSignedSettlementsThroughTheLastDay() {
        let start = Self.makeDate(year: 2026, month: 11, day: 1)
        let end = Self.makeDate(year: 2026, month: 12, day: 1)
        let expense = VariableExpense(
            descriptionText: "Ralph's",
            amount: 61.62,
            transactionDate: start
        )
        let account = AllocationAccount(name: "Shared")
        account.expenseAllocations = [ExpenseAllocation(allocatedAmount: 61.62, expense: expense)]
        account.settlements = [
            AllocationSettlement(date: start.addingTimeInterval(-1), note: "Carry-in", amount: -21.06),
            AllocationSettlement(date: end.addingTimeInterval(-0.5), note: "Rent", amount: -10),
            AllocationSettlement(date: end, note: "Next period", amount: 20)
        ]

        let rows = AllocationLedgerService.rows(for: account)
        let period = AllocationLedgerService.periodSummary(in: rows, during: start..<end)
        let visibleCharge = rows.filter { $0.type == .charge }

        #expect(period.openingBalance == -21.06)
        #expect(period.charges == 61.62)
        #expect(period.settlements == -10)
        #expect(abs(period.closingBalance - 30.56) < 0.001)
        #expect(abs(AllocationLedgerService.balance(for: account) - 50.56) < 0.001)
        #expect(abs((visibleCharge.first?.runningBalance ?? 0) - 40.56) < 0.001)
    }

    @MainActor
    @Test func rows_keepFullHistoryRunningBalanceAfterCallerFiltersVisibleRange() throws {
        let context = try makeContext()
        let workspace = Workspace(name: "WS", hexColor: "#3B82F6")
        let card = Card(name: "Visa", workspace: workspace)
        let category = Category(name: "Food", hexColor: "#00AA00", workspace: workspace)
        let account = AllocationAccount(name: "Sam", workspace: workspace)

        let earlyExpense = VariableExpense(
            descriptionText: "Older",
            amount: 50,
            kindRaw: VariableExpenseKind.debit.rawValue,
            transactionDate: Self.makeDate(year: 2026, month: 3, day: 1),
            workspace: workspace,
            card: card,
            category: category
        )
        let visibleExpense = VariableExpense(
            descriptionText: "Visible",
            amount: 50,
            kindRaw: VariableExpenseKind.debit.rawValue,
            transactionDate: Self.makeDate(year: 2026, month: 3, day: 20),
            workspace: workspace,
            card: card,
            category: category
        )

        let earlyAllocation = ExpenseAllocation(
            allocatedAmount: 12,
            workspace: workspace,
            account: account,
            expense: earlyExpense
        )
        let visibleAllocation = ExpenseAllocation(
            allocatedAmount: 8,
            workspace: workspace,
            account: account,
            expense: visibleExpense
        )

        context.insert(workspace)
        context.insert(card)
        context.insert(category)
        context.insert(account)
        context.insert(earlyExpense)
        context.insert(visibleExpense)
        context.insert(earlyAllocation)
        context.insert(visibleAllocation)
        try context.save()

        let filteredRows = AllocationLedgerService.rows(for: account).filter {
            $0.date >= Self.makeDate(year: 2026, month: 3, day: 15)
        }

        #expect(filteredRows.count == 1)
        #expect(filteredRows[0].title == "Visible")
        #expect(filteredRows[0].runningBalance == 20)
    }

    private static func makeDate(year: Int, month: Int, day: Int) -> Date {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.year = year
        components.month = month
        components.day = day
        return components.date!
    }
}
