import Foundation
import SwiftData
import Testing
@testable import Offshore

@MainActor
struct RocketMoneyHistoryImportTests {
    @Test func sampleSetsUpHistoryAndBudgetsOnceInTheSelectedWorkspace() throws {
        let (container, workspaceID, otherWorkspaceID) = try makeDestination()
        let review = try makeReview(container, workspaceID)
        let plan = try #require(review.planning)
        let items = review.rows.map { review.item(for: $0) }
        let suggestions = review.recurringSuggestions(from: items)
        let suggestion = try #require(suggestions.first)
        #expect(suggestions.count == 1 && suggestion.title == "Cloud Storage")
        #expect(plan.selectedPresets.isEmpty)
        #expect(Set(review.accounts.map(review.accountTitle)) == [
            "Visa · Northline Credit · •••• 0812", "Visa · Northline Credit · •••• 0420",
            "Checking · Bay Bank · •••• 0051"
        ])
        #expect(items.filter { $0.status == .ready }.count == 6)
        #expect(items.filter { $0.status.needsAttention }.map(\.status) == [.needsClassification])
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<Budget>()) == 0)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<VariableExpense>()) == 0)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<WorkspaceImportRecord>()) == 0)

        plan.selectedPresets.insert(suggestion.id)
        let request = plan.request(review: review, items: items, suggestions: suggestions)
        let result = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container, entries: items.compactMap(\.entry),
            planning: request, history: (.rocketMoney, items)
        )
        let receipt = HistoryImportReceipt(result: result, items: items, includesPlanning: true)
        #expect(receipt.skippedCounts == [.needsClassification: 1, .transfer: 2, .excludedAtSource: 1, .invalid: 1])
        #expect(result.importedCount == 6 && result.createdCardCount == 3 && result.createdCategoryCount == 2)
        #expect(result.createdBudgetCount == 3 && result.appliedLimitCount == 0)
        #expect(result.createdPresetCount == 1 && result.recordedPaymentCount == 3 && result.upcomingBillCount == 0)

        let context = ModelContext(container)
        let records = try context.fetch(FetchDescriptor<WorkspaceImportRecord>())
        #expect(records.count == 1)
        let record = try #require(records.first)
        #expect(record.workspace?.id == workspaceID)
        #expect(record.workspace?.importRecords?.count == 1)
        guard case .transactions(let source, let savedReceipt)? = record.details else {
            Issue.record("Expected a saved transaction import receipt")
            return
        }
        #expect(source == .rocketMoney)
        #expect(savedReceipt.importedCount == receipt.importedCount)
        #expect(savedReceipt.cardCount == receipt.cardCount)
        #expect(savedReceipt.categoryCount == receipt.categoryCount)
        #expect(savedReceipt.dateRange == receipt.dateRange)
        #expect(savedReceipt.skippedCounts == receipt.skippedCounts)
        #expect(savedReceipt.result.recordedPaymentCount == receipt.result.recordedPaymentCount)

        let budgets = try context.fetch(FetchDescriptor<Budget>())
        let calendar = Calendar(identifier: .gregorian)
        #expect(Set(budgets.map { calendar.component(.month, from: $0.startDate) }) == [6, 7, 8])
        #expect(budgets.allSatisfy { $0.workspace?.id == workspaceID && $0.cardLinks?.count == 3 })
        #expect(try context.fetchCount(FetchDescriptor<BudgetCategoryLimit>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<BudgetPresetLink>()) == 3)
        let bills = try context.fetch(FetchDescriptor<PlannedExpense>())
        #expect(bills.count == 3 && bills.allSatisfy { $0.recordedImportPayee == "Cloud Storage" && $0.actualAmount == 20 })
        let expenses = try context.fetch(FetchDescriptor<VariableExpense>())
        let purchase = try #require(expenses.first { $0.kind == .debit })
        let refund = try #require(expenses.first { $0.kind == .credit })
        #expect(expenses.count == 2)
        #expect(purchase.descriptionText == "Northline Market\n\nWeekly shop, including pantry stock")
        #expect(refund.descriptionText == "Northline Market\n\nReturned a purchase")
        #expect(purchase.card?.id == refund.card?.id && refund.category?.name == "Groceries")
        let recordedTotal = bills.reduce(0) { $0 + $1.actualAmount }
        #expect(expenses.reduce(recordedTotal) { $0 + $1.spendingAmount() } == 140)
        #expect(expenses.reduce(recordedTotal) { $0 + SavingsMathService.variableBudgetImpactAmount(for: $1) } == 110)
        let incomes = try context.fetch(FetchDescriptor<Income>())
        let income = try #require(incomes.first)
        #expect(incomes.count == 1 && income.amount == 1_000 && !income.isPlanned && income.source == "Studio Payroll\n\nPayday")
        #expect(income.card?.name == "Checking · Bay Bank · •••• 0051")
        let other = try HistoryImportService.load(workspaceID: otherWorkspaceID, container: container)
        #expect(other.cards.count == 1 && other.cards.first?.name == "Visa · Northline Credit · •••• 0812")
        #expect(other.budgets.isEmpty && other.categories.isEmpty && other.presets.isEmpty)

        let reopened = try makeReview(container, workspaceID)
        let repeatItems = reopened.rows.map { reopened.item(for: $0) }
        let repeatPlan = try #require(reopened.planning)
        #expect(repeatItems.filter { $0.status == .possibleDuplicate }.count == 6)
        #expect(repeatItems.compactMap(\.entry).isEmpty)
        #expect(!repeatPlan.request(review: reopened, items: repeatItems, suggestions: []).hasChanges)
        let repeatResult = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container, entries: [], history: (.rocketMoney, repeatItems)
        )
        #expect(!repeatResult.didSave)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<WorkspaceImportRecord>()) == 1)
    }

    @Test func failedSaveLeavesTheWorkspaceEmptyAndRetryUsesTheSelectedOptions() throws {
        let (container, workspaceID, _) = try makeDestination()
        let review = try makeReview(container, workspaceID)
        let items = review.rows.map { review.item(for: $0) }
        let plan = try #require(review.planning)
        let suggestions = review.recurringSuggestions(from: items)
        plan.selectedPresets = Set(suggestions.map(\.id))

        #expect(throws: SaveFailure.self) {
            try HistoryImportService.commit(
                workspaceID: workspaceID, container: container, entries: items.compactMap(\.entry),
                planning: plan.request(review: review, items: items, suggestions: suggestions),
                history: (.rocketMoney, items)
            ) { _ in throw SaveFailure() }
        }

        let afterFailure = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        #expect(afterFailure.cards.isEmpty && afterFailure.categories.isEmpty && afterFailure.budgets.isEmpty && afterFailure.presets.isEmpty)
        let context = ModelContext(container)
        #expect(try context.fetchCount(FetchDescriptor<Income>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<PlannedExpense>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<VariableExpense>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<WorkspaceImportRecord>()) == 0)
        let workspace = try #require(try context.fetch(FetchDescriptor<Workspace>()).first { $0.id == workspaceID })
        #expect(WorkspaceProgressService.completedSteps(in: workspace).isEmpty)

        plan.selectedPresets.removeAll()
        let retry = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container, entries: items.compactMap(\.entry),
            planning: plan.request(review: review, items: items, suggestions: suggestions)
        )
        #expect(retry.importedCount == 6 && retry.createdBudgetCount == 3)
        #expect(retry.createdPresetCount == 0 && retry.recordedPaymentCount == 0)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<VariableExpense>()) == 5)
    }

    @Test func budgetDefaultsFollowApprovedRowsAndRespectExistingBudgetRanges() throws {
        let (container, workspaceID, _) = try makeDestination()
        let context = ModelContext(container)
        let workspace = try #require(try context.fetch(FetchDescriptor<Workspace>()).first { $0.id == workspaceID })
        let calendar = Calendar(identifier: .gregorian)
        func date(_ month: Int, _ day: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2022, month: month, day: day)))
        }
        let existing = Budget(name: "June", startDate: try date(6, 1), endDate: try date(6, 30), workspace: workspace)
        let overlap = Budget(name: "Bridge", startDate: try date(7, 5), endDate: try date(7, 20), workspace: workspace)
        context.insert(existing)
        context.insert(overlap)
        try context.save()

        let csv = RocketMoneyImportTestFixture.contents
            + "09/01/2022,,Checking,Checking,900000000051,Bay Bank,Unknown deposit,,-25,ACH,,,,,\n"
        let review = try makeReview(container, workspaceID, csv: csv)
        let plan = try #require(review.planning)
        let september = try #require(review.rows.last)
        func request() -> HistoryImportPlanningReview.Request {
            plan.request(review: review, items: review.rows.map { review.item(for: $0) }, suggestions: [])
        }
        #expect(request().months.map { calendar.component(.month, from: $0.range.lowerBound) } == [8])
        review.setKind(.income, for: september)
        #expect(request().months.map { calendar.component(.month, from: $0.range.lowerBound) } == [8, 9])
        review.setExcluded(true, for: september)
        #expect(request().months.count == 1)
        plan.selectedMonths.insert(try date(6, 1))
        #expect(request().months.first?.budgetID == existing.id)
        #expect(request().limitCount == 0)
    }

    @Test func aSameMaskCollisionAndAnUnqualifiedCardMatchRequireExplicitMapping() throws {
        let (container, workspaceID, _) = try makeDestination()
        let context = ModelContext(container)
        let workspace = try #require(try context.fetch(FetchDescriptor<Workspace>()).first { $0.id == workspaceID })
        context.insert(Card(name: "Visa", workspace: workspace))
        try context.save()
        let csv = """
        Date,Account Name,Account Number,Institution Name,Name,Amount,Category,Ignored From
        06/02/2022,Visa,111100001234,Bay Bank,Store A,10,Shopping,
        06/03/2022,Visa,222200001234,Bay Bank,Store B,20,Shopping,
        06/04/2022,Visa,111100001235,Bay Bank,Store C,30,Shopping,
        """
        let review = try makeReview(container, workspaceID, csv: csv)
        #expect(review.accounts.count == 3 && review.accountMappings.isEmpty)
        #expect(review.rows.allSatisfy { review.item(for: $0).status == .needsAccount })
        #expect(review.accounts.filter(review.canCreateCard).count == 1)
        let titles = review.accounts.map(review.accountTitle)
        #expect(Set(titles).count == 3)
        #expect(titles.allSatisfy { !$0.contains("11110000") && !$0.contains("22220000") })
    }

    @Test func anAnnotatedRecurringPaymentStaysInTheLedgerWithItsNote() throws {
        let (container, workspaceID, _) = try makeDestination()
        let csv = RocketMoneyImportTestFixture.contents.replacingOccurrences(
            of: "07/15/2022,07/14/2022,Credit Card,Visa,900000000812,Northline Credit,CLOUD STG,Cloud Storage,20.00,CLOUD STG,Subscriptions,,,false,",
            with: "07/15/2022,07/14/2022,Credit Card,Visa,900000000812,Northline Credit,CLOUD STG,Cloud Storage,20.00,CLOUD STG,Subscriptions,Keep this note,,false,"
        )
        let review = try makeReview(container, workspaceID, csv: csv)
        let items = review.rows.map { review.item(for: $0) }
        let plan = try #require(review.planning)
        let suggestions = review.recurringSuggestions(from: items)
        plan.selectedPresets = Set(suggestions.map(\.id))
        let result = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container, entries: items.compactMap(\.entry),
            planning: plan.request(review: review, items: items, suggestions: suggestions)
        )
        #expect(result.importedCount == 6 && result.createdPresetCount == 1 && result.recordedPaymentCount == 2)
        let expenses = try ModelContext(container).fetch(FetchDescriptor<VariableExpense>())
        #expect(expenses.contains { $0.descriptionText == "Cloud Storage\n\nKeep this note" && $0.amount == 20 })
        let reopened = try makeReview(container, workspaceID, csv: csv)
        #expect(reopened.rows.map { reopened.item(for: $0) }.filter { $0.status == .possibleDuplicate }.count == 6)
    }

    private struct SaveFailure: Error {}

    private func makeReview(
        _ container: ModelContainer, _ workspaceID: UUID, csv: String = RocketMoneyImportTestFixture.contents
    ) throws -> HistoryImportReview {
        let rows = try RocketMoneyCSVImportParser.parse(csv: CSVParser.parse(contents: csv))
        let snapshot = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        return HistoryImportReview(source: .rocketMoney, rows: rows, snapshot: snapshot)
    }

    private func makeDestination() throws -> (ModelContainer, UUID, UUID) {
        let schema = OffshoreBudgetingApp.modelSchema
        let container = try ModelContainer(
            for: schema, configurations: [.init(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
        let context = ModelContext(container)
        let workspace = Workspace(name: "Personal", hexColor: "#3B82F6")
        let other = Workspace(name: "Work", hexColor: "#22C55E")
        context.insert(workspace)
        context.insert(other)
        context.insert(Card(name: "Visa · Northline Credit · •••• 0812", workspace: other))
        try context.save()
        return (container, workspace.id, other.id)
    }
}
