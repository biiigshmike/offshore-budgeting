import Foundation
import SwiftData
import Testing
@testable import Offshore

@MainActor
struct MonarchImportServiceTests {
    private let headers = ["Date", "Merchant", "Amount", "Account", "Category", "Tags", "Id"]

    @Test func importsSpendingRefundAndIncomeAndPreservesKeysInWorkspaceArchive() throws {
        let container = try makeContainer()
        let workspaceID = try seedWorkspace("Personal", in: container)
        let rows = try parse([
            ["2026-11-01", "Market", "-80", "Visa", "Groceries", "", "purchase-1"],
            ["2026-11-02", "Market", "30", "Visa", "Groceries", "Refund", "refund-1"],
            ["2026-11-03", "Payment", "-50", "Checking", "Credit Card Payment", "", "payment-out"],
            ["2026-11-03", "Payment", "50", "Visa", "Credit Card Payment", "", "payment-in"],
            ["2026-11-04", "Employer", "1000", "Checking", "Paycheck", "", "income-1"]
        ])
        let entries = approvedEntries(for: rows)
        #expect(rows.filter { $0.disposition == .transfer }.count == 2)
        let receipt = try HistoryImportService.commit(workspaceID: workspaceID, container: container, entries: entries)
        #expect(receipt.importedCount == 3)
        #expect(receipt.createdCardCount == 2)
        #expect(receipt.createdCategoryCount == 1)

        let context = ModelContext(container)
        let expenses = try context.fetch(FetchDescriptor<VariableExpense>())
        let incomes = try context.fetch(FetchDescriptor<Income>())
        #expect(expenses.map { $0.spendingAmount() }.reduce(0, +) == 80)
        #expect(expenses.map(SavingsMathService.variableBudgetImpactAmount(for:)).reduce(0, +) == 50)
        #expect(expenses.first { $0.kind == .credit }?.category?.name == "Groceries")
        #expect(incomes.count == 1)
        #expect(incomes.first?.amount == 1_000)
        #expect(incomes.first?.isPlanned == false)
        #expect(incomes.first?.card?.name == "Checking")
        #expect(expenses.allSatisfy { $0.importSourceKey?.hasPrefix("monarch:v1:") == true })

        let workspace = try #require(try context.fetch(FetchDescriptor<Workspace>()).first)
        #expect(WorkspaceProgressService.completedSteps(in: workspace) == [.card, .category, .income])
        let archive = try WorkspaceExportService().exportArchive(
            for: workspace, sections: [.cards, .categories, .expenseHistory, .incomes], modelContext: context
        )
        let decoded = try WorkspaceArchiveCoding.decode(WorkspaceArchiveCoding.encode(archive))
        let restored = try WorkspaceImportService().importArchive(decoded, existingWorkspaces: [workspace], modelContext: context)
        let restoredSnapshot = try HistoryImportService.load(workspaceID: restored.id, container: container)
        #expect(restoredSnapshot.containsSourceID("purchase-1"))
        #expect(restoredSnapshot.containsSourceID("refund-1"))
        #expect(restoredSnapshot.containsSourceID("income-1"))
        #expect(!restoredSnapshot.containsSourceID("payment-out"))
        let repeatImport = try HistoryImportService.commit(workspaceID: restored.id, container: container, entries: entries)
        #expect(repeatImport.importedCount == 0)
        #expect(repeatImport.duplicateRowIDs == Set(entries.map(\.row.id)))
    }

    @Test func sourceIDsScopeToWorkspaceAndDeduplicateAcrossKindsAndInFile() throws {
        let container = try makeContainer()
        let personal = try seedWorkspace("Personal", in: container)
        let work = try seedWorkspace("Work", in: container)
        let fields = ["2026-11-01", "Employer", "100", "Checking", "Paycheck", "", "repeat"]
        let rows = try parse([fields, fields])
        let receipt = try HistoryImportService.commit(
            workspaceID: personal, container: container, entries: approvedEntries(for: rows)
        )
        #expect(receipt.importedRowIDs == [rows[0].id])
        #expect(receipt.duplicateRowIDs == [rows[1].id])

        let reclassified = HistoryImportService.Entry(
            row: rows[0], kind: .refund, card: .create("Renamed checking"), category: .create("Refunds")
        )
        let reimport = try HistoryImportService.commit(workspaceID: personal, container: container, entries: [reclassified])
        #expect(reimport.importedCount == 0)
        #expect(reimport.duplicateRowIDs == [rows[0].id])
        #expect(reimport.createdCardCount == 0)
        #expect(reimport.createdCategoryCount == 0)

        let workImport = try HistoryImportService.commit(workspaceID: work, container: container, entries: [reclassified])
        #expect(workImport.importedCount == 1)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<VariableExpense>()) == 1)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<Income>()) == 1)
    }

    @Test func noIDRepeatsRemainDistinctAndExistingMatchesRequireApproval() throws {
        let container = try makeContainer()
        let workspaceID = try seedWorkspace("Personal", in: container)
        let fields = ["2026-11-01", "Cafe", "-12.34", "Visa", "Dining", "", ""]
        let rows = try parse([fields, fields])
        let entries = approvedEntries(for: rows)
        let receipt = try HistoryImportService.commit(workspaceID: workspaceID, container: container, entries: entries)
        #expect(receipt.importedCount == 2)
        #expect(receipt.createdCardCount == 1)
        #expect(receipt.createdCategoryCount == 1)

        let snapshot = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        let card = try #require(snapshot.cards.first)
        #expect(snapshot.isPossibleDuplicate(rows[0], cardID: card.id, kind: .purchase))
        #expect(!snapshot.isPossibleDuplicate(rows[0], cardID: card.id, kind: .refund))
        let reimport = try HistoryImportService.commit(workspaceID: workspaceID, container: container, entries: entries)
        #expect(reimport.possibleDuplicateRowIDs == Set(rows.map(\.id)))
        #expect(reimport.importedCount == 0)

        var approvedRepeat = entries[1]
        approvedRepeat.acceptsPossibleDuplicate = true
        let confirmed = try HistoryImportService.commit(workspaceID: workspaceID, container: container, entries: [approvedRepeat])
        #expect(confirmed.importedCount == 1)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<VariableExpense>()) == 3)
    }

    @Test func ynabReviewPreservesTotalsAndOffersLikelyDuplicatesOnReopen() throws {
        let container = try makeContainer()
        let workspaceID = try seedWorkspace("Personal", in: container)
        let context = ModelContext(container)
        let workspace = try #require(try context.fetch(FetchDescriptor<Workspace>()).first)
        let checking = Card(name: "Checking", workspace: workspace)
        let appleCard = Card(name: "Apple Card", workspace: workspace)
        let groceries = Offshore.Category(name: "Groceries", hexColor: "#3B82F6", workspace: workspace)
        let household = Offshore.Category(name: "Household", hexColor: "#3B82F6", workspace: workspace)
        context.insert(checking)
        context.insert(appleCard)
        context.insert(groceries)
        context.insert(household)
        try context.save()

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-Register.csv")
        defer { try? FileManager.default.removeItem(at: url) }
        let register = """
        Account,Date,Payee,Category Group,Category,Memo,Outflow,Inflow,Cleared
        Apple Card,2026-11-24,Market,Everyday,Groceries,,80,0,Cleared
        Apple Card,2026-11-25,Market,Everyday,Groceries,Refund,0,30,Cleared
        Travel Visa,2026-11-25,General Store,Everyday,Household,Split (1/2) Dishes,20,0,Cleared
        Travel Visa,2026-11-25,General Store,Trips,Household,Split (2/2) Supplies,40,0,Cleared
        Checking,2026-11-26,Acme Studio,Inflow,Ready to Assign,,0,1000,Cleared
        Checking,2026-11-27,Payment : Apple Card,,,,50,0,Cleared
        Apple Card,2026-11-27,Payment : Checking,,,,0,50,Cleared
        Checking,2026-11-20,Starting Balance,Inflow,Ready to Assign,,0,2500,Reconciled
        """
        try register.write(to: url, atomically: true, encoding: .utf8)
        let rows = try YNABRegisterImportParser.parse(url: url)
        let snapshot = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        let review = HistoryImportReview(source: .ynab, rows: rows, snapshot: snapshot)
        #expect(review.accountMappings["Checking"] == .existing(checking.id))
        #expect(review.accountMappings["Apple Card"] == .existing(appleCard.id))
        #expect(review.accountMappings["Travel Visa"] == .create)
        #expect(Set(review.categories.map(\.title)) == ["Everyday / Groceries", "Everyday / Household", "Trips / Household"])
        #expect(review.categoryMappings[HistoryImportReview.SourceCategory(row: rows[0])] == .existing(groceries.id))
        #expect(review.item(for: rows[4]).status == .needsClassification)
        #expect(rows.map { review.item(for: $0) }.filter { $0.status == .ready }.count == 4)

        review.setKind(.income, for: rows[4])
        let items = rows.map { review.item(for: $0) }
        let saved = try HistoryImportService.commit(
            source: .ynab, workspaceID: workspaceID, container: container, entries: items.compactMap(\.entry)
        )
        let receipt = HistoryImportReceipt(result: saved, items: items)
        #expect(receipt.importedCount == 5)
        #expect(receipt.skippedCounts == [.transfer: 2, .openingBalance: 1])
        #expect(receipt.createdCardCount == 1)
        #expect(receipt.createdCategoryCount == 2)
        let verify = ModelContext(container)
        let expenses = try verify.fetch(FetchDescriptor<VariableExpense>())
        #expect(expenses.map { $0.spendingAmount() }.reduce(0, +) == 140)
        #expect(expenses.map(SavingsMathService.variableBudgetImpactAmount(for:)).reduce(0, +) == 110)
        #expect(expenses.first { $0.kind == .credit }?.category?.id == groceries.id)
        #expect(Set(expenses.compactMap { $0.category?.name }) == ["Groceries", "Everyday / Household", "Trips / Household"])
        #expect(expenses.allSatisfy { $0.importSourceKey == nil })
        let income = try #require(try verify.fetch(FetchDescriptor<Income>()).first)
        #expect(income.amount == 1_000)
        #expect(income.isPlanned == false)
        #expect(income.importSourceKey == nil)

        let reopened = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        let repeatReview = HistoryImportReview(source: .ynab, rows: rows, snapshot: reopened)
        #expect(rows.prefix(4).allSatisfy { repeatReview.item(for: $0).status == .possibleDuplicate })
        #expect(repeatReview.item(for: rows[4]).status == .needsClassification)
        repeatReview.setKind(.income, for: rows[4])
        #expect(repeatReview.item(for: rows[4]).status == .possibleDuplicate)
        #expect(rows.compactMap { repeatReview.item(for: $0).entry }.isEmpty)

        repeatReview.acceptPossibleDuplicate(rows[0])
        let repeatEntry = try #require(repeatReview.item(for: rows[0]).entry)
        #expect(repeatEntry.acceptsPossibleDuplicate)
        let repeatReceipt = try HistoryImportService.commit(
            source: .ynab, workspaceID: workspaceID, container: container, entries: [repeatEntry]
        )
        #expect(repeatReceipt.importedCount == 1)
    }

    @Test func failedSavePreservesExistingHistoryAndAllowsRetry() throws {
        enum TestError: Error { case failedToSave }
        let container = try makeContainer()
        let workspaceID = try seedWorkspace("Personal", in: container)
        let seedContext = ModelContext(container)
        let workspace = try #require(try seedContext.fetch(FetchDescriptor<Workspace>()).first)
        let card = Card(name: "Existing card", workspace: workspace)
        let existing = VariableExpense(
            descriptionText: "Before import", amount: 3.45, transactionDate: .now, workspace: workspace, card: card
        )
        seedContext.insert(card)
        seedContext.insert(existing)
        try seedContext.save()
        let existingID = existing.id

        let entries = approvedEntries(for: try parse([
            ["2026-11-01", "Market", "-80", "Visa", "Groceries", "", "purchase"],
            ["2026-11-02", "Employer", "1000", "Checking", "Paycheck", "", "paycheck"]
        ]))
        #expect(throws: TestError.self) {
            try HistoryImportService.commit(workspaceID: workspaceID, container: container, entries: entries) {
                _ in throw TestError.failedToSave
            }
        }
        let context = ModelContext(container)
        let persisted = try #require(try context.fetch(FetchDescriptor<Workspace>()).first)
        #expect(WorkspaceProgressService.completedSteps(in: persisted).isEmpty)
        #expect(try context.fetch(FetchDescriptor<VariableExpense>()).map(\.id) == [existingID])
        #expect(try context.fetchCount(FetchDescriptor<Card>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<Offshore.Category>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Income>()) == 0)
        let receipt = try HistoryImportService.commit(workspaceID: workspaceID, container: container, entries: entries)
        #expect(receipt.importedCount == 2)
    }

    @Test func rejectsMappingsToAnotherWorkspace() throws {
        let container = try makeContainer()
        let workspaceID = try seedWorkspace("Personal", in: container)
        let workID = try seedWorkspace("Work", in: container)
        let context = ModelContext(container)
        let work = try #require(try context.fetch(FetchDescriptor<Workspace>(predicate: #Predicate { $0.id == workID })).first)
        let card = Card(name: "Work card", workspace: work)
        context.insert(card)
        try context.save()
        let row = try #require(parse([["2026-11-01", "Market", "-80", "Visa", "Groceries", "", "purchase"]]).first)
        let entry = HistoryImportService.Entry(row: row, kind: .purchase, card: .existing(card.id), category: nil)
        #expect(throws: HistoryImportService.ImportError.self) {
            try HistoryImportService.commit(workspaceID: workspaceID, container: container, entries: [entry])
        }
        #expect(try context.fetchCount(FetchDescriptor<VariableExpense>()) == 0)
    }

    @Test func importSourceKeySurvivesReopeningPersistentStore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Monarch.store")
        let workspaceID = try seedFile(at: url)
        let reopened = try makeContainer(at: url)
        let snapshot = try HistoryImportService.load(workspaceID: workspaceID, container: reopened)
        #expect(snapshot.containsSourceID("persisted-purchase"))
        #expect(snapshot.containsSourceID("persisted-income"))
    }

    private func parse(_ rows: [[String]]) throws -> [HistoryImportRow] {
        try MonarchCSVImportParser.parse(csv: ParsedCSV(headers: headers, rows: rows))
    }

    private func approvedEntries(for rows: [HistoryImportRow]) -> [HistoryImportService.Entry] {
        rows.compactMap { row in
            guard case .ready(let kind) = row.disposition else { return nil }
            return HistoryImportService.Entry(
                row: row,
                kind: kind,
                card: .create(row.account),
                category: kind == .income || row.category.isEmpty ? nil : .create(row.category)
            )
        }
    }

    private func seedFile(at url: URL) throws -> UUID {
        let container = try makeContainer(at: url)
        let workspaceID = try seedWorkspace("Personal", in: container)
        let entries = approvedEntries(for: try parse([
            ["2026-11-01", "Market", "-80", "Visa", "Groceries", "", "persisted-purchase"],
            ["2026-11-02", "Employer", "1000", "Checking", "Paycheck", "", "persisted-income"]
        ]))
        _ = try HistoryImportService.commit(workspaceID: workspaceID, container: container, entries: entries)
        return workspaceID
    }

    private func seedWorkspace(_ name: String, in container: ModelContainer) throws -> UUID {
        let context = ModelContext(container)
        let workspace = Workspace(name: name, hexColor: "#3B82F6")
        context.insert(workspace)
        try context.save()
        return workspace.id
    }

    private func makeContainer(at url: URL? = nil) throws -> ModelContainer {
        let schema = Schema([
            Workspace.self, Budget.self, BudgetCategoryLimit.self, Card.self, BudgetCardLink.self,
            BudgetPresetLink.self, Offshore.Category.self, Preset.self, PlannedExpense.self,
            VariableExpense.self, AllocationAccount.self, ExpenseAllocation.self, AllocationSettlement.self,
            SavingsAccount.self, SavingsLedgerEntry.self, ImportMerchantRule.self, AssistantAliasRule.self,
            MarinaChatSession.self, IncomeSeries.self, Income.self
        ])
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
