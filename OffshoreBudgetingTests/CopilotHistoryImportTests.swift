import Foundation
import SwiftData
import Testing
@testable import Offshore

@MainActor
struct CopilotHistoryImportTests {
    @Test func sampleRecordsPaymentsOnceAndRecognizesEveryImportedRowOnReopen() throws {
        let (container, workspaceID) = try makeDestination()
        let review = try makeReview(container, workspaceID)
        let (items, request) = try prepare(review, assignPreset: true)
        #expect(items.filter { $0.status == .ready }.count == 6)
        #expect(items.filter { $0.status.needsAttention }.count == 1)
        #expect(items.filter { $0.entry == nil && !$0.status.needsAttention }.count == 4)

        let result = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container,
            entries: items.compactMap(\.entry), planning: request
        )
        let receipt = HistoryImportReceipt(result: result, items: items, includesPlanning: true)
        #expect(receipt.skippedCounts == [.needsClassification: 1, .pending: 1, .excludedAtSource: 1, .transfer: 2])
        #expect(result.importedCount == 6)
        #expect(result.createdCardCount == 1)
        #expect(result.createdBudgetCount == 3)
        #expect(result.appliedLimitCount == 0)
        #expect(result.createdPresetCount == 1)
        #expect(result.recordedPaymentCount == 3)
        #expect(result.upcomingBillCount == 0)

        let context = ModelContext(container)
        let budgets = try context.fetch(FetchDescriptor<Budget>())
        let august = try #require(budgets.first { month($0.startDate) == 8 })
        #expect(Set(budgets.map { month($0.startDate) }) == [6, 7, 8])
        #expect(august.cardLinks?.count == 3)
        #expect(try context.fetchCount(FetchDescriptor<BudgetCategoryLimit>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<BudgetPresetLink>()) == 3)

        let bills = try context.fetch(FetchDescriptor<PlannedExpense>())
        #expect(bills.count == 3 && bills.allSatisfy { $0.recordedImportPayee == "Cloud Storage" && $0.actualAmount == 20 })
        let expenses = try context.fetch(FetchDescriptor<VariableExpense>())
        #expect(expenses.count == 2)
        let refund = try #require(expenses.first { $0.kind == .credit })
        #expect(refund.amount == 30 && refund.category?.name == "Groceries")
        let augustExpenses = expenses.filter { month($0.transactionDate) == 8 }
        let plannedGross = bills.filter { $0.sourceBudgetID == august.id }.reduce(0) { $0 + $1.actualAmount }
        #expect(augustExpenses.reduce(plannedGross) { $0 + $1.spendingAmount() } == 100)
        #expect(augustExpenses.reduce(plannedGross) {
            $0 + SavingsMathService.variableBudgetImpactAmount(for: $1)
        } == 70)
        let income = try #require(try context.fetch(FetchDescriptor<Income>()).onlyElement)
        #expect(income.amount == 1_000 && !income.isPlanned)

        let reopened = try makeReview(container, workspaceID)
        let (repeatItems, repeatRequest) = try prepare(reopened, assignPreset: false)
        #expect(repeatItems.filter { $0.status == .possibleDuplicate }.count == 6)
        #expect(repeatItems.compactMap(\.entry).isEmpty && !repeatRequest.hasChanges)
        let repeatPlan = try #require(reopened.planning)
        let suggestion = try #require(reopened.recurringSuggestions(from: repeatItems).onlyElement)
        let preset = try #require(try context.fetch(FetchDescriptor<Preset>()).onlyElement)
        #expect(repeatPlan.presetMatch(for: suggestion, review: reopened) == .reuse(preset.id))
    }

    @Test func saveFailureRollsBackAndLeavingPresetUncheckedImportsRegularPurchases() throws {
        let (container, workspaceID) = try makeDestination()
        let review = try makeReview(container, workspaceID)
        let (items, request) = try prepare(review, assignPreset: true)

        #expect(throws: SaveFailure.self) {
            try HistoryImportService.commit(
                workspaceID: workspaceID, container: container,
                entries: items.compactMap(\.entry), planning: request
            ) { _ in throw SaveFailure() }
        }
        let afterFailure = ModelContext(container)
        let workspace = try #require(try afterFailure.fetch(FetchDescriptor<Workspace>()).onlyElement)
        #expect(try afterFailure.fetchCount(FetchDescriptor<Budget>()) == 0)
        #expect(try afterFailure.fetchCount(FetchDescriptor<Preset>()) == 0)
        #expect(try afterFailure.fetchCount(FetchDescriptor<PlannedExpense>()) == 0)
        #expect(try afterFailure.fetchCount(FetchDescriptor<VariableExpense>()) == 0)
        #expect(try afterFailure.fetchCount(FetchDescriptor<Income>()) == 0)
        #expect(try afterFailure.fetchCount(FetchDescriptor<Card>()) == 2)
        #expect(try afterFailure.fetchCount(FetchDescriptor<Offshore.Category>()) == 1)
        #expect(WorkspaceProgressService.completedSteps(in: workspace).isEmpty)

        let (retryItems, retryRequest) = try prepare(review, assignPreset: false)
        let result = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container,
            entries: retryItems.compactMap(\.entry), planning: retryRequest
        )

        #expect(result.importedCount == 6 && result.recordedPaymentCount == 0 && result.createdPresetCount == 0)
        let afterRetry = ModelContext(container)
        let expenses = try afterRetry.fetch(FetchDescriptor<VariableExpense>())
        #expect(expenses.filter { $0.descriptionText == "Cloud Storage" && $0.kind == .debit }.count == 3)
    }

    @Test func mapsSameNameAccountsByMaskAndKeepsIdenticalPurchasesWhenApproved() throws {
        let (container, workspaceID) = try makeDestination()
        let csv = """
        date,name,amount,status,excluded,type,account,account mask
        2022-08-15,Market,20,posted,false,regular,Apple Card,0420
        2022-08-15,Market,20,posted,false,regular,Apple Card,0420
        2022-08-15,Market,20,posted,false,regular,Apple Card,0850
        """
        let review = try makeReview(container, workspaceID, csv: csv)
        #expect(review.accounts.count == 2)
        #expect(Set(review.accounts.map { review.accountTitle(for: $0) }) == ["Apple Card · 0420", "Apple Card · 0850"])
        let entries = review.rows.compactMap { review.item(for: $0).entry }
        #expect(entries.count == 3)
        #expect(Set(entries.map(\.card)) == [.create("Apple Card · 0420"), .create("Apple Card · 0850")])

        let result = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container, entries: entries
        )
        #expect(result.importedCount == 3 && result.createdCardCount == 2)
        let context = ModelContext(container)
        let saved = try context.fetch(FetchDescriptor<VariableExpense>())
        #expect(saved.compactMap { $0.card?.name }.sorted() == ["Apple Card · 0420", "Apple Card · 0420", "Apple Card · 0850"])
        let secondCard = try #require(saved.first { $0.card?.name == "Apple Card · 0850" }?.card)
        let filteredCSV = csv.split(whereSeparator: \.isNewline)
            .filter { !$0.hasSuffix(",0420") }.joined(separator: "\n")
        let filtered = try makeReview(container, workspaceID, csv: filteredCSV)
        let filteredRow = try #require(filtered.rows.onlyElement)
        #expect(filtered.accountMappings[filtered.accountKey(for: filteredRow)] == .existing(secondCard.id))
        #expect(filtered.item(for: filteredRow).status == .possibleDuplicate)

        let reopened = try makeReview(container, workspaceID, csv: csv)
        #expect(reopened.rows.allSatisfy { reopened.item(for: $0).status == .possibleDuplicate })
        let kept = try #require(reopened.rows.first)
        reopened.acceptPossibleDuplicate(kept)
        let approved = reopened.rows.compactMap { reopened.item(for: $0).entry }
        #expect(approved.map(\.row.id) == [kept.id])
        let repeatResult = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container, entries: approved
        )
        #expect(repeatResult.importedCount == 1 && repeatResult.createdCardCount == 0)
    }

    @Test func budgetReviewRequiresApprovalForExistingAndOverlappingMonthsAndStaysInWorkspace() throws {
        let (container, workspaceID) = try makeDestination()
        let context = ModelContext(container)
        let workspace = try #require(try context.fetch(FetchDescriptor<Workspace>()).onlyElement)
        let groceries = try #require(try context.fetch(FetchDescriptor<Offshore.Category>()).onlyElement)
        let june = Budget(name: "Existing June", startDate: try day(6, 1), endDate: try day(6, 30), workspace: workspace)
        let july = Budget(name: "July Custom", startDate: try day(7, 9), endDate: try day(7, 22), workspace: workspace)
        let another = Workspace(name: "Work", hexColor: "#3B82F6")
        let otherAugust = Budget(name: "Work August", startDate: try day(8, 1), endDate: try day(8, 31), workspace: another)
        context.insert(june)
        context.insert(july)
        context.insert(BudgetCategoryLimit(minAmount: 25, maxAmount: 75, budget: june, category: groceries))
        context.insert(another)
        context.insert(otherAugust)
        try context.save()

        let review = try makeReview(container, workspaceID)
        let plan = try #require(review.planning)
        let juneMonth = try #require(plan.months.first { month($0.id) == 6 })
        let julyMonth = try #require(plan.months.first { month($0.id) == 7 })
        let augustMonth = try #require(plan.months.first { month($0.id) == 8 })
        #expect(juneMonth.matches.map(\.id) == [june.id])
        #expect(julyMonth.overlaps.map(\.id) == [july.id])
        #expect(augustMonth.matches.isEmpty && plan.selectedMonths == [augustMonth.id])
        plan.selectedMonths.insert(juneMonth.id)

        let (items, request) = try prepare(review, assignPreset: false)
        #expect(request.creates == 1 && request.updates == 1)
        plan.includesMonthlyBudgets = false
        let withoutBudgets = plan.request(review: review, items: items, suggestions: [])
        #expect(withoutBudgets.months.isEmpty && !withoutBudgets.hasChanges)
        plan.includesMonthlyBudgets = true
        let restored = plan.request(review: review, items: items, suggestions: [])
        #expect(restored.months.map(\.range) == request.months.map(\.range))
        let result = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container,
            entries: items.compactMap(\.entry), planning: request
        )
        #expect(result.createdBudgetCount == 1 && result.updatedBudgetCount == 1 && result.appliedLimitCount == 0)
        let refreshedContext = ModelContext(container)
        let refreshed = try refreshedContext.fetch(FetchDescriptor<Budget>())
        let existing = try #require(refreshed.first { $0.id == june.id })
        #expect(existing.name == "Existing June" && existing.cardLinks?.count == 3)
        #expect(existing.categoryLimits?.first?.minAmount == 25 && existing.categoryLimits?.first?.maxAmount == 75)
        #expect(refreshed.first { $0.id == july.id }?.cardLinks?.isEmpty != false)
        #expect(refreshed.first { $0.id == otherAugust.id }?.cardLinks?.isEmpty != false)
    }

    @Test func linkedPayeesShareOnePresetAndPendingRowsDoNotDelayUpcomingBills() throws {
        let (container, workspaceID) = try makeDestination()
        let calendar = Calendar(identifier: .gregorian)
        let thisMonth = try #require(calendar.dateInterval(of: .month, for: .now)?.start)
        let futureMonth = try #require(calendar.date(byAdding: .month, value: 1, to: thisMonth))
        let pendingDay = try #require(calendar.date(byAdding: .day, value: 24, to: futureMonth))
        let nextBillingDay = try #require(calendar.date(byAdding: .day, value: 14, to: futureMonth))
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let csv = CopilotImportTestFixture.contents
            .replacingOccurrences(of: "2022-07-15,Cloud Storage,", with: "2022-07-15,Apple Services,")
            .replacingOccurrences(of: "2022-08-15,Cloud Storage,", with: "2022-08-15,Web Subscription,") + """
        \(formatter.string(from: futureMonth)),Studio Payroll,-100,posted,,,false,,income,Checking,0051,,
        \(formatter.string(from: pendingDay)),Cloud Storage,20,pending,Cloud Storage,Services,false,,regular,Travel Visa,0812,,Cloud Storage
        """
        let review = try makeReview(container, workspaceID, csv: csv)
        let (items, request) = try prepare(review, assignPreset: true)
        let suggestion = try #require(request.presets.onlyElement)
        #expect(suggestion.title == "Cloud Storage")
        #expect(Set(suggestion.purchases.map(\.payee)) == ["Cloud Storage", "Apple Services", "Web Subscription"])
        #expect(request.latestTransactionDate == futureMonth)

        let result = try HistoryImportService.commit(
            workspaceID: workspaceID, container: container,
            entries: items.compactMap(\.entry), planning: request
        )
        #expect(result.recordedPaymentCount == 3 && result.upcomingBillCount == 1)
        let context = ModelContext(container)
        let bills = try context.fetch(FetchDescriptor<PlannedExpense>())
        #expect(bills.filter { $0.actualAmount == 0 }.map(\.expenseDate) == [nextBillingDay])
    }

    private struct SaveFailure: Error {}

    private func day(_ month: Int, _ day: Int) throws -> Date {
        try #require(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2022, month: month, day: day)))
    }

    private func month(_ date: Date) -> Int {
        Calendar(identifier: .gregorian).component(.month, from: date)
    }

    private func prepare(
        _ review: HistoryImportReview, assignPreset: Bool
    ) throws -> ([HistoryImportReview.Item], HistoryImportPlanningReview.Request) {
        let items = review.rows.map { review.item(for: $0) }
        let plan = try #require(review.planning)
        let suggestions = review.recurringSuggestions(from: items)
        plan.selectedPresets = assignPreset ? Set(suggestions.map(\.id)) : []
        return (items, plan.request(review: review, items: items, suggestions: suggestions))
    }

    private func makeReview(
        _ container: ModelContainer, _ workspaceID: UUID, csv: String = CopilotImportTestFixture.contents
    ) throws -> HistoryImportReview {
        let rows = try CopilotCSVImportParser.parse(csv: CSVParser.parse(contents: csv))
        let snapshot = try HistoryImportService.load(workspaceID: workspaceID, container: container)
        return HistoryImportReview(source: .copilot, rows: rows, snapshot: snapshot)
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
}

private extension Array {
    var onlyElement: Element? { count == 1 ? first : nil }
}
