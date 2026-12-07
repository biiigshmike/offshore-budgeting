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

    enum Status: String, Codable, Hashable {
        case ready
        case needsAccount
        case needsCategory
        case needsClassification
        case possibleDuplicate
        case transfer
        case openingBalance
        case splitParent
        case unsupportedSplit
        case invalid
        case skippedAccount
        case excluded
        case pending
        case excludedAtSource

        func title(for source: HistoryImportSource) -> String {
            switch self {
            case .ready: String(localized: "Ready to Import")
            case .needsAccount: String(localized: "Choose a card")
            case .needsCategory: String(localized: "Choose a category")
            case .needsClassification: String(localized: "Confirm transaction type")
            case .possibleDuplicate: String(localized: "Possible duplicate")
            case .transfer: String(localized: "Transfer or card payment")
            case .openingBalance: String(localized: "Opening balance")
            case .splitParent: String(localized: "Split total")
            case .unsupportedSplit: String(localized: "Incomplete or mixed split")
            case .invalid: String(localized: "Invalid transaction data")
            case .skippedAccount: String(localized: "Account skipped")
            case .excluded: String(localized: "Excluded from import")
            case .pending: String(localized: "Pending in Copilot")
            case .excludedAtSource:
                source == .rocketMoney ? String(localized: "Ignored in Rocket Money") : String(localized: "Excluded in Copilot")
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
        let card: HistoryImportService.Target
        let kind: HistoryImportKind
    }

    private struct CategoryDestination {
        let name: String
        let suggestedMapping: Mapping?
        let allowsCreation: Bool
    }

    private struct AccountDestination {
        let title: String
        let name: String
        let suggestedMapping: Mapping?
        let allowsCreation: Bool
    }

    let source: HistoryImportSource
    let rows: [HistoryImportRow]
    let snapshot: HistoryImportService.Snapshot
    let accounts: [String]
    let planning: HistoryImportPlanningReview?
    private(set) var categories: [SourceCategory]
    let dateRange: ClosedRange<Date>?
    let latestPostedDate: Date?

    var accountMappings: [String: Mapping]
    var categoryMappings: [SourceCategory: Mapping]

    private let categoryDestinations: [SourceCategory: CategoryDestination]
    private let accountDestinations: [String: AccountDestination]
    private var kinds: [Int: HistoryImportKind] = [:]
    private var excludedRowIDs: Set<Int> = []
    private var duplicateApprovals: [Int: DuplicateApproval] = [:]
    private var namedCards: [String: String] = [:]
    private var individualCategoryMappings: [Int: Mapping] = [:]
    private var namedCategories: [Int: String] = [:]

    init(
        source: HistoryImportSource, rows: [HistoryImportRow], snapshot: HistoryImportService.Snapshot,
        ynabPlan: [YNABPlanImportRow]? = nil
    ) {
        self.source = source
        self.rows = rows
        self.snapshot = snapshot

        let dates = rows.compactMap(\.date)
        dateRange = dates.min().flatMap { first in dates.max().map { first...$0 } }
        latestPostedDate = switch source {
        case .ynab: dates.max()
        case .copilot:
            rows.lazy.filter {
                $0.validationIssue == nil && HistoryImportService.normalizedName($0.sourceStatus) == "posted"
            }.compactMap(\.date).max()
        case .rocketMoney, .statements:
            rows.lazy.filter { $0.disposition.allowsImport }.compactMap(\.date).max()
        }

        let candidates = rows.filter { $0.disposition.allowsImport }
        let availableAccounts = Self.accountDestinations(for: rows, source: source, cards: snapshot.cards)
        accountDestinations = availableAccounts
        let accountKeys = Set(candidates.map { Self.accountKey(for: $0, source: source) })
        accounts = accountKeys.sorted {
            let lhs = availableAccounts[$0]?.title ?? $0
            let rhs = availableAccounts[$1]?.title ?? $1
            let order = lhs.localizedStandardCompare(rhs)
            return order == .orderedSame ? $0 < $1 : order == .orderedAscending
        }
        let categorizedRows = candidates.filter(Self.hasMappableCategory)
        let planCategories = (ynabPlan ?? []).filter {
            $0.validationIssue == nil && $0.assigned.map { $0 > 0 } == true && HistoryImportPlanningReview.isCategory($0)
        }.map { SourceCategory(name: $0.category, group: $0.categoryGroup) }
        let visibleCategories = Self.sortedCategories(categorizedRows.filter {
            $0.disposition != .ready(.income)
        }.map(SourceCategory.init(row:)) + planCategories)
        categories = visibleCategories
        accountMappings = availableAccounts.filter { accountKeys.contains($0.key) }.compactMapValues(\.suggestedMapping)
        let destinations = Self.categoryDestinations(
            for: Set(categorizedRows.map(SourceCategory.init(row:)) + planCategories),
            snapshot: snapshot
        )
        categoryDestinations = destinations
        categoryMappings = destinations.compactMapValues(\.suggestedMapping)
        let planRows: [YNABPlanImportRow]? = source.isTransactionOnly ? [] : ynabPlan
        planning = planRows.map {
            HistoryImportPlanningReview(
                planRows: $0, rows: rows, budgets: snapshot.budgets,
                requiresApprovedTransactionsForNewMonths: source == .rocketMoney || source == .statements,
                isStatementImport: source == .statements
            )
        }
    }

    func item(for row: HistoryImportRow) -> Item {
        if source == .statements {
            return itemsForReview().first(where: { $0.id == row.id }) ?? mappedStatus(for: row)
        }
        return mappedStatus(for: row)
    }

    func itemsForReview() -> [Item] {
        let items = rows.map(mappedStatus)
        guard source == .statements else { return items }

        var seen: Set<HistoryImportService.StatementFingerprint> = []
        return items.map { item in
            guard let entry = item.entry, let fingerprint = HistoryImportService.StatementFingerprint(entry),
                  !seen.insert(fingerprint).inserted, !entry.acceptsPossibleDuplicate else { return item }
            return Item(row: item.row, status: .possibleDuplicate, entry: nil)
        }
    }

    private func mappedStatus(for row: HistoryImportRow) -> Item {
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
        } else if row.disposition == .pending {
            status = .pending
        } else if row.disposition == .excludedAtSource {
            status = .excludedAtSource
        } else if excludedRowIDs.contains(row.id) {
            status = .excluded
        } else if accountMappings[accountKey(for: row)] == .skip {
            status = .skippedAccount
        } else if let card = cardTarget(for: row) {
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
        guard let card = cardTarget(for: row),
              let kind = kind(for: row) else { return }
        duplicateApprovals[row.id] = DuplicateApproval(card: card, kind: kind)
    }

    func setAccountMapping(_ mapping: Mapping?, for account: String) {
        accountMappings[account] = mapping
    }

    var newCardNames: [String] {
        Set(namedCards.compactMap { key, name in accountMappings[key] == .create ? name : nil })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func newCardName(for account: String) -> String? {
        accountMappings[account] == .create ? namedCards[account] : nil
    }

    func isValidNewCardName(_ name: String) -> Bool {
        let normalized = HistoryImportService.normalizedName(name)
        return !normalized.isEmpty && !snapshot.cards.contains {
            HistoryImportService.normalizedName($0.name) == normalized
        }
    }

    func setNewCardName(_ name: String, for account: String) {
        guard isValidNewCardName(name), accountDestinations[account] != nil else { return }
        namedCards[account] = newCardNames.first {
            HistoryImportService.normalizedName($0) == HistoryImportService.normalizedName(name)
        } ?? name.trimmingCharacters(in: .whitespacesAndNewlines)
        accountMappings[account] = .create
    }

    var newRowCategoryNames: [String] {
        let named = namedCategories.compactMap { id, name in individualCategoryMappings[id] == .create ? name : nil }
        let fromSourceLabels = categoryDestinations.compactMap { category, destination in
            categoryMappings[category] == .create ? destination.name : nil
        }
        return Set(named + fromSourceLabels).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func rowCategoryMapping(for row: HistoryImportRow) -> Mapping? {
        individualCategoryMappings[row.id] ?? categoryMappings[SourceCategory(row: row)]
    }

    func newRowCategoryName(for row: HistoryImportRow) -> String? {
        guard rowCategoryMapping(for: row) == .create else { return nil }
        return namedCategories[row.id] ?? categoryDestinations[SourceCategory(row: row)]?.name
    }

    func isValidNewRowCategoryName(_ name: String) -> Bool {
        let normalized = HistoryImportService.normalizedName(name)
        return !normalized.isEmpty && normalized != "uncategorized"
            && !snapshot.archivedCategoryNames.contains(normalized)
            && !snapshot.categories.contains { HistoryImportService.normalizedName($0.name) == normalized }
    }

    func setRowCategoryMapping(_ mapping: Mapping?, for row: HistoryImportRow) {
        individualCategoryMappings[row.id] = mapping ?? .skip
        namedCategories.removeValue(forKey: row.id)
    }

    func setNewRowCategoryName(_ name: String, for row: HistoryImportRow) {
        guard isValidNewRowCategoryName(name) else { return }
        namedCategories[row.id] = newRowCategoryNames.first {
            HistoryImportService.normalizedName($0) == HistoryImportService.normalizedName(name)
        } ?? name.trimmingCharacters(in: .whitespacesAndNewlines)
        individualCategoryMappings[row.id] = .create
    }

    func accountKey(for row: HistoryImportRow) -> String {
        Self.accountKey(for: row, source: source)
    }

    func accountTitle(for key: String) -> String {
        accountDestinations[key]?.title ?? key
    }

    func canCreateCard(_ key: String) -> Bool {
        accountDestinations[key]?.allowsCreation == true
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

    func recurringSuggestions(from items: [Item]) -> [HistoryImportRecurringPresets.Suggestion] {
        guard let planning else { return [] }
        let evidence = items.compactMap { item -> HistoryImportService.Entry? in
            if let entry = item.entry {
                return source == .statements && entry.acceptsPossibleDuplicate ? nil : entry
            }
            guard source != .statements else { return nil }
            guard item.status == .possibleDuplicate,
                  let card = cardTarget(for: item.row) else { return nil }
            return mappedItem(for: item.row, card: card, includingPossibleDuplicate: true).entry
        }
        return HistoryImportRecurringPresets.suggestions(from: evidence, calendar: planning.calendar)
    }

    private func mappedItem(
        for row: HistoryImportRow, card: HistoryImportService.Target, includingPossibleDuplicate: Bool = false
    ) -> Item {
        guard let kind = kind(for: row) else {
            return Item(row: row, status: .needsClassification, entry: nil)
        }

        var category: HistoryImportService.Target?
        if source == .statements, kind != .income, let mapping = individualCategoryMappings[row.id] {
            category = mapping.target(named: newRowCategoryName(for: row) ?? "")
        } else if kind != .income && Self.hasMappableCategory(row) {
            let sourceCategory = SourceCategory(row: row)
            guard let mapping = categoryMappings[sourceCategory], let destination = categoryDestinations[sourceCategory],
                  mapping != .create || destination.allowsCreation else {
                return Item(row: row, status: .needsCategory, entry: nil)
            }
            category = mapping.target(named: destination.name)
        }

        var importedRow = row
        if source == .statements, let amount = row.amount {
            importedRow.amount = kind == .purchase ? -abs(amount) : abs(amount)
            importedRow.disposition = .ready(kind)
        }

        let isHistoricalDuplicate: Bool
        if case .existing(let cardID) = card {
            isHistoricalDuplicate = snapshot.isPossibleDuplicate(importedRow, cardID: cardID, kind: kind)
        } else {
            isHistoricalDuplicate = false
        }
        let acceptsPossibleDuplicate = (source == .statements || isHistoricalDuplicate)
            && duplicateApprovals[row.id] == DuplicateApproval(card: card, kind: kind)
        if isHistoricalDuplicate {
            if !acceptsPossibleDuplicate && !includingPossibleDuplicate {
                return Item(row: row, status: .possibleDuplicate, entry: nil)
            }
        }

        let entry = HistoryImportService.Entry(
            row: importedRow,
            kind: kind,
            card: card,
            category: category,
            acceptsPossibleDuplicate: acceptsPossibleDuplicate
        )
        return Item(row: row, status: .ready, entry: entry)
    }

    private func cardTarget(for row: HistoryImportRow) -> HistoryImportService.Target? {
        let key = accountKey(for: row)
        guard let destination = accountDestinations[key], let mapping = accountMappings[key],
              mapping != .create || destination.allowsCreation else { return nil }
        if source == .statements, mapping == .create {
            guard let name = namedCards[key] else { return nil }
            return .create(name)
        }
        return mapping.target(named: destination.name)
    }

    private static func sortedCategories(_ categories: [SourceCategory]) -> [SourceCategory] {
        Set(categories).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private static func hasMappableCategory(_ row: HistoryImportRow) -> Bool {
        let normalized = HistoryImportService.normalizedName(row.category)
        return row.isCategoryMappable && !normalized.isEmpty && normalized != "uncategorized"
    }

    private static func accountKey(for row: HistoryImportRow, source: HistoryImportSource) -> String {
        if source == .statements, let file = row.statementFileID {
            return "\(file):\(HistoryImportService.normalizedName(row.account))"
        }
        if source == .rocketMoney, let id = row.sourceAccountID { return String(id) }
        guard source == .copilot, !row.account.isEmpty else { return row.account }
        let name = HistoryImportService.normalizedName(row.account)
        return "\(name.utf8.count):\(name)\(row.accountMask)"
    }

    private static func accountDestinations(
        for rows: [HistoryImportRow], source: HistoryImportSource, cards: [HistoryImportService.Destination]
    ) -> [String: AccountDestination] {
        if source == .rocketMoney {
            return rocketMoneyAccountDestinations(for: rows, cards: cards)
        }
        if source == .statements {
            let groups = Dictionary(grouping: rows.filter { $0.statementFileID != nil }) {
                accountKey(for: $0, source: source)
            }
            return groups.compactMapValues { group in
                guard let row = group.first, let fileName = row.statementFileName else { return nil }
                let title = row.account.isEmpty ? fileName : "\(row.account) · \(fileName)"
                return AccountDestination(title: title, name: row.account, suggestedMapping: nil, allowsCreation: true)
            }
        }
        let existing = Dictionary(grouping: cards) { HistoryImportService.normalizedName($0.name) }
        let accounts = Dictionary(grouping: rows.filter { !$0.account.isEmpty }) {
            accountKey(for: $0, source: source)
        }.compactMapValues(\.first)
        let byName = Dictionary(grouping: accounts.values) { HistoryImportService.normalizedName($0.account) }
        let names = accounts.mapValues { row in
            let key = HistoryImportService.normalizedName(row.account)
            let maskedKey = HistoryImportService.normalizedName(row.accountTitle)
            if source == .copilot, !row.accountMask.isEmpty, existing[maskedKey] != nil {
                return row.accountTitle
            }
            let needsMask = source == .copilot && (byName[key]?.count ?? 0) > 1
            guard needsMask else { return row.account }
            return row.accountMask.isEmpty ? String(localized: "\(row.account) (no account mask)") : row.accountTitle
        }
        let byDestination = Dictionary(grouping: names.values, by: HistoryImportService.normalizedName)
        return Dictionary(uniqueKeysWithValues: names.compactMap { key, name in
            guard let row = accounts[key] else { return nil }
            let normalized = HistoryImportService.normalizedName(name)
            let matches = existing[normalized] ?? []
            let uniqueSource = source != .copilot || byDestination[normalized]?.count == 1
            let isUnambiguous = uniqueSource && matches.count <= 1
            let mapping: Mapping? = isUnambiguous ? matches.first.map { .existing($0.id) } ?? .create : nil
            return (key, AccountDestination(
                title: row.accountMask.isEmpty ? name : row.accountTitle,
                name: name,
                suggestedMapping: mapping,
                allowsCreation: source != .copilot || isUnambiguous
            ))
        })
    }

    private static func rocketMoneyAccountDestinations(
        for rows: [HistoryImportRow], cards: [HistoryImportService.Destination]
    ) -> [String: AccountDestination] {
        let existing = Dictionary(grouping: cards) { HistoryImportService.normalizedName($0.name) }
        let accounts = Dictionary(grouping: rows.filter { $0.sourceAccountID != nil }) {
            accountKey(for: $0, source: .rocketMoney)
        }.compactMapValues(\.first)
        let byTitle = Dictionary(grouping: accounts.keys) { key in
            HistoryImportService.normalizedName(accounts[key]?.accountTitle ?? "")
        }

        return accounts.mapValues { row in
            let name = row.accountTitle
            let titleKey = HistoryImportService.normalizedName(name)
            let candidates = existing[titleKey] ?? []
            let sameTitle = (byTitle[titleKey]?.count ?? 0) > 1
            let allowsCreation = !sameTitle && candidates.count <= 1
            let hasUnqualifiedMatch = name != row.account && existing[HistoryImportService.normalizedName(row.account)] != nil
            let mapping: Mapping?
            if !allowsCreation {
                mapping = nil
            } else if let candidate = candidates.first {
                mapping = .existing(candidate.id)
            } else {
                mapping = hasUnqualifiedMatch ? nil : .create
            }
            let title = sameTitle ? String(localized: "\(name) (source account \((row.sourceAccountID ?? 0) + 1))") : name
            return AccountDestination(title: title, name: name, suggestedMapping: mapping, allowsCreation: allowsCreation)
        }
    }

    private static func categoryDestinations(
        for categories: Set<SourceCategory>,
        snapshot: HistoryImportService.Snapshot
    ) -> [SourceCategory: CategoryDestination] {
        let existing = Dictionary(grouping: snapshot.categories) { HistoryImportService.normalizedName($0.name) }
        let byLeaf = Dictionary(grouping: categories) { HistoryImportService.normalizedName($0.name) }

        let proposed = Dictionary(uniqueKeysWithValues: categories.map { category in
            let key = HistoryImportService.normalizedName(category.name)
            let groupedKey = HistoryImportService.normalizedName(category.title)
            let useGroup = !category.group.isEmpty && (
                (byLeaf[key]?.count ?? 0) > 1 || existing[groupedKey] != nil
                    || snapshot.archivedCategoryNames.contains(groupedKey)
            )
            return (category, useGroup ? category.title : category.name)
        })
        let byProposedName = Dictionary(grouping: proposed.values, by: HistoryImportService.normalizedName)

        return Dictionary(uniqueKeysWithValues: proposed.map { category, name in
            let key = HistoryImportService.normalizedName(name)
            let matches = existing[key] ?? []
            let hasSourceCollision = (byProposedName[key]?.count ?? 0) > 1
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
}
