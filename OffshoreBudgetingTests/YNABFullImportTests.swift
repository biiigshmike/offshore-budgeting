import Foundation
import SwiftData
import Testing
@testable import Offshore

@MainActor
struct YNABFullImportTests {
    @Test func fullExportRecordsPaymentsOnceAndRecognizesThemOnReopen() throws {
        let (container, workspaceID) = try makeDestination()
        let review = try makeReview(container, workspaceID)
        let (items, plan) = try approve(review, recurring: true)
        #expect(plan.creates == 4)
        #expect(plan.limitCount == 3)
        #expect(plan.presets.count == 1)

        let result = try HistoryImportService.commit(
            source: .ynab, workspaceID: workspaceID, container: container,
            entries: items.compactMap(\.entry), ynabPlanning: plan
        )
        let receipt = HistoryImportReceipt(result: result, items: items, includesPlanning: true)
        #expect(receipt.skippedCounts == [.transfer: 2, .openingBalance: 1])
        #expect(result.importedCount == 8)
        #expect(result.createdBudgetCount == 4)
        #expect(result.appliedLimitCount == 3)
        #expect(result.createdPresetCount == 1)
        #expect(result.recordedPaymentCount == 3)
        #expect(result.upcomingBillCount == 0)

        let context = ModelContext(container)
        let bills = try context.fetch(FetchDescriptor<PlannedExpense>())
        let expenses = try context.fetch(FetchDescriptor<VariableExpense>())
        let budgets = try context.fetch(FetchDescriptor<Budget>())
        let incomes = try context.fetch(FetchDescriptor<Income>())
        let august = try #require(budgets.first { month($0.startDate) == 8 })
        let september = try #require(budgets.first { month($0.startDate) == 9 })
        #expect(august.cardLinks?.count == 3)
        #expect(Set(august.categoryLimits?.compactMap(\.maxAmount) ?? []) == [150, 60])
        #expect(september.categoryLimits?.first?.maxAmount == 160)
        #expect(bills.allSatisfy { $0.recordedImportPayee == "Cloud Storage" && $0.actualAmount == 20 })
        #expect(expenses.allSatisfy { $0.descriptionText != "Cloud Storage" })
        #expect(try context.fetchCount(FetchDescriptor<BudgetPresetLink>()) == 3)
        let augustExpenses = expenses.filter { month($0.transactionDate) == 8 }
        let augustBills = bills.filter { $0.sourceBudgetID == august.id }
        let plannedGross = augustBills.reduce(0) { $0 + $1.actualAmount }
        #expect(augustExpenses.reduce(plannedGross) { $0 + $1.spendingAmount() } == 160)
        #expect(augustExpenses.reduce(plannedGross) { $0 + SavingsMathService.variableBudgetImpactAmount(for: $1) } == 130)
        #expect(incomes.count == 1 && incomes.first?.amount == 1_000)

        let reopened = try makeReview(container, workspaceID)
        let (repeatItems, repeatPlan) = try approve(reopened, recurring: false)
        #expect(repeatItems.filter { $0.status == .possibleDuplicate }.count == 8)
        #expect(!repeatPlan.hasChanges)
        #expect(repeatItems.compactMap(\.entry).isEmpty)
    }

    @Test func skippedPresetLeavesRegularPurchasesAndRollbackLeavesNoImport() throws {
        let (container, workspaceID) = try makeDestination()
        let review = try makeReview(container, workspaceID)
        let (items, approved) = try approve(review, recurring: true)
        #expect(throws: FailedSave.self) {
            try HistoryImportService.commit(
                source: .ynab, workspaceID: workspaceID, container: container,
                entries: items.compactMap(\.entry), ynabPlanning: approved
            ) { _ in throw FailedSave() }
        }
        let context = ModelContext(container)
        let workspace = try #require(try context.fetch(FetchDescriptor<Workspace>()).first)
        #expect(try context.fetchCount(FetchDescriptor<Budget>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Preset>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<PlannedExpense>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<VariableExpense>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Income>()) == 0)
        #expect(WorkspaceProgressService.completedSteps(in: workspace).isEmpty)

        let plan = try approve(review, recurring: false).1
        let result = try HistoryImportService.commit(
            source: .ynab, workspaceID: workspaceID, container: container,
            entries: items.compactMap(\.entry), ynabPlanning: plan
        )
        #expect(result.importedCount == 8 && result.recordedPaymentCount == 0)
        #expect(try ModelContext(container).fetch(FetchDescriptor<VariableExpense>()).filter {
            $0.descriptionText == "Cloud Storage"
        }.count == 3)
    }

    @Test func planAloneCreatesMeaningfulMonthAndProtectsExistingMinimumAndWorkspace() throws {
        let (container, workspaceID) = try makeDestination()
        let context = ModelContext(container)
        let workspace = try #require(try context.fetch(FetchDescriptor<Workspace>()).first)
        let category = try #require(try context.fetch(FetchDescriptor<Offshore.Category>()).first { $0.name == "Groceries" })
        let other = Workspace(name: "Work", hexColor: "#3B82F6")
        context.insert(other)
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2022, month: 9, day: 1)))
        let range = BudgetingPeriod.monthly.defaultRange(containing: date)
        let existing = Budget(name: "Custom Name", startDate: range.start, endDate: range.end, workspace: workspace)
        let elsewhere = Budget(name: "Other", startDate: range.start, endDate: range.end, workspace: other)
        context.insert(existing)
        context.insert(elsewhere)
        context.insert(BudgetCategoryLimit(minAmount: 50.125, maxAmount: 120, budget: existing, category: category))
        try context.save()

        let rows = try YNABPlanImportParser.parse(contents: """
        Month,Category Group,Category,Assigned,Activity,Available
        Sep 2022,Essentials,Groceries,160,0,280
        Oct 2022,Essentials,Groceries,0,0,280
        Nov 2022,Essentials,Groceries,170,0,450
        """)
        let snapshot = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        let review = HistoryImportReview(source: .ynab, rows: [], snapshot: snapshot, ynabPlan: rows)
        let plan = try #require(review.ynabBudgets)
        #expect(Set(plan.months.map { month($0.id) }) == [9, 11])
        let september = try #require(plan.months.first { month($0.id) == 9 })
        #expect(september.matches.map(\.id) == [existing.id])
        #expect(!plan.selectedMonths.contains(september.id))
        plan.selectedMonths.insert(september.id)
        let limit = try #require(plan.limits(for: september, review: review).first)
        #expect(!plan.isSelected(limit))
        plan.limitSelections[limit.id] = true
        let request = plan.request(review: review, items: [], suggestions: [])
        let receipt = try HistoryImportService.commit(
            source: .ynab, workspaceID: workspaceID, container: container, entries: [], ynabPlanning: request
        )
        #expect(receipt.createdBudgetCount == 1 && receipt.updatedBudgetCount == 1 && receipt.appliedLimitCount == 1)
        let refreshed = ModelContext(container)
        let updatedBudgets = try refreshed.fetch(FetchDescriptor<Budget>())
        let updated = try #require(updatedBudgets.first { $0.id == existing.id })
        #expect(updated.name == "Custom Name")
        #expect(updated.categoryLimits?.first?.minAmount == 50.125)
        #expect(updated.categoryLimits?.first?.maxAmount == 160)
        #expect(updatedBudgets.first { $0.id == elsewhere.id }?.categoryLimits?.isEmpty != false)
    }

    @Test func planUsesSourceCalendarMonthsWithNonGregorianDeviceCalendar() throws {
        let planRows = try YNABPlanImportParser.parse(contents: """
        Month,Category Group,Category,Assigned,Activity,Available
        Feb 2024,Essentials,Groceries,150,0,150
        """)
        let plan = YNABBudgetImportReview(
            planRows: planRows, rows: [], budgets: [], calendar: Calendar(identifier: .islamicCivil)
        )
        let range = try #require(plan.months.first?.range)
        let calendar = Calendar(identifier: .gregorian)
        #expect(calendar.dateComponents([.month, .day], from: range.lowerBound).day == 1)
        #expect(calendar.component(.month, from: range.lowerBound) == 2)
        #expect(calendar.component(.day, from: range.upperBound) == 29)
    }

    private struct FailedSave: Error {}

    private func approve(_ review: HistoryImportReview, recurring: Bool) throws -> ([HistoryImportReview.Item], YNABBudgetImportReview.Request) {
        let deposit = try #require(review.rows.first { $0.merchant == "Studio Deposit" })
        review.setKind(.income, for: deposit)
        let items = review.rows.map { review.item(for: $0) }
        let plan = try #require(review.ynabBudgets)
        let suggestions = review.recurringSuggestions(from: items)
        plan.selectedPresets = recurring ? Set(suggestions.map(\.id)) : []
        return (items, plan.request(review: review, items: items, suggestions: suggestions))
    }

    private func makeReview(_ container: ModelContainer, _ workspaceID: UUID) throws -> HistoryImportReview {
        let files = try YNABExportImportParser.parse(urls: [YNABImportTestFixture.fullExportFileURL()])
        let snapshot = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        return HistoryImportReview(source: .ynab, rows: files.transactions, snapshot: snapshot, ynabPlan: files.planRows)
    }

    private func makeDestination() throws -> (ModelContainer, UUID) {
        let schema = Schema([
            Workspace.self, Budget.self, BudgetCategoryLimit.self, Card.self, BudgetCardLink.self,
            BudgetPresetLink.self, Offshore.Category.self, Preset.self, PlannedExpense.self,
            VariableExpense.self, AllocationAccount.self, ExpenseAllocation.self, AllocationSettlement.self,
            SavingsAccount.self, SavingsLedgerEntry.self, ImportMerchantRule.self, AssistantAliasRule.self,
            MarinaChatSession.self, IncomeSeries.self, Income.self
        ])
        let container = try ModelContainer(
            for: schema, configurations: [.init(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
        let context = ModelContext(container)
        let workspace = Workspace(name: "Personal", hexColor: "#3B82F6")
        context.insert(workspace)
        context.insert(Card(name: "Apple Card", workspace: workspace))
        context.insert(Card(name: "Checking", workspace: workspace))
        context.insert(Offshore.Category(name: "Groceries", hexColor: "#22C55E", workspace: workspace))
        try context.save()
        return (container, workspace.id)
    }

    private func month(_ date: Date) -> Int {
        Calendar.current.component(.month, from: date)
    }
}
