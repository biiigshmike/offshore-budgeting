import Foundation
import SwiftData
import Testing
@testable import Offshore

@MainActor
struct StatementHistoryImportTests {
    @Test func statementReviewCreatesOnlyApprovedSetupAndSavesAReceipt() throws {
        let (container, workspaceID, otherWorkspaceID) = try destination()
        let january = Self.date(month: 1)
        let february = Self.date(month: 2)
        let march = Self.date(month: 3)
        let rows = [
            row(1, date: january, account: "Visa", merchant: "Cloud Storage", amount: -20, category: "Utilities"),
            row(2, date: february, account: "Visa", merchant: "Cloud Storage", amount: -20, category: "Utilities"),
            row(3, date: march, account: "Visa", merchant: "Cloud Storage", amount: -20, category: "Utilities"),
            row(4, file: 2, date: march, account: "", merchant: "Cloud Storage", amount: -20, category: "Utilities"),
            row(5, file: 3, date: march, account: "Checking", merchant: "Deposit", amount: -100, disposition: .needsClassification),
            row(6, file: 3, date: march, account: "Checking", merchant: "Credit", amount: -5, disposition: .needsClassification),
            row(7, file: 3, date: march, account: "Checking", merchant: "Card payment", amount: -100, disposition: .transfer)
        ]
        let review = try makeReview(rows, container, workspaceID)
        let plan = try #require(review.planning)
        #expect(review.accounts.count == 3)
        #expect(review.itemsForReview().filter { $0.status == .needsAccount }.count == 6)
        #expect(plan.visibleMonths(approvedMonthIDs: []).isEmpty)
        #expect(plan.selectedMonths.isEmpty)
        #expect(plan.selectedPresets.isEmpty)

        review.setNewCardName("Visa", for: review.accountKey(for: rows[0]))
        review.setNewCardName("visa", for: review.accountKey(for: rows[3]))
        review.setNewCardName("Checking", for: review.accountKey(for: rows[4]))
        #expect(Set(review.newCardNames) == ["Visa", "Checking"])
        #expect(review.item(for: rows[3]).status == .possibleDuplicate)
        #expect(review.item(for: rows[4]).status == .needsClassification)
        review.setKind(.income, for: rows[4])
        review.setKind(.refund, for: rows[5])
        review.setNewRowCategoryName("Rebates", for: rows[5])

        let items = review.itemsForReview()
        let suggestions = review.recurringSuggestions(from: items)
        let recurring = try #require(suggestions.first)
        #expect(suggestions.count == 1 && recurring.rowIDs == [1, 2, 3])
        #expect(plan.visibleMonths(approvedMonthIDs: plan.approvedMonthIDs(from: items)).count == 3)
        let januaryBudget = try #require(plan.months.first { $0.range.contains(january) })
        plan.selectedMonths.insert(januaryBudget.id)
        plan.selectedPresets.insert(recurring.id)
        let request = plan.request(review: review, items: items, suggestions: suggestions)
        let receipt = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container, entries: items.compactMap(\.entry),
            planning: request, history: (.statements, items)
        )

        #expect(receipt.importedRowIDs == [1, 2, 3, 5, 6])
        #expect(receipt.createdCardCount == 2)
        #expect(receipt.createdCategoryCount == 2)
        #expect(receipt.createdBudgetCount == 1)
        #expect(receipt.appliedLimitCount == 0)
        #expect(receipt.createdPresetCount == 1)
        #expect(receipt.recordedPaymentCount == 1)

        let context = ModelContext(container)
        let budget = try #require(try context.fetch(FetchDescriptor<Budget>()).first)
        let cards = try context.fetch(FetchDescriptor<Card>())
        let visa = try #require(cards.first { $0.name == "Visa" })
        #expect(BudgetPlannedExpenseStore.linkedCardIDs(for: budget) == [visa.id])
        #expect(budget.workspace?.id == workspaceID)
        let expenses = try context.fetch(FetchDescriptor<VariableExpense>())
        #expect(expenses.count == 3 && expenses.allSatisfy { $0.workspace?.id == workspaceID })
        #expect(expenses.contains { $0.kind == .credit && $0.amount == 5 && $0.category?.name == "Rebates" })
        let income = try #require(try context.fetch(FetchDescriptor<Income>()).first)
        #expect(income.amount == 100 && !income.isPlanned && income.workspace?.id == workspaceID)
        let records = try context.fetch(FetchDescriptor<WorkspaceImportRecord>())
        let record = try #require(records.first)
        #expect(records.count == 1 && record.workspace?.id == workspaceID && record.workspace?.id != otherWorkspaceID)
        guard case .transactions(.statements, let storedReceipt)? = record.details else {
            Issue.record("Missing statement receipt")
            return
        }
        #expect(storedReceipt.importedCount == 5)
        #expect(storedReceipt.skippedCounts[.possibleDuplicate] == 1)
        #expect(storedReceipt.skippedCounts[.transfer] == 1)

        let repeated = try makeReview(rows, container, workspaceID)
        repeated.setAccountMapping(.existing(visa.id), for: repeated.accountKey(for: rows[0]))
        #expect(repeated.item(for: rows[0]).status == .possibleDuplicate)
        #expect(repeated.item(for: rows[1]).status == .possibleDuplicate)
    }

    @Test func batchDuplicateApprovalAndSaveFailure() throws {
        struct SaveFailure: Error {}
        let (container, workspaceID, _) = try destination()
        let date = Self.date(month: 2)
        let rows = [
            row(1, date: date, account: "Visa", merchant: "Store", amount: -10),
            row(2, file: 2, date: date, account: "", merchant: "Store", amount: -10)
        ]
        let review = try makeReview(rows, container, workspaceID)
        review.setNewCardName("Visa", for: review.accountKey(for: rows[0]))
        review.setNewCardName("Visa", for: review.accountKey(for: rows[1]))
        let blocked = review.itemsForReview()
        #expect(blocked.map(\.status) == [.ready, .possibleDuplicate])
        review.acceptPossibleDuplicate(rows[1])
        let approved = review.itemsForReview()
        #expect(approved.compactMap(\.entry).count == 2)
        #expect(approved.last?.entry?.acceptsPossibleDuplicate == true)
        let entries = approved.compactMap(\.entry)

        #expect(throws: SaveFailure.self) {
            try HistoryImportService.commit(
                workspaceID: workspaceID, container: container, entries: entries,
                history: (.statements, approved), persist: { _ in throw SaveFailure() }
            )
        }
        let context = ModelContext(container)
        #expect(try context.fetchCount(FetchDescriptor<Card>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<VariableExpense>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<WorkspaceImportRecord>()) == 0)

        let result = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container, entries: entries, history: (.statements, approved)
        )
        #expect(result.importedCount == 2)
    }

    @Test func noApprovedRowsCanLeaveTheWorkspaceUntouched() throws {
        let (container, workspaceID, _) = try destination()
        let row = row(1, date: Self.date(month: 1), account: "", merchant: "Unknown", amount: -10, disposition: .needsClassification)
        let review = try makeReview([row], container, workspaceID)
        review.setNewCardName("Unused", for: review.accountKey(for: row))
        review.setExcluded(true, for: row)
        let items = review.itemsForReview()
        let plan = try #require(review.planning)
        plan.selectedMonths.insert(try #require(plan.months.first).id)
        let request = plan.request(review: review, items: items, suggestions: [])
        let result = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container, entries: items.compactMap(\.entry),
            planning: request, history: (.statements, items)
        )
        #expect(!result.didSave)
        let context = ModelContext(container)
        #expect(try context.fetchCount(FetchDescriptor<Card>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Budget>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<WorkspaceImportRecord>()) == 0)
    }

    private func destination() throws -> (ModelContainer, UUID, UUID) {
        let schema = OffshoreBudgetingApp.modelSchema
        let container = try ModelContainer(
            for: schema, configurations: [.init(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]
        )
        let workspace = Workspace(name: "Statements", hexColor: "#3B82F6")
        let other = Workspace(name: "Other", hexColor: "#10B981")
        container.mainContext.insert(workspace)
        container.mainContext.insert(other)
        try container.mainContext.save()
        return (container, workspace.id, other.id)
    }

    private func makeReview(_ rows: [HistoryImportRow], _ container: ModelContainer, _ workspaceID: UUID) throws -> HistoryImportReview {
        HistoryImportReview(
            source: .statements, rows: rows,
            snapshot: try HistoryImportService.load(workspaceID: workspaceID, container: container)
        )
    }

    private func row(
        _ id: Int, file: Int = 1, date: Date, account: String, merchant: String, amount: Decimal,
        category: String = "", disposition: HistoryImportDisposition = .ready(.purchase)
    ) -> HistoryImportRow {
        var value = HistoryImportRow(
            id: id, account: account, date: date, amount: amount, merchant: merchant, category: category,
            notes: "", tags: "", disposition: disposition, dateText: "", amountText: "", validationIssue: nil
        )
        value.statementFileName = "Statement \(file).csv"
        value.statementFileID = file
        value.statementRowNumber = id
        return value
    }

    private static func date(month: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: 2024, month: month, day: 10))!
    }
}
