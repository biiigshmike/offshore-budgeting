import CoreGraphics
import CoreText
import Foundation
import SwiftData
import Testing
@testable import Offshore

@MainActor
struct StatementHistoryReviewTests {
    @Test func mixedBatchBuildsOnlyTheSelectedWorkspaceAndCanRetryASave() throws {
        let (container, workspaceID, otherWorkspaceID) = try makeDestination()
        let context = ModelContext(container)
        let other = try #require(try context.fetch(FetchDescriptor<Workspace>()).first { $0.id == otherWorkspaceID })
        let otherCard = Card(name: "Visa", workspace: other)
        let otherPurchase = VariableExpense(
            descriptionText: "Bakery", amount: 14,
            transactionDate: try #require(Calendar.current.date(from: DateComponents(year: 2022, month: 8, day: 16))),
            workspace: other, card: otherCard
        )
        context.insert(otherCard)
        context.insert(otherPurchase)
        try context.save()

        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let csv = try readCSV("""
        Date,Account,Description,Amount,Category,Type
        2022-06-15,Visa,Cloud Storage,-20,Subscriptions,Purchase
        2022-07-15,Visa,Cloud Storage,-20,Subscriptions,Purchase
        2022-08-15,Visa,Cloud Storage,-20,Subscriptions,Purchase
        2022-08-16,Visa,Bakery,-14,Groceries,Purchase
        2022-08-17,Visa,Bakery,8,Groceries,Refund
        2022-08-18,Checking,Payday,375,,Income
        2022-09-19,Checking,Unexpected Deposit,45,,
        """, id: 0, directory: directory)
        let pdfURL = directory.appending(path: "Card Statement.pdf")
        try writePDF("08/19/2022 Museum Shop 15.00", to: pdfURL)
        let pdf = StatementHistoryImportFile.read(pdfURL, id: 1)
        let brokenURL = directory.appending(path: "Unreadable.pdf")
        try Data("Unreadable document".utf8).write(to: brokenURL)
        let broken = StatementHistoryImportFile.read(brokenURL, id: 2)
        guard case .failed = broken.result else {
            Issue.record("Expected the invalid PDF to be reported as unreadable")
            return
        }

        let snapshot = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        let review = HistoryImportReview(statementFiles: [csv, pdf, broken], snapshot: snapshot)
        #expect(review.accounts.count == 3)
        #expect(Set(review.items.map(\.id)).count == 8)
        let bakeryAccount = try #require(review.rows.first { $0.merchant == "Bakery" }).account
        let bakeryKey = try #require(review.accounts.first { review.accountTitle(for: $0) == bakeryAccount })
        #expect(review.accountMappings[bakeryKey] == .create)
        #expect(review.proposedCardNames == ["Checking", "Visa"])
        let museum = try #require(review.items.first { $0.row.statement?.fileID == pdf.id }?.row)
        #expect(review.items.first { $0.id == museum.id }?.status == .needsAccount)
        review.setAccountMapping(.namedCard("Visa"), for: review.accountKey(for: museum))
        review.setPurchaseSign(.positive, for: pdf.id)

        let items = review.items
        let entries = items.compactMap(\.entry)
        #expect(entries.count == 7)
        #expect(entries.first { $0.row.id == museum.id }?.row.amount == -15)
        #expect(items.filter { $0.status == .needsClassification }.map(\.row.merchant) == ["Unexpected Deposit"])
        let plan = try #require(review.planning)
        let suggestions = review.recurringSuggestions(from: items)
        let recurring = try #require(suggestions.first)
        #expect(suggestions.count == 1 && recurring.title == "Cloud Storage")
        #expect(plan.request(review: review, items: items, suggestions: suggestions).presets.isEmpty)
        plan.selectedPresets.insert(recurring.id)
        let request = plan.request(review: review, items: items, suggestions: suggestions)
        #expect(request.creates == 3 && request.limitCount == 0)
        #expect(request.presets.map(\.id) == [recurring.id])

        #expect(throws: SaveFailure.self) {
            try HistoryImportService.commit(
                workspaceID: workspaceID, container: container, entries: entries,
                planning: request, history: (.statements, items)
            ) { _ in throw SaveFailure() }
        }
        let afterFailure = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        #expect(afterFailure.cards.isEmpty && afterFailure.categories.isEmpty)
        #expect(afterFailure.budgets.isEmpty && afterFailure.presets.isEmpty)
        let unsaved = ModelContext(container)
        #expect(try unsaved.fetchCount(FetchDescriptor<VariableExpense>()) == 1)
        #expect(try unsaved.fetchCount(FetchDescriptor<Income>()) == 0)
        #expect(try unsaved.fetchCount(FetchDescriptor<WorkspaceImportRecord>()) == 0)

        let result = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container, entries: entries,
            planning: request, history: (.statements, items)
        )
        #expect(result.importedCount == 7 && result.createdCardCount == 2 && result.createdCategoryCount == 2)
        #expect(result.createdBudgetCount == 3 && result.createdPresetCount == 1)
        #expect(result.recordedPaymentCount == 3)

        let saved = ModelContext(container)
        let record = try #require(try saved.fetch(FetchDescriptor<WorkspaceImportRecord>()).first)
        #expect(record.workspace?.id == workspaceID)
        guard case .transactions(.statements, let receipt)? = record.details else {
            Issue.record("Expected a saved statement import receipt")
            return
        }
        #expect(receipt.importedCount == 7 && receipt.includesPlanning)
        #expect(receipt.skippedCounts == [.needsClassification: 1])
        let expenses = try saved.fetch(FetchDescriptor<VariableExpense>())
        let purchase = try #require(expenses.first { $0.descriptionText == "Museum Shop" })
        let bakery = try #require(expenses.first { $0.descriptionText == "Bakery" && $0.kind == .credit })
        #expect(purchase.workspace?.id == workspaceID && purchase.category == nil)
        #expect(purchase.card?.id == bakery.card?.id && bakery.category?.name == "Groceries")
        #expect(expenses.filter { $0.workspace?.id == otherWorkspaceID }.map(\.id) == [otherPurchase.id])
        let income = try #require(try saved.fetch(FetchDescriptor<Income>()).first)
        #expect(income.workspace?.id == workspaceID && income.card?.name == "Checking" && !income.isPlanned)
    }

    @Test func duplicatesAcrossFilesAndSavedHistoryRequireApprovalWhileSameFileRowsCanRepeat() throws {
        let (container, workspaceID, _) = try makeDestination()
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let transaction = "2022-06-15,Market,-20"
        let csv = "Date,Description,Amount\n\(transaction)"
        let first = try readCSV(csv + "\n" + transaction, id: 0, directory: directory)
        let second = try readCSV(csv, id: 1, directory: directory)
        let snapshot = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        let review = HistoryImportReview(statementFiles: [first, second], snapshot: snapshot)
        for account in review.accounts {
            review.setAccountMapping(.namedCard("Daily Card"), for: account)
        }
        review.setPurchaseSign(.negative, for: first.id)
        review.setPurchaseSign(.negative, for: second.id)

        #expect(review.items.filter { $0.status == .ready }.count == 2)
        let duplicate = try #require(review.items.first { $0.status == .possibleDuplicate })
        #expect(duplicate.row.statement?.fileID == second.id)
        review.acceptPossibleDuplicate(duplicate.row)
        #expect(review.items.first { $0.id == duplicate.id }?.entry?.acceptsPossibleDuplicate == true)
        let result = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container, entries: review.items.compactMap(\.entry)
        )
        #expect(result.createdCardCount == 1 && result.importedCount == 3)

        let updated = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        let reopened = HistoryImportReview(statementFiles: [first, second], snapshot: updated)
        let card = try #require(updated.cards.first)
        for account in reopened.accounts {
            reopened.setAccountMapping(.existing(card.id), for: account)
        }
        reopened.setPurchaseSign(.negative, for: first.id)
        reopened.setPurchaseSign(.negative, for: second.id)
        #expect(reopened.items.allSatisfy { $0.status == .possibleDuplicate })
        let kept = try #require(reopened.items.first)
        reopened.acceptPossibleDuplicate(kept.row)
        #expect(reopened.items.compactMap(\.entry).map(\.row.id) == [kept.id])
    }

    @Test func ambiguousDateAndTransactionTypeCanBeReviewChoicesWithoutSaving() throws {
        let (container, workspaceID, _) = try makeDestination()
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = try readCSV("""
        Date,Account,Description,Amount
        03/04/2022,Checking,Deposit,-20
        """, id: 0, directory: directory)
        guard case .needsDateOrder = file.result else {
            Issue.record("Expected the CSV to request a date order")
            return
        }
        let resolved = StatementHistoryImportFile.read(file.url, id: file.id, dateOrder: .dayMonthYear)
        let other = try readCSV("""
        Date,Description,Amount,Category
        2022-05-15,Market,-15,Groceries
        """, id: 1, directory: directory)
        let snapshot = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        let previous = HistoryImportReview(statementFiles: [file, other], snapshot: snapshot)
        let market = try #require(previous.rows.first)
        previous.setAccountMapping(.namedCard("Daily Card"), for: previous.accountKey(for: market))
        previous.setPurchaseSign(.negative, for: other.id)
        previous.setCategoryMapping(.skip, for: .init(row: market))
        previous.planning?.includesMonthlyBudgets = false

        let review = HistoryImportReview(statementFiles: [resolved, other], snapshot: snapshot)
        review.retainStatementSelections(from: previous)
        let retained = try #require(review.items.first { $0.id == market.id }?.entry)
        #expect(retained.card == .create("Daily Card") && retained.category == nil)
        #expect(review.planning?.includesMonthlyBudgets == false)

        let item = try #require(review.items.first { $0.row.statement?.fileID == file.id })
        let date = try #require(item.row.date)
        #expect(Calendar.current.component(.month, from: date) == 4)
        #expect(Calendar.current.component(.day, from: date) == 3)
        review.setPurchaseSign(.negative, for: file.id)
        #expect(review.items.first?.status == .needsClassification)
        review.setKind(.income, for: item.row)
        #expect(review.items.first?.entry?.row.amount == 20)

        let context = ModelContext(container)
        #expect(try context.fetchCount(FetchDescriptor<Card>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Income>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<WorkspaceImportRecord>()) == 0)
    }

    private struct SaveFailure: Error {}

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
        try context.save()
        return (container, workspace.id, other.id)
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }

    private func readCSV(_ contents: String, id: Int, directory: URL) throws -> StatementHistoryImportFile {
        let url = directory.appending(path: "Report \(id + 1).csv")
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return StatementHistoryImportFile.read(url, id: id)
    }

    private func writePDF(_ text: String, to url: URL) throws {
        var bounds = CGRect(x: 0, y: 0, width: 500, height: 300)
        let context = try #require(CGContext(url as CFURL, mediaBox: &bounds, nil))
        let font = CTFontCreateWithName("Helvetica" as CFString, 12, nil)
        let attributedText = NSAttributedString(
            string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
        )
        context.beginPDFPage(nil)
        context.textPosition = CGPoint(x: 40, y: 260)
        CTLineDraw(CTLineCreateWithAttributedString(attributedText), context)
        context.endPDFPage()
        context.closePDF()
    }
}
