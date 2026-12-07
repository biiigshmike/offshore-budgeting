import Foundation
import SwiftData

@MainActor
enum HistoryImportService {
    struct Destination: Identifiable, Hashable {
        let id: UUID
        let name: String
    }

    enum Target: Hashable {
        case existing(UUID)
        case create(String)
    }

    struct Entry {
        let row: HistoryImportRow
        let kind: HistoryImportKind
        let card: Target
        let category: Target?
        var acceptsPossibleDuplicate = false
    }

    struct StatementFingerprint: Hashable {
        let card: Target
        let day: Date
        let cents: Decimal
        let merchant: String
        let kind: HistoryImportKind

        init?(_ entry: Entry) {
            guard let date = entry.row.date, let amount = entry.row.amount, !amount.isNaN else { return nil }
            switch entry.card {
            case .existing:
                card = entry.card
            case .create(let name):
                card = .create(HistoryImportService.normalizedName(name))
            }
            day = Calendar.current.startOfDay(for: date)
            var magnitude = abs(amount)
            var rounded = Decimal.zero
            NSDecimalRound(&rounded, &magnitude, 2, .plain)
            cents = rounded
            merchant = MerchantNormalizer.normalizeKey(entry.row.merchant)
            kind = entry.kind
        }
    }

    struct Receipt {
        fileprivate(set) var importedRowIDs: Set<Int> = []
        fileprivate(set) var possibleDuplicateRowIDs: Set<Int> = []
        fileprivate(set) var createdCardCount = 0
        fileprivate(set) var createdCategoryCount = 0
        fileprivate(set) var cardCount = 0
        fileprivate(set) var categoryCount = 0

        fileprivate(set) var createdBudgetCount = 0
        fileprivate(set) var updatedBudgetCount = 0
        fileprivate(set) var appliedLimitCount = 0
        fileprivate(set) var createdPresetCount = 0
        fileprivate(set) var recordedPaymentCount = 0
        fileprivate(set) var upcomingBillCount = 0
        fileprivate(set) var recurringFallbacks: [String: Int] = [:]

        var importedCount: Int { importedRowIDs.count }
        var didSave: Bool { importedCount > 0 || createdBudgetCount > 0 || updatedBudgetCount > 0
            || createdPresetCount > 0 || upcomingBillCount > 0 }
    }

    struct Snapshot {
        let cards: [Destination]
        let categories: [Destination]
        let archivedCategoryNames: Set<String>
        let budgets: [HistoryImportPlanningReview.BudgetSnapshot]
        let presets: [HistoryImportRecurringPresets.PresetDetails]
        fileprivate let recordedPayments: Set<HistoricalFingerprint>
        fileprivate let plannedOccurrences: Set<HistoricalFingerprint>
        fileprivate let history: [HistoricalFingerprint: Set<HistoryImportKind>]

        func hasMatchingBill(cardID: UUID, date: Date, amount: Decimal, payee: String) -> Bool {
            guard let fingerprint = HistoricalFingerprint(
                cardID: cardID, date: date, amount: NSDecimalNumber(decimal: amount).doubleValue, merchant: payee
            ) else { return false }
            return history[fingerprint]?.contains(.purchase) == true
                || recordedPayments.contains(fingerprint) || plannedOccurrences.contains(fingerprint)
        }

        @MainActor
        func isPossibleDuplicate(
            _ row: HistoryImportRow,
            cardID: UUID,
            kind: HistoryImportKind
        ) -> Bool {
            guard let date = row.date, let amount = row.amount else { return false }
            let descriptions = row.hasHistoryNote ? [row.merchant, row.historyText] : [row.merchant]
            return descriptions.contains { description in
                guard let fingerprint = HistoricalFingerprint(
                      cardID: cardID,
                      date: date,
                      amount: NSDecimalNumber(decimal: amount).doubleValue,
                      merchant: description
                ) else { return false }
                return history[fingerprint]?.contains(kind) == true
                    || (kind == .purchase && recordedPayments.contains(fingerprint))
            }
        }
    }

    enum ImportError: LocalizedError {
        case workspaceUnavailable
        case destinationUnavailable
        case invalidName
        case ambiguousName(String)
        case archivedCategory(String)
        case invalidRow
        case budgetPreviewChanged

        var errorDescription: String? {
            switch self {
            case .workspaceUnavailable:
                String(localized: "The destination workspace is no longer available.")
            case .destinationUnavailable:
                String(localized: "A destination card or category is no longer available. Review the mappings and try again.")
            case .invalidName:
                String(localized: "Enter a name for each card or category you want to create.")
            case .ambiguousName(let name):
                String(localized: "More than one item is named “\(name)”. Choose an existing item or use a different name.")
            case .archivedCategory(let name):
                String(localized: "“\(name)” is archived. Choose another category or use a different name.")
            case .budgetPreviewChanged:
                String(localized: "Budget information changed. Choose the export again to review the latest budgets and limits.")
            case .invalidRow:
                String(localized: "An approved row has incomplete details or an amount that conflicts with its transaction type.")
            }
        }
    }

    static func load(workspaceID: UUID, container: ModelContainer) throws -> Snapshot {
        try WorkspaceData(workspaceID: workspaceID, container: container).snapshot
    }

    static func commit(
        workspaceID: UUID,
        container: ModelContainer,
        entries: [Entry],
        planning: HistoryImportPlanningReview.Request? = nil,
        history: (source: HistoryImportSource, items: [HistoryImportReview.Item])? = nil,
        persist: (ModelContext) throws -> Void = { try $0.save() }
    ) throws -> Receipt {
        var data = try WorkspaceData(workspaceID: workspaceID, container: container)
        let snapshot = data.snapshot
        var usedCards: Set<UUID> = []
        var usedCategories: Set<UUID> = []
        var completedSteps: Set<WorkspaceProgressStep> = []
        var receipt = Receipt()
        var expenses: [ResolvedExpense] = []
        var statementFingerprints: Set<StatementFingerprint> = []
        var statementCardsByMonth: [Date: [UUID: Card]] = [:]
        var latestImportedDate: Date?

        if let planning, planning.expectedBudgets != snapshot.budgets {
            throw ImportError.budgetPreviewChanged
        }

        for entry in entries {
            let row = entry.row

            guard let date = row.date, let signedAmount = row.amount,
                  row.disposition.allowsImport,
                  !row.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw ImportError.invalidRow }
            let amount = NSDecimalNumber(decimal: signedAmount).doubleValue
            guard amount.isFinite, entry.kind == .purchase ? amount < 0 : amount > 0 else {
                throw ImportError.invalidRow
            }

            let existingCard = try data.cards.existing(for: entry.card)
            if let existingCard,
               !entry.acceptsPossibleDuplicate,
               snapshot.isPossibleDuplicate(row, cardID: existingCard.id, kind: entry.kind) {
                receipt.possibleDuplicateRowIDs.insert(row.id)
                continue
            }
            if row.statementFileID != nil, let fingerprint = StatementFingerprint(entry),
               !statementFingerprints.insert(fingerprint).inserted, !entry.acceptsPossibleDuplicate {
                receipt.possibleDuplicateRowIDs.insert(row.id)
                continue
            }

            let card: Card
            if let existingCard {
                card = existingCard
            } else {
                let name = try creationName(entry.card)
                card = Card(
                    name: name,
                    theme: CardThemeOption.ruby.rawValue,
                    effect: CardEffectOption.plastic.rawValue,
                    workspace: data.workspace
                )
                data.context.insert(card)
                data.cards.add(card, id: card.id, name: name)
                receipt.createdCardCount += 1
            }

            switch entry.kind {
            case .income:
                let income = Income(
                    source: row.historyText,
                    amount: amount,
                    date: date,
                    isPlanned: false,
                    workspace: data.workspace,
                    card: card
                )
                data.context.insert(income)
                completedSteps.insert(.income)
            case .purchase, .refund:
                let category = try entry.category.map { try resolveCategory($0, data: &data, receipt: &receipt) }
                expenses.append(ResolvedExpense(
                    entry: entry, card: card, category: category, amount: abs(amount), date: date
                ))
                if let category {
                    usedCategories.insert(category.id)
                    completedSteps.insert(.category)
                }
            }

            usedCards.insert(card.id)
            if let planning, planning.isStatementImport {
                let month = BudgetingPeriod.monthly.defaultRange(containing: date, calendar: planning.calendar).start
                statementCardsByMonth[month, default: [:]][card.id] = card
                latestImportedDate = max(latestImportedDate ?? date, date)
            }
            completedSteps.insert(.card)
            receipt.importedRowIDs.insert(row.id)
        }

        var recordedRowIDs: Set<Int> = []
        if let planning {
            let budgets = try applyBudgets(
                planning, statementCardsByMonth: statementCardsByMonth, data: &data, receipt: &receipt
            )
            let approvedPayments = expenses.filter { !$0.entry.acceptsPossibleDuplicate }.map(\.entry)
            let suggestions: [HistoryImportRecurringPresets.Suggestion]
            if planning.isStatementImport {
                let selectedIDs = Set(planning.presets.map(\.id))
                suggestions = HistoryImportRecurringPresets.suggestions(from: approvedPayments, calendar: planning.calendar)
                    .filter { selectedIDs.contains($0.id) }
            } else {
                suggestions = planning.presets
            }
            let resolvedPresets = try suggestions.compactMap { suggestion -> HistoryImportRecurringPresets.ResolvedSuggestion? in
                guard let card = try data.cards.existing(for: suggestion.card) else { return nil }
                let category = try suggestion.category.flatMap { try data.categories.existing(for: $0) }
                guard suggestion.category == nil || category != nil else { return nil }
                return .init(suggestion: suggestion, card: card, category: category)
            }
            let approvedPaymentIDs = Set(approvedPayments.map(\.row.id))
            let recurring = try HistoryImportRecurringPresets.stage(
                resolvedPresets, approvedBudgetIDs: budgets, approvedRowIDs: approvedPaymentIDs,
                in: data.workspace, latestTransactionDate: planning.isStatementImport ? latestImportedDate : planning.latestTransactionDate,
                today: max(planning.previewDate, .now), calendar: planning.calendar, modelContext: data.context
            )
            recordedRowIDs = recurring.recordedRowIDs
            receipt.createdPresetCount = recurring.createdPresetCount
            receipt.recordedPaymentCount = recordedRowIDs.count
            receipt.upcomingBillCount = recurring.upcomingCount
            receipt.recurringFallbacks = Dictionary(grouping: recurring.fallbackByRowID.values, by: \.title).mapValues(\.count)
            if receipt.createdBudgetCount > 0 { completedSteps.insert(.budget) }
            if receipt.createdPresetCount > 0 { completedSteps.insert(.preset) }
            if receipt.createdCategoryCount > 0 { completedSteps.insert(.category) }
        }

        for item in expenses where !recordedRowIDs.contains(item.entry.row.id) {
            let expense = VariableExpense(
                descriptionText: item.entry.row.historyText,
                amount: item.amount,
                kindRaw: (item.entry.kind == .refund ? VariableExpenseKind.credit : .debit).rawValue,
                transactionDate: item.date,
                workspace: data.workspace,
                card: item.card,
                category: item.category
            )
            data.context.insert(expense)
        }

        receipt.cardCount = usedCards.count
        receipt.categoryCount = usedCategories.count
        if receipt.didSave {
            if let history {
                let summary = HistoryImportReceipt(result: receipt, items: history.items, includesPlanning: planning != nil)
                data.context.insert(try WorkspaceImportRecord(
                    details: .transactions(history.source, summary),
                    workspace: data.workspace
                ))
            }
            try WorkspaceProgressService.saveCompleting(completedSteps, in: data.workspace) {
                try persist(data.context)
            }
        }
        return receipt
    }

    private struct ResolvedExpense {
        let entry: Entry
        let card: Card
        let category: Category?
        let amount: Double
        let date: Date
    }

    private static func resolveCategory(_ target: Target, data: inout WorkspaceData, receipt: inout Receipt) throws -> Category {
        if let category = try data.categories.existing(for: target) {
            guard !category.isArchived else { throw ImportError.archivedCategory(category.name) }
            return category
        }
        let name = try creationName(target)
        let category = Category(name: name, hexColor: "#3B82F6", workspace: data.workspace)
        data.context.insert(category)
        data.categories.add(category, id: category.id, name: name)
        receipt.createdCategoryCount += 1
        return category
    }

    private static func applyBudgets(
        _ request: HistoryImportPlanningReview.Request, statementCardsByMonth: [Date: [UUID: Card]],
        data: inout WorkspaceData, receipt: inout Receipt
    ) throws -> Set<UUID> {
        guard Set(request.months.map(\.range)).count == request.months.count else { throw ImportError.budgetPreviewChanged }
        let cards = request.isStatementImport ? [] : try request.cardTargets.compactMap { try data.cards.existing(for: $0) }
        let providerCards = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var usedNames = Set(data.budgets.map { normalizedName($0.name) })
        var processed: Set<UUID> = []
        for month in request.months {
            let defaults = BudgetingPeriod.monthly.defaultRange(containing: month.range.lowerBound, calendar: request.calendar)
            guard month.range.lowerBound == defaults.start, month.range.upperBound == defaults.end else {
                throw ImportError.budgetPreviewChanged
            }
            let cardsByID: [UUID: Card]
            if request.isStatementImport {
                guard let importedCards = statementCardsByMonth[month.range.lowerBound], !importedCards.isEmpty else { continue }
                cardsByID = importedCards
            } else {
                cardsByID = providerCards
            }
            let budget: Budget
            if let id = month.budgetID {
                guard let existing = data.budgets.first(where: { $0.id == id }),
                      HistoryImportPlanningReview.BudgetSnapshot(existing).range == month.range else {
                    throw ImportError.budgetPreviewChanged
                }
                budget = existing
            } else {
                guard !data.snapshot.budgets.contains(where: { $0.range == month.range }) else {
                    throw ImportError.budgetPreviewChanged
                }
                let base = BudgetNameSuggestion.suggestedName(
                    start: month.range.lowerBound, end: month.range.upperBound, calendar: request.calendar
                )
                var name = base
                var suffix = 2
                while !usedNames.insert(normalizedName(name)).inserted {
                    name = "\(base) (\(suffix))"
                    suffix += 1
                }
                budget = Budget(name: name, startDate: month.range.lowerBound, endDate: month.range.upperBound, workspace: data.workspace)
                data.context.insert(budget)
                receipt.createdBudgetCount += 1
            }

            let existingCards = BudgetPlannedExpenseStore.linkedCardIDs(for: budget)
            let missingCardIDs = Set(cardsByID.keys).subtracting(existingCards)
            for id in missingCardIDs {
                data.context.insert(BudgetCardLink(budget: budget, card: cardsByID[id]))
            }

            var changed = !missingCardIDs.isEmpty
            var seenCategories: Set<UUID> = []
            let currentGoals = Dictionary(grouping: budget.categoryLimits ?? []) { $0.category?.id }
            for limit in request.isStatementImport ? [] : month.limits {
                guard let target = limit.target, limit.reason == nil, limit.amount.isFinite, limit.amount > 0 else {
                    throw ImportError.budgetPreviewChanged
                }
                let category = try resolveCategory(target, data: &data, receipt: &receipt)
                let prior = currentGoals[category.id] ?? []
                let current = prior.first
                guard seenCategories.insert(category.id).inserted, prior.count <= 1,
                      (current?.minAmount ?? 0) <= limit.amount else {
                    throw ImportError.budgetPreviewChanged
                }
                guard current?.maxAmount != limit.amount else { continue }
                if let current {
                    current.maxAmount = limit.amount
                } else {
                    data.context.insert(BudgetCategoryLimit(maxAmount: limit.amount, budget: budget, category: category))
                }
                receipt.appliedLimitCount += 1
                changed = true
            }
            if month.budgetID != nil, changed { receipt.updatedBudgetCount += 1 }
            processed.insert(budget.id)
        }
        return processed
    }

    static func normalizedName(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func creationName(_ target: Target) throws -> String {
        guard case .create(let name) = target else { throw ImportError.destinationUnavailable }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ImportError.invalidName }
        return trimmed
    }

    fileprivate struct HistoricalFingerprint: Hashable {
        let cardID: UUID
        let day: Date
        let cents: Double
        let merchant: String

        init?(cardID: UUID?, date: Date, amount: Double, merchant: String) {
            guard let cardID, amount.isFinite else { return nil }
            self.cardID = cardID
            day = Calendar.current.startOfDay(for: date)
            // Normalize floating-point residue in stored currency amounts.
            cents = (abs(amount) * 100).rounded()
            self.merchant = MerchantNormalizer.normalizeKey(merchant)
        }
    }

    private struct DestinationIndex<Item> {
        var byID: [UUID: Item] = [:]
        var byName: [String: [Item]] = [:]

        mutating func add(_ item: Item, id: UUID, name: String) {
            byID[id] = item
            byName[HistoryImportService.normalizedName(name), default: []].append(item)
        }

        func existing(for target: Target) throws -> Item? {
            switch target {
            case .existing(let id):
                guard let item = byID[id] else { throw ImportError.destinationUnavailable }
                return item
            case .create(let name):
                let matches = byName[HistoryImportService.normalizedName(name)] ?? []
                guard matches.count <= 1 else { throw ImportError.ambiguousName(name) }
                return matches.first
            }
        }
    }

    private struct WorkspaceData {
        let context: ModelContext
        let workspace: Workspace
        let budgets: [Budget]
        let snapshot: Snapshot
        var cards = DestinationIndex<Card>()
        var categories = DestinationIndex<Category>()

        @MainActor
        init(workspaceID: UUID, container: ModelContainer) throws {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            guard let workspace = try context.fetch(FetchDescriptor<Workspace>(
                predicate: #Predicate { $0.id == workspaceID }
            )).first else { throw ImportError.workspaceUnavailable }
            let cards = try context.fetch(FetchDescriptor<Card>(
                predicate: #Predicate { $0.workspace?.id == workspaceID }
            ))
            let categories = try context.fetch(FetchDescriptor<Category>(
                predicate: #Predicate { $0.workspace?.id == workspaceID }
            ))
            let expenses = try context.fetch(FetchDescriptor<VariableExpense>(
                predicate: #Predicate { $0.workspace?.id == workspaceID }
            ))
            let incomes = try context.fetch(FetchDescriptor<Income>(
                predicate: #Predicate { $0.workspace?.id == workspaceID }
            ))

            let budgets = try context.fetch(FetchDescriptor<Budget>(
                predicate: #Predicate { $0.workspace?.id == workspaceID }
            ))
            let presets = try context.fetch(FetchDescriptor<Preset>(
                predicate: #Predicate { $0.workspace?.id == workspaceID }
            ))
            let plannedBills = try context.fetch(FetchDescriptor<PlannedExpense>(
                predicate: #Predicate { $0.workspace?.id == workspaceID }
            ))
            let recordedPayments = Set(plannedBills.filter { $0.actualAmount > 0 }.compactMap { bill -> HistoricalFingerprint? in
                let payee = bill.recordedImportPayee ?? bill.title
                return HistoricalFingerprint(cardID: bill.card?.id, date: bill.expenseDate, amount: bill.actualAmount, merchant: payee)
            })
            let plannedOccurrences = Set(plannedBills.compactMap {
                HistoricalFingerprint(cardID: $0.card?.id, date: $0.expenseDate, amount: $0.plannedAmount, merchant: $0.title)
            })

            var history: [HistoricalFingerprint: Set<HistoryImportKind>] = [:]
            for expense in expenses where expense.kind != .adjustment {
                if let fingerprint = HistoricalFingerprint(
                    cardID: expense.card?.id, date: expense.transactionDate,
                    amount: expense.amount, merchant: expense.descriptionText
                ) {
                    history[fingerprint, default: []].insert(expense.kind == .credit ? .refund : .purchase)
                }
            }
            for income in incomes where !income.isPlanned {
                if let fingerprint = HistoricalFingerprint(
                    cardID: income.card?.id, date: income.date, amount: income.amount, merchant: income.source
                ) {
                    history[fingerprint, default: []].insert(.income)
                }
            }

            self.context = context
            self.workspace = workspace
            self.budgets = budgets
            snapshot = Snapshot(
                cards: cards.map { Destination(id: $0.id, name: $0.name) }.sorted(by: Self.byName),
                categories: categories.filter { !$0.isArchived }
                    .map { Destination(id: $0.id, name: $0.name) }.sorted(by: Self.byName),
                archivedCategoryNames: Set(categories.filter(\.isArchived).map {
                    HistoryImportService.normalizedName($0.name)
                }),
                budgets: budgets.map { HistoryImportPlanningReview.BudgetSnapshot($0) }
                    .sorted { $0.id.uuidString < $1.id.uuidString },
                presets: presets.map { HistoryImportRecurringPresets.PresetDetails(preset: $0) },
                recordedPayments: recordedPayments,
                plannedOccurrences: plannedOccurrences,
                history: history
            )
            for card in cards { self.cards.add(card, id: card.id, name: card.name) }
            for category in categories { self.categories.add(category, id: category.id, name: category.name) }
        }

        private static func byName(_ lhs: Destination, _ rhs: Destination) -> Bool {
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id.uuidString < rhs.id.uuidString : order == .orderedAscending
        }
    }
}
