import CryptoKit
import Foundation
import SwiftData

@MainActor
enum MonarchImportService {
    struct Destination: Identifiable, Hashable {
        let id: UUID
        let name: String
    }

    enum Target: Hashable {
        case existing(UUID)
        case create(String)
    }

    struct Entry {
        let row: MonarchImportRow
        let kind: MonarchImportKind
        let card: Target
        let category: Target?
        var acceptsPossibleDuplicate = false
    }

    struct Receipt {
        fileprivate(set) var importedRowIDs: Set<Int> = []
        fileprivate(set) var duplicateRowIDs: Set<Int> = []
        fileprivate(set) var possibleDuplicateRowIDs: Set<Int> = []
        fileprivate(set) var createdCardCount = 0
        fileprivate(set) var createdCategoryCount = 0
        fileprivate(set) var cardCount = 0
        fileprivate(set) var categoryCount = 0

        var importedCount: Int { importedRowIDs.count }
    }

    struct Snapshot {
        let cards: [Destination]
        let categories: [Destination]
        let archivedCategoryNames: Set<String>
        fileprivate let sourceKeys: Set<String>
        fileprivate let history: [HistoricalFingerprint: Set<MonarchImportKind>]

        @MainActor
        func containsSourceID(_ sourceID: String?) -> Bool {
            guard let key = MonarchImportService.sourceKey(sourceID) else { return false }
            return sourceKeys.contains(key)
        }

        @MainActor
        func isPossibleDuplicate(_ row: MonarchImportRow, cardID: UUID, kind: MonarchImportKind? = nil) -> Bool {
            guard MonarchImportService.sourceKey(row.sourceID) == nil,
                  let date = row.date,
                  let amount = row.amount,
                  let fingerprint = HistoricalFingerprint(
                      cardID: cardID,
                      date: date,
                      amount: NSDecimalNumber(decimal: amount).doubleValue,
                      merchant: row.merchant
                  ),
                  let matches = history[fingerprint] else { return false }
            return kind.map(matches.contains) ?? true
        }
    }

    enum ImportError: LocalizedError {
        case workspaceUnavailable
        case destinationUnavailable
        case invalidName
        case ambiguousName(String)
        case archivedCategory(String)
        case conflictingSourceID
        case invalidRow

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
            case .conflictingSourceID:
                String(localized: "Two selected rows share a Monarch transaction ID and have different details. Select the row you want to keep.")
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
        persist: (ModelContext) throws -> Void = { try $0.save() }
    ) throws -> Receipt {
        var data = try WorkspaceData(workspaceID: workspaceID, container: container)
        let snapshot = data.snapshot
        var acceptedSourceEntries: [String: Entry] = [:]
        var usedCards: Set<UUID> = []
        var usedCategories: Set<UUID> = []
        var completedSteps: Set<WorkspaceProgressStep> = []
        var receipt = Receipt()

        for entry in entries {
            let row = entry.row
            let key = sourceKey(row.sourceID)
            if let key {
                if snapshot.sourceKeys.contains(key) {
                    receipt.duplicateRowIDs.insert(row.id)
                    continue
                }
                if let accepted = acceptedSourceEntries[key] {
                    guard sameTransaction(accepted, entry) else { throw ImportError.conflictingSourceID }
                    receipt.duplicateRowIDs.insert(row.id)
                    continue
                }
            }

            guard let date = row.date, let signedAmount = row.amount,
                  row.disposition != .invalid, row.disposition != .transfer,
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
                    source: row.merchant,
                    amount: amount,
                    date: date,
                    isPlanned: false,
                    workspace: data.workspace,
                    card: card
                )
                income.importSourceKey = key
                data.context.insert(income)
                completedSteps.insert(.income)
            case .purchase, .refund:
                var category: Category?
                if let target = entry.category {
                    category = try data.categories.existing(for: target)
                    if let category, category.isArchived {
                        throw ImportError.archivedCategory(category.name)
                    }
                    if category == nil {
                        let name = try creationName(target)
                        let created = Category(name: name, hexColor: "#3B82F6", workspace: data.workspace)
                        data.context.insert(created)
                        data.categories.add(created, id: created.id, name: name)
                        receipt.createdCategoryCount += 1
                        category = created
                    }
                }
                let expense = VariableExpense(
                    descriptionText: row.merchant,
                    amount: abs(amount),
                    kindRaw: (entry.kind == .refund ? VariableExpenseKind.credit : .debit).rawValue,
                    transactionDate: date,
                    workspace: data.workspace,
                    card: card,
                    category: category
                )
                expense.importSourceKey = key
                data.context.insert(expense)
                if let category {
                    usedCategories.insert(category.id)
                    completedSteps.insert(.category)
                }
            }

            usedCards.insert(card.id)
            completedSteps.insert(.card)
            receipt.importedRowIDs.insert(row.id)
            if let key { acceptedSourceEntries[key] = entry }
        }

        if !receipt.importedRowIDs.isEmpty {
            try WorkspaceProgressService.saveCompleting(completedSteps, in: data.workspace) {
                try persist(data.context)
            }
        }
        receipt.cardCount = usedCards.count
        receipt.categoryCount = usedCategories.count
        return receipt
    }

    static func normalizedName(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func sourceKey(_ sourceID: String?) -> String? {
        guard let id = sourceID?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else { return nil }
        let digest = SHA256.hash(data: Data(id.utf8))
        return "monarch:v1:" + digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func sameTransaction(_ lhs: Entry, _ rhs: Entry) -> Bool {
        lhs.kind == rhs.kind && lhs.card == rhs.card && lhs.category == rhs.category
            && lhs.row.account == rhs.row.account && lhs.row.date == rhs.row.date
            && lhs.row.amount == rhs.row.amount && lhs.row.merchant == rhs.row.merchant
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
            // Monarch exports currency amounts. Normalize floating-point residue in stored doubles.
            cents = (abs(amount) * 100).rounded()
            self.merchant = MerchantNormalizer.normalizeKey(merchant)
        }
    }

    private struct DestinationIndex<Item> {
        var byID: [UUID: Item] = [:]
        var byName: [String: [Item]] = [:]

        mutating func add(_ item: Item, id: UUID, name: String) {
            byID[id] = item
            byName[MonarchImportService.normalizedName(name), default: []].append(item)
        }

        func existing(for target: Target) throws -> Item? {
            switch target {
            case .existing(let id):
                guard let item = byID[id] else { throw ImportError.destinationUnavailable }
                return item
            case .create(let name):
                let matches = byName[MonarchImportService.normalizedName(name)] ?? []
                guard matches.count <= 1 else { throw ImportError.ambiguousName(name) }
                return matches.first
            }
        }
    }

    private struct WorkspaceData {
        let context: ModelContext
        let workspace: Workspace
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

            var history: [HistoricalFingerprint: Set<MonarchImportKind>] = [:]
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
            snapshot = Snapshot(
                cards: cards.map { Destination(id: $0.id, name: $0.name) }.sorted(by: Self.byName),
                categories: categories.filter { !$0.isArchived }
                    .map { Destination(id: $0.id, name: $0.name) }.sorted(by: Self.byName),
                archivedCategoryNames: Set(categories.filter(\.isArchived).map {
                    MonarchImportService.normalizedName($0.name)
                }),
                sourceKeys: Set(expenses.compactMap(\.importSourceKey) + incomes.compactMap(\.importSourceKey)),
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
