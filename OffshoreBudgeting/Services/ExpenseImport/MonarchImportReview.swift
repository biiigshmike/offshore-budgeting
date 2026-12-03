import Foundation
import Observation

@MainActor
@Observable
final class MonarchImportReview {
    enum Mapping: Hashable {
        case existing(UUID)
        case create
        case skip

        func target(named name: String) -> MonarchImportService.Target? {
            switch self {
            case .existing(let id): .existing(id)
            case .create: .create(name)
            case .skip: nil
            }
        }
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
            case .invalid: String(localized: "Invalid transaction data")
            case .skippedAccount: String(localized: "Account skipped")
            case .excluded: String(localized: "Excluded from import")
            }
        }

        var needsAttention: Bool {
            switch self {
            case .needsAccount, .needsCategory, .needsClassification, .possibleDuplicate: true
            default: false
            }
        }
    }

    struct Item: Identifiable {
        let row: MonarchImportRow
        let status: Status
        let entry: MonarchImportService.Entry?

        var id: Int { row.id }
    }

    private struct DuplicateApproval: Equatable {
        let cardID: UUID
        let kind: MonarchImportKind
    }

    let rows: [MonarchImportRow]
    let snapshot: MonarchImportService.Snapshot
    let accounts: [String]
    private(set) var categories: [String]
    let dateRange: ClosedRange<Date>?

    var accountMappings: [String: Mapping]
    var categoryMappings: [String: Mapping]

    private let fileDuplicateStatuses: [Int: Status]
    private let previouslyImportedRowIDs: Set<Int>
    private var kinds: [Int: MonarchImportKind] = [:]
    private var excludedRowIDs: Set<Int> = []
    private var duplicateApprovals: [Int: DuplicateApproval] = [:]

    init(rows: [MonarchImportRow], snapshot: MonarchImportService.Snapshot) {
        self.rows = rows
        self.snapshot = snapshot
        let duplicateStatuses = Self.fileDuplicates(in: rows)
        fileDuplicateStatuses = duplicateStatuses
        let importedIDs = Set(rows.filter { snapshot.containsSourceID($0.sourceID) }.map(\.id))
        previouslyImportedRowIDs = importedIDs

        let dates = rows.compactMap(\.date)
        dateRange = dates.min().flatMap { first in dates.max().map { first...$0 } }

        let candidates = rows.filter { row in
            guard !importedIDs.contains(row.id), duplicateStatuses[row.id] == nil else { return false }
            return switch row.disposition {
            case .invalid, .transfer: false
            case .ready, .needsClassification: true
            }
        }
        accounts = Self.sortedNames(candidates.map(\.account))
        let categoryNames = Self.sortedNames(candidates.filter { row in
            row.disposition != .ready(.income) && !Self.isUncategorized(row.category)
        }.map(\.category))
        categories = categoryNames
        accountMappings = Self.suggestedMappings(for: accounts, destinations: snapshot.cards)
        categoryMappings = Self.suggestedMappings(
            for: categoryNames,
            destinations: snapshot.categories,
            blockedCreations: snapshot.archivedCategoryNames
        )
    }

    func item(for row: MonarchImportRow) -> Item {
        let status: Status

        if row.disposition == .invalid {
            status = .invalid
        } else if row.disposition == .transfer {
            status = .transfer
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

    func kind(for row: MonarchImportRow) -> MonarchImportKind? {
        if let kind = kinds[row.id] { return kind }
        if case .ready(let kind) = row.disposition { return kind }
        return nil
    }

    func setKind(_ kind: MonarchImportKind, for row: MonarchImportRow) {
        kinds[row.id] = kind
        duplicateApprovals.removeValue(forKey: row.id)
        if kind != .income && !Self.isUncategorized(row.category) && !categories.contains(row.category) {
            categories = Self.sortedNames(categories + [row.category])
            categoryMappings[row.category] = Self.suggestedMappings(
                for: [row.category],
                destinations: snapshot.categories,
                blockedCreations: snapshot.archivedCategoryNames
            )[row.category]
        }
    }

    func setExcluded(_ isExcluded: Bool, for row: MonarchImportRow) {
        if isExcluded {
            excludedRowIDs.insert(row.id)
        } else {
            excludedRowIDs.remove(row.id)
        }
    }

    func acceptPossibleDuplicate(_ row: MonarchImportRow) {
        guard case .existing(let cardID) = accountMappings[row.account],
              let kind = kind(for: row) else { return }
        duplicateApprovals[row.id] = DuplicateApproval(cardID: cardID, kind: kind)
    }

    func setAccountMapping(_ mapping: Mapping?, for account: String) {
        accountMappings[account] = mapping
    }

    func setCategoryMapping(_ mapping: Mapping?, for category: String) {
        categoryMappings[category] = mapping
    }

    private func mappedItem(for row: MonarchImportRow, card: MonarchImportService.Target) -> Item {
        guard let kind = kind(for: row) else {
            return Item(row: row, status: .needsClassification, entry: nil)
        }

        var category: MonarchImportService.Target?
        if kind != .income && !Self.isUncategorized(row.category) {
            guard let mapping = categoryMappings[row.category] else {
                return Item(row: row, status: .needsCategory, entry: nil)
            }
            category = mapping.target(named: row.category)
        }

        var acceptsPossibleDuplicate = false
        if case .existing(let cardID) = card, snapshot.isPossibleDuplicate(row, cardID: cardID, kind: kind) {
            acceptsPossibleDuplicate = duplicateApprovals[row.id] == DuplicateApproval(cardID: cardID, kind: kind)
            if !acceptsPossibleDuplicate {
                return Item(row: row, status: .possibleDuplicate, entry: nil)
            }
        }

        let entry = MonarchImportService.Entry(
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

    private static func isUncategorized(_ name: String) -> Bool {
        let normalized = MonarchImportService.normalizedName(name)
        return normalized.isEmpty || normalized == "uncategorized"
    }

    private static func suggestedMappings(
        for names: [String],
        destinations: [MonarchImportService.Destination],
        blockedCreations: Set<String> = []
    ) -> [String: Mapping] {
        let byName = Dictionary(grouping: destinations) { MonarchImportService.normalizedName($0.name) }
        var mappings: [String: Mapping] = [:]
        for name in names {
            let key = MonarchImportService.normalizedName(name)
            let matches = byName[key] ?? []
            if matches.isEmpty && !blockedCreations.contains(key) {
                mappings[name] = .create
            } else if matches.count == 1, let match = matches.first {
                mappings[name] = .existing(match.id)
            }
        }
        return mappings
    }

    private static func fileDuplicates(in rows: [MonarchImportRow]) -> [Int: Status] {
        let identified = rows.filter { $0.sourceID != nil && $0.disposition != .invalid && $0.disposition != .transfer }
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
