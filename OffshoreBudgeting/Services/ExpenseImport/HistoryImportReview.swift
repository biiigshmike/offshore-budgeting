import Foundation
import Observation

@MainActor
@Observable
final class HistoryImportReview {
    enum Mapping: Hashable {
        case existing(UUID)
        case create
        case skip

        func target(named name: String) -> HistoryImportService.Target? {
            switch self {
            case .existing(let id): .existing(id)
            case .create: .create(name)
            case .skip: nil
            }
        }
    }

    struct SourceCategory: Hashable, Identifiable {
        let name: String
        let group: String

        init(row: HistoryImportRow) {
            self.init(name: row.category, group: row.categoryGroup)
        }

        init(name: String, group: String) {
            self.name = name
            self.group = group
        }

        var id: Self { self }

        var title: String { group.isEmpty ? name : "\(group) / \(name)" }
    }

    enum Status: Hashable {
        case ready
        case needsAccount
        case needsCategory
        case needsClassification
        case possibleDuplicate
        case duplicate
        case conflictingID
        case transfer
        case openingBalance
        case splitParent
        case unsupportedSplit
        case invalid
        case skippedAccount
        case excluded

        var title: String {
            switch self {
            case .ready: String(localized: "Ready to Import")
            case .needsAccount: String(localized: "Choose a card")
            case .needsCategory: String(localized: "Choose a category")
            case .needsClassification: String(localized: "Confirm transaction type")
            case .possibleDuplicate: String(localized: "Possible duplicate")
            case .duplicate: String(localized: "Duplicate")
            case .conflictingID: String(localized: "Conflicting Monarch transaction ID")
            case .transfer: String(localized: "Transfer or card payment")
            case .openingBalance: String(localized: "Opening balance")
            case .splitParent: String(localized: "Split total")
            case .unsupportedSplit: String(localized: "Incomplete or mixed split")
            case .invalid: String(localized: "Invalid transaction data")
            case .skippedAccount: String(localized: "Account skipped")
            case .excluded: String(localized: "Excluded from import")
            }
        }

        var needsAttention: Bool {
            switch self {
            case .needsAccount, .needsCategory, .needsClassification, .possibleDuplicate, .unsupportedSplit: true
            default: false
            }
        }
    }

    struct Item: Identifiable {
        let row: HistoryImportRow
        let status: Status
        let entry: HistoryImportService.Entry?

        var id: Int { row.id }
    }

    private struct DuplicateApproval: Equatable {
        let cardID: UUID
        let kind: HistoryImportKind
    }

    private struct CategoryDestination {
        let name: String
        let suggestedMapping: Mapping?
        let allowsCreation: Bool
    }

    let source: HistoryImportSource
    let rows: [HistoryImportRow]
    let snapshot: HistoryImportService.Snapshot
    let accounts: [String]
    let ynabBudgets: YNABBudgetImportReview?
    private(set) var categories: [SourceCategory]
    let dateRange: ClosedRange<Date>?

    var accountMappings: [String: Mapping]
    var categoryMappings: [SourceCategory: Mapping]

    private let categoryDestinations: [SourceCategory: CategoryDestination]
    private let fileDuplicateStatuses: [Int: Status]
    private let previouslyImportedRowIDs: Set<Int>
    private var kinds: [Int: HistoryImportKind] = [:]
    private var excludedRowIDs: Set<Int> = []
    private var duplicateApprovals: [Int: DuplicateApproval] = [:]

    init(
        source: HistoryImportSource, rows: [HistoryImportRow], snapshot: HistoryImportService.Snapshot,
        ynabPlan: [YNABPlanImportRow]? = nil
    ) {
        self.source = source
        self.rows = rows
        self.snapshot = snapshot
        let duplicateStatuses = source == .monarch ? Self.fileDuplicates(in: rows) : [:]
        fileDuplicateStatuses = duplicateStatuses
        let importedIDs = Set(rows.filter { snapshot.containsSourceID($0.sourceID, source: source) }.map(\.id))
        previouslyImportedRowIDs = importedIDs

        let dates = rows.compactMap(\.date)
        dateRange = dates.min().flatMap { first in dates.max().map { first...$0 } }

        let candidates = rows.filter {
            $0.disposition.allowsImport && !importedIDs.contains($0.id) && duplicateStatuses[$0.id] == nil
        }
        accounts = Self.sortedNames(candidates.map(\.account))
        let categorizedRows = candidates.filter(Self.hasMappableCategory)
        let planCategories = (ynabPlan ?? []).filter {
            $0.validationIssue == nil && $0.assigned.map { $0 > 0 } == true && YNABBudgetImportReview.isCategory($0)
        }.map { SourceCategory(name: $0.category, group: $0.categoryGroup) }
        let visibleCategories = Self.sortedCategories(categorizedRows.filter {
            $0.disposition != .ready(.income)
        }.map(SourceCategory.init(row:)) + planCategories)
        categories = visibleCategories
        accountMappings = Self.suggestedMappings(for: accounts, destinations: snapshot.cards)
        let destinations = Self.categoryDestinations(
            for: Set(categorizedRows.map(SourceCategory.init(row:)) + planCategories),
            source: source,
            snapshot: snapshot
        )
        categoryDestinations = destinations
        categoryMappings = destinations.compactMapValues(\.suggestedMapping)
        ynabBudgets = ynabPlan.map { YNABBudgetImportReview(planRows: $0, rows: rows, budgets: snapshot.budgets) }
    }

    func item(for row: HistoryImportRow) -> Item {
        let status: Status

        if row.disposition == .invalid {
            status = .invalid
        } else if row.disposition == .transfer {
            status = .transfer
        } else if row.disposition == .openingBalance {
            status = .openingBalance
        } else if row.disposition == .splitParent {
            status = .splitParent
        } else if row.disposition == .unsupportedSplit {
            status = .unsupportedSplit
        } else if previouslyImportedRowIDs.contains(row.id) {
            status = .duplicate
        } else if let duplicateStatus = fileDuplicateStatuses[row.id] {
            status = duplicateStatus
        } else if excludedRowIDs.contains(row.id) {
            status = .excluded
        } else if accountMappings[row.account] == .skip {
            status = .skippedAccount
        } else if let card = accountMappings[row.account]?.target(named: row.account) {
            return mappedItem(for: row, card: card)
        } else {
            status = .needsAccount
        }

        return Item(row: row, status: status, entry: nil)
    }

    func kind(for row: HistoryImportRow) -> HistoryImportKind? {
        if let kind = kinds[row.id] { return kind }
        if case .ready(let kind) = row.disposition { return kind }
        return nil
    }

    func setKind(_ kind: HistoryImportKind, for row: HistoryImportRow) {
        kinds[row.id] = kind
        duplicateApprovals.removeValue(forKey: row.id)
        if kind != .income && Self.hasMappableCategory(row) {
            let category = SourceCategory(row: row)
            if !categories.contains(category) {
                categories = Self.sortedCategories(categories + [category])
            }
        }
    }

    func setExcluded(_ isExcluded: Bool, for row: HistoryImportRow) {
        if isExcluded {
            excludedRowIDs.insert(row.id)
        } else {
            excludedRowIDs.remove(row.id)
        }
    }

    func acceptPossibleDuplicate(_ row: HistoryImportRow) {
        guard case .existing(let cardID) = accountMappings[row.account],
              let kind = kind(for: row) else { return }
        duplicateApprovals[row.id] = DuplicateApproval(cardID: cardID, kind: kind)
    }

    func setAccountMapping(_ mapping: Mapping?, for account: String) {
        accountMappings[account] = mapping
    }

    func setCategoryMapping(_ mapping: Mapping?, for category: SourceCategory) {
        categoryMappings[category] = mapping
    }

    func canCreateCategory(_ category: SourceCategory) -> Bool {
        categoryDestinations[category]?.allowsCreation == true
    }

    func categoryTarget(for category: SourceCategory) -> HistoryImportService.Target? {
        guard let destination = categoryDestinations[category], let mapping = categoryMappings[category],
              mapping != .create || destination.allowsCreation else { return nil }
        return mapping.target(named: destination.name)
    }

    func recurringSuggestions(from items: [Item]) -> [YNABRecurringImport.Suggestion] {
        guard let ynabBudgets else { return [] }
        let evidence = items.compactMap { item -> HistoryImportService.Entry? in
            if let entry = item.entry { return entry }
            guard item.status == .possibleDuplicate,
                  let card = accountMappings[item.row.account]?.target(named: item.row.account) else { return nil }
            return mappedItem(for: item.row, card: card, includingPossibleDuplicate: true).entry
        }
        return YNABRecurringImport.suggestions(from: evidence, calendar: ynabBudgets.calendar)
    }

    private func mappedItem(
        for row: HistoryImportRow, card: HistoryImportService.Target, includingPossibleDuplicate: Bool = false
    ) -> Item {
        guard let kind = kind(for: row) else {
            return Item(row: row, status: .needsClassification, entry: nil)
        }

        var category: HistoryImportService.Target?
        if kind != .income && Self.hasMappableCategory(row) {
            let sourceCategory = SourceCategory(row: row)
            guard let mapping = categoryMappings[sourceCategory], let destination = categoryDestinations[sourceCategory],
                  mapping != .create || destination.allowsCreation else {
                return Item(row: row, status: .needsCategory, entry: nil)
            }
            category = mapping.target(named: destination.name)
        }

        var acceptsPossibleDuplicate = false
        if case .existing(let cardID) = card, snapshot.isPossibleDuplicate(row, cardID: cardID, kind: kind, source: source) {
            acceptsPossibleDuplicate = duplicateApprovals[row.id] == DuplicateApproval(cardID: cardID, kind: kind)
            if !acceptsPossibleDuplicate && !includingPossibleDuplicate {
                return Item(row: row, status: .possibleDuplicate, entry: nil)
            }
        }

        let entry = HistoryImportService.Entry(
            row: row,
            kind: kind,
            card: card,
            category: category,
            acceptsPossibleDuplicate: acceptsPossibleDuplicate
        )
        return Item(row: row, status: .ready, entry: entry)
    }

    private static func sortedNames(_ names: [String]) -> [String] {
        Set(names.filter { !$0.isEmpty }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private static func sortedCategories(_ categories: [SourceCategory]) -> [SourceCategory] {
        Set(categories).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private static func hasMappableCategory(_ row: HistoryImportRow) -> Bool {
        let normalized = HistoryImportService.normalizedName(row.category)
        return row.isCategoryMappable && !normalized.isEmpty && normalized != "uncategorized"
    }

    private static func suggestedMappings(
        for names: [String],
        destinations: [HistoryImportService.Destination]
    ) -> [String: Mapping] {
        let byName = Dictionary(grouping: destinations) { HistoryImportService.normalizedName($0.name) }
        var mappings: [String: Mapping] = [:]
        for name in names {
            let key = HistoryImportService.normalizedName(name)
            let matches = byName[key] ?? []
            if matches.isEmpty {
                mappings[name] = .create
            } else if matches.count == 1, let match = matches.first {
                mappings[name] = .existing(match.id)
            }
        }
        return mappings
    }

    private static func categoryDestinations(
        for categories: Set<SourceCategory>,
        source: HistoryImportSource,
        snapshot: HistoryImportService.Snapshot
    ) -> [SourceCategory: CategoryDestination] {
        let existing = Dictionary(grouping: snapshot.categories) { HistoryImportService.normalizedName($0.name) }
        let byLeaf = Dictionary(grouping: categories) { HistoryImportService.normalizedName($0.name) }

        let proposed = Dictionary(uniqueKeysWithValues: categories.map { category in
            let key = HistoryImportService.normalizedName(category.name)
            let groupedKey = HistoryImportService.normalizedName(category.title)
            let useGroup = source == .ynab && !category.group.isEmpty && (
                (byLeaf[key]?.count ?? 0) > 1 || existing[groupedKey] != nil
                    || snapshot.archivedCategoryNames.contains(groupedKey)
            )
            return (category, useGroup ? category.title : category.name)
        })
        let byProposedName = Dictionary(grouping: proposed.values, by: HistoryImportService.normalizedName)

        return Dictionary(uniqueKeysWithValues: proposed.map { category, name in
            let key = HistoryImportService.normalizedName(name)
            let matches = existing[key] ?? []
            let hasSourceCollision = source == .ynab && (byProposedName[key]?.count ?? 0) > 1
            let allowsCreation = !hasSourceCollision && matches.count <= 1 && !snapshot.archivedCategoryNames.contains(key)
            let mapping: Mapping?
            if !hasSourceCollision && matches.count == 1, let match = matches.first {
                mapping = .existing(match.id)
            } else {
                mapping = allowsCreation ? .create : nil
            }
            return (category, CategoryDestination(name: name, suggestedMapping: mapping, allowsCreation: allowsCreation))
        })
    }

    private static func fileDuplicates(in rows: [HistoryImportRow]) -> [Int: Status] {
        let identified = rows.filter { $0.sourceID != nil && $0.disposition.allowsImport }
        let groups = Dictionary(grouping: identified, by: \.sourceID)
        var statuses: [Int: Status] = [:]
        for group in groups.values where group.count > 1 {
            guard let first = group.first else { continue }
            let identical = group.dropFirst().allSatisfy { row in
                row.account == first.account && row.date == first.date && row.amount == first.amount
                    && row.merchant == first.merchant && row.category == first.category
                    && row.disposition == first.disposition
            }
            if identical {
                for row in group.dropFirst() { statuses[row.id] = .duplicate }
            } else {
                for row in group { statuses[row.id] = .conflictingID }
            }
        }
        return statuses
    }
}
