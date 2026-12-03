import Foundation
import SwiftData
import Testing
@testable import Offshore

@MainActor
struct YNABRecurringImportTests {
    @Test func detectsOnlyCompleteMonthlyPatternsAndRecognizesMonthEnd() {
        let monthly = [
            purchase(1, payee: "Example Internet", month: 1, day: 28),
            purchase(2, payee: "example internet", month: 2, day: 28),
            purchase(3, payee: "Example Internet ", month: 3, day: 28)
        ]
        let monthEnd = [31, 28, 31].enumerated().map { index, day in
            purchase(index + 4, payee: "Studio Subscription", month: index + 1, day: day)
        }
        let gapped = [1, 2, 4].map { purchase(10 + $0, payee: "Occasional Purchase", month: $0, day: 15) }
        let split = [1, 2, 3].map { purchase(20 + $0, payee: "Combined Charge", month: $0, day: 15, notes: "Split (1/2)") }
        let ambiguous = [1, 2, 3].map { purchase(30 + $0, payee: "Double Charge", month: $0, day: 15) }
            + [purchase(40, payee: "Double Charge", month: 2, day: 15)]
        let varying = [
            purchase(51, payee: "Changed Terms", month: 1, day: 15),
            purchase(52, payee: "Changed Terms", month: 2, day: 15, amount: 39.99),
            purchase(53, payee: "Changed Terms", month: 3, day: 15)
        ]

        let suggestions = HistoryImportRecurringPresets.suggestions(from: monthly + monthEnd + gapped + split + ambiguous + varying)
        #expect(suggestions.count == 2)
        #expect(suggestions.first { $0.rowIDs == [1, 2, 3] }?.billingDay == .day(28))
        #expect(suggestions.first { $0.rowIDs == [4, 5, 6] }?.billingDay == .lastDay)
    }

    @Test func stagesOnlyApprovedRowsAndUpcomingDatesInSelectedBudgets() throws {
        let fixture = try Fixture()
        let history = fixture.budget("History", from: date(1, 1), through: date(3, 31))
        let forecast = fixture.budget("Forecast", from: date(4, 1), through: date(5, 31))
        let unselected = fixture.budget("Later", from: date(6, 1), through: date(6, 30))
        _ = fixture.budget("Overlap", from: date(5, 10), through: date(5, 20))
        let suggestion = try monthlySuggestion()

        let result = try HistoryImportRecurringPresets.stage(
            [.init(suggestion: suggestion, card: fixture.card, category: fixture.category)],
            approvedBudgetIDs: [history.id, forecast.id], approvedRowIDs: [1, 3],
            in: fixture.workspace, latestTransactionDate: date(4, 10), today: date(3, 31),
            modelContext: fixture.context
        )

        #expect(result.recordedRowIDs == [1, 3])
        #expect(result.fallbackByRowID.isEmpty)
        #expect(result.createdPresetCount == 1)
        #expect(result.upcomingCount == 1)
        let preset = try #require(try fixture.context.fetch(FetchDescriptor<Preset>()).first)
        #expect(preset.defaultCard?.id == fixture.card.id)
        #expect(preset.defaultCategory?.id == fixture.category.id)
        #expect(preset.monthlyDayOfMonth == 13)

        let expenses = try fixture.expenses()
        #expect(expenses.map(\.expenseDate) == [date(1, 13), date(3, 13), date(4, 13)])
        #expect(expenses.map(\.actualAmount) == [29.99, 29.99, 0])
        #expect(expenses.map(\.recordedImportPayee) == ["Example Internet", "Example Internet", nil])
        #expect(expenses.map(\.sourceBudgetID) == [history.id, history.id, forecast.id])
        #expect(expenses.allSatisfy { $0.sourcePresetID == preset.id })
        #expect(try fixture.context.fetchCount(FetchDescriptor<BudgetPresetLink>()) == 2)
        #expect(unselected.presetLinks?.isEmpty ?? true)

        let reopened = try HistoryImportRecurringPresets.stage(
            [.init(suggestion: suggestion, card: fixture.card, category: fixture.category)],
            approvedBudgetIDs: [history.id, forecast.id], approvedRowIDs: [],
            in: fixture.workspace, latestTransactionDate: date(4, 10), today: date(3, 31),
            modelContext: fixture.context
        )
        #expect(reopened.recordedRowIDs.isEmpty)
        #expect(reopened.createdPresetCount == 0)
        #expect(reopened.upcomingCount == 0)
        #expect(try fixture.expenses().count == 3)
        #expect(try fixture.context.fetchCount(FetchDescriptor<BudgetPresetLink>()) == 2)
    }

    @Test func reusesUnpaidOccurrenceAndPreservesPaidAndOverlappingHistory() throws {
        let fixture = try Fixture()
        let january = fixture.budget("January", from: date(1, 1), through: date(1, 31))
        let february = fixture.budget("February", from: date(2, 1), through: date(2, 28))
        _ = fixture.budget("Overlapping", from: date(2, 13), through: date(2, 20))
        let march = fixture.budget("March", from: date(3, 1), through: date(3, 31))
        let preset = Preset(
            title: "Example Internet", plannedAmount: 29.99, monthlyDayOfMonth: 13,
            workspace: fixture.workspace, defaultCard: fixture.card, defaultCategory: fixture.category
        )
        fixture.context.insert(preset)
        let unpaid = fixture.expense(for: preset, in: january, date: date(1, 13), actual: 0)
        let paid = fixture.expense(for: preset, in: march, date: date(3, 13), actual: 27)
        try fixture.context.save()

        let suggestion = try monthlySuggestion()
        let result = try HistoryImportRecurringPresets.stage(
            [.init(suggestion: suggestion, card: fixture.card, category: fixture.category)],
            approvedBudgetIDs: [january.id, february.id, march.id], approvedRowIDs: [1, 2, 3],
            in: fixture.workspace, latestTransactionDate: date(3, 13), today: date(3, 20),
            modelContext: fixture.context
        )
        #expect(result.recordedRowIDs == [1])
        #expect(result.fallbackByRowID == [2: .overlappingBudgets, 3: .existingOccurrence])
        #expect(result.createdPresetCount == 0)
        #expect(result.upcomingCount == 0)
        #expect(try fixture.expenses().map(\.id) == [unpaid.id, paid.id])
        #expect(unpaid.actualAmount == 29.99)
        #expect(unpaid.recordedImportPayee == "Example Internet")
        #expect(paid.actualAmount == 27)
        #expect(paid.recordedImportPayee == nil)
    }

    @Test func recordsOneMatchingStandaloneExpenseAndPreservesAmbiguousAndMismatchedExpenses() throws {
        let fixture = try Fixture()
        let budget = fixture.budget("History", from: date(1, 1), through: date(3, 31))
        let january = fixture.standaloneExpense(on: date(1, 13), category: fixture.category)
        let february = fixture.standaloneExpense(on: date(2, 13), category: fixture.category)
        let repeatedFebruary = fixture.standaloneExpense(on: date(2, 13), category: fixture.category)
        let march = fixture.standaloneExpense(on: date(3, 13), category: nil)
        try fixture.context.save()

        let result = try HistoryImportRecurringPresets.stage(
            [.init(suggestion: monthlySuggestion(), card: fixture.card, category: fixture.category)],
            approvedBudgetIDs: [budget.id], approvedRowIDs: [1, 2, 3],
            in: fixture.workspace, latestTransactionDate: date(3, 13), today: date(3, 20),
            modelContext: fixture.context
        )

        let preset = try #require(try fixture.context.fetch(FetchDescriptor<Preset>()).first)
        #expect(result.createdPresetCount == 1)
        #expect(result.recordedRowIDs == [1])
        #expect(result.fallbackByRowID == [2: .existingOccurrence, 3: .existingOccurrence])
        #expect(try fixture.expenses().count == 4)
        #expect(january.actualAmount == 29.99)
        #expect(january.sourcePresetID == preset.id)
        #expect(january.sourceBudgetID == budget.id)
        #expect(january.recordedImportPayee == "Example Internet")
        for otherExpense in [february, repeatedFebruary, march] {
            #expect(otherExpense.actualAmount == 0)
            #expect(otherExpense.sourcePresetID == nil)
            #expect(otherExpense.sourceBudgetID == nil)
            #expect(otherExpense.recordedImportPayee == nil)
        }
    }

    @Test func skipsAnUpcomingOccurrenceAlreadyPresentAsALedgerDebit() throws {
        let fixture = try Fixture()
        let forecast = fixture.budget("Forecast", from: date(4, 1), through: date(6, 30))
        let existing = VariableExpense(
            descriptionText: "example internet ", amount: 29.99, transactionDate: date(4, 13),
            workspace: fixture.workspace, card: fixture.card
        )
        let credit = VariableExpense(
            descriptionText: "Example Internet", amount: 29.99, kindRaw: VariableExpenseKind.credit.rawValue,
            transactionDate: date(5, 13), workspace: fixture.workspace, card: fixture.card
        )
        let differentAmount = VariableExpense(
            descriptionText: "Example Internet", amount: 29, transactionDate: date(6, 13),
            workspace: fixture.workspace, card: fixture.card
        )
        fixture.context.insert(existing)
        fixture.context.insert(credit)
        fixture.context.insert(differentAmount)
        try fixture.context.save()

        let result = try HistoryImportRecurringPresets.stage(
            [.init(suggestion: monthlySuggestion(), card: fixture.card, category: fixture.category)],
            approvedBudgetIDs: [forecast.id], approvedRowIDs: [],
            in: fixture.workspace, latestTransactionDate: date(3, 13), today: date(3, 20),
            modelContext: fixture.context
        )

        #expect(result.upcomingCount == 2)
        #expect(try fixture.expenses().map(\.expenseDate) == [date(5, 13), date(6, 13)])
        #expect(try fixture.context.fetchCount(FetchDescriptor<VariableExpense>()) == 3)
    }

    @Test func explicitlyApprovedPresetCanBeCreatedWithoutSelectedBudgets() throws {
        let fixture = try Fixture()
        let suggestion = try monthlySuggestion()
        let result = try HistoryImportRecurringPresets.stage(
            [.init(suggestion: suggestion, card: fixture.card, category: fixture.category)],
            approvedBudgetIDs: [], approvedRowIDs: [1, 2, 3],
            in: fixture.workspace, latestTransactionDate: date(3, 13), today: date(3, 20),
            modelContext: fixture.context
        )

        #expect(result.createdPresetCount == 1)
        #expect(result.fallbackByRowID == [1: .noEligibleBudget, 2: .noEligibleBudget, 3: .noEligibleBudget])
        #expect(result.recordedRowIDs.isEmpty)
        #expect(result.upcomingCount == 0)
        #expect(try fixture.context.fetchCount(FetchDescriptor<Preset>()) == 1)
        #expect(try fixture.context.fetchCount(FetchDescriptor<BudgetPresetLink>()) == 0)
        #expect(try fixture.expenses().isEmpty)
    }

    private func monthlySuggestion() throws -> HistoryImportRecurringPresets.Suggestion {
        let entries = [1, 2, 3].map { purchase($0, month: $0, day: 13) }
        return try #require(HistoryImportRecurringPresets.suggestions(from: entries).first)
    }

    private func purchase(
        _ id: Int,
        payee: String = "Example Internet",
        month: Int,
        day: Int,
        amount: Decimal = 29.99,
        notes: String = ""
    ) -> HistoryImportService.Entry {
        HistoryImportService.Entry(
            row: HistoryImportRow(
                id: id, account: "Checking", date: date(month, day), amount: -amount, merchant: payee,
                category: "Utilities", originalDescription: "", notes: notes, tags: "", sourceID: nil,
                disposition: .ready(.purchase), dateText: "", amountText: "", validationIssue: nil
            ),
            kind: .purchase, card: .create("Checking"), category: .create("Utilities")
        )
    }

    private func date(_ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: month, day: day))!
    }

    @MainActor
    private struct Fixture {
        let context: ModelContext
        let workspace: Workspace
        let card: Card
        let category: Offshore.Category

        init() throws {
            let schema = Schema([
                Workspace.self, Budget.self, BudgetCategoryLimit.self, Card.self, BudgetCardLink.self,
                BudgetPresetLink.self, Offshore.Category.self, Preset.self, PlannedExpense.self,
                VariableExpense.self, AllocationAccount.self, ExpenseAllocation.self, AllocationSettlement.self,
                SavingsAccount.self, SavingsLedgerEntry.self, ImportMerchantRule.self, AssistantAliasRule.self,
                MarinaChatSession.self, IncomeSeries.self, Income.self
            ])
            let configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            context = ModelContext(try ModelContainer(for: schema, configurations: configuration))
            context.autosaveEnabled = false
            workspace = Workspace(name: "Personal", hexColor: "#3B82F6")
            card = Card(name: "Checking", workspace: workspace)
            category = Offshore.Category(name: "Utilities", hexColor: "#3B82F6", workspace: workspace)
            context.insert(workspace)
            context.insert(card)
            context.insert(category)
        }

        func budget(_ name: String, from start: Date, through end: Date) -> Budget {
            let budget = Budget(name: name, startDate: start, endDate: end, workspace: workspace)
            context.insert(budget)
            context.insert(BudgetCardLink(budget: budget, card: card))
            return budget
        }

        func expense(for preset: Preset, in budget: Budget, date: Date, actual: Double) -> PlannedExpense {
            let expense = PlannedExpense(
                title: preset.title, plannedAmount: preset.plannedAmount, actualAmount: actual, expenseDate: date,
                workspace: workspace, card: card, category: category, sourcePresetID: preset.id, sourceBudgetID: budget.id
            )
            context.insert(expense)
            return expense
        }

        func standaloneExpense(on date: Date, category: Offshore.Category?) -> PlannedExpense {
            let expense = PlannedExpense(
                title: "Example Internet", plannedAmount: 29.99, expenseDate: date,
                workspace: workspace, card: card, category: category
            )
            context.insert(expense)
            return expense
        }

        func expenses() throws -> [PlannedExpense] {
            try context.fetch(FetchDescriptor<PlannedExpense>(sortBy: [SortDescriptor(\.expenseDate)]))
        }

    }
}
