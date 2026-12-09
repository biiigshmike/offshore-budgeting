import Foundation
import Observation

@MainActor
@Observable
final class HistoryImportReview {
    enum Mapping: Hashable {
        case existing(UUID)
        case create
        case namedCard(String)
        case skip

        func target(named name: String) -> HistoryImportService.Target? {
            switch self {
            case .existing(let id): .existing(id)
            case .create: .create(name)
            case .namedCard(let name): .create(name)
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
        case adjustment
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
            case .adjustment: String(localized: "Adjustment")
            case .splitParent: String(localized: "Split total")
            case .unsupportedSplit: String(localized: "Incomplete or mixed split")
            case .invalid: String(localized: "Invalid transaction data")
            case .skippedAccount: String(localized: "Account skipped")
            case .excluded: String(localized: "Excluded from import")
            case .pending: source == .statements ? String(localized: "Pending") : String(localized: "Pending in Copilot")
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

    private struct StatementDuplicate: Hashable {
        let transaction: HistoryImportService.TransactionFingerprint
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
    private(set) var purchaseSigns: [Int: StatementHistoryImportFile.PurchaseSign] = [:]

    private let categoryDestinations: [SourceCategory: CategoryDestination]
    private let accountDestinations: [String: AccountDestination]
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
                requiresApprovedTransactionsForNewMonths: source == .rocketMoney || source == .statements
            )
        }
    }

    convenience init(statementFiles: [StatementHistoryImportFile], snapshot: HistoryImportService.Snapshot) {
        let rows = statementFiles.enumerated().flatMap { offset, file -> [HistoryImportRow] in
            guard case .ready(let rows) = file.result else { return [] }
            return rows.map { row in
                HistoryImportRow(
                    id: row.sourceLine * statementFiles.count + offset,
                    account: row.account, date: row.date, amount: row.amount, merchant: row.merchant,
                    category: row.category, notes: row.notes, tags: "", disposition: row.disposition,
                    dateText: row.dateText, amountText: row.amountText, validationIssue: row.validationIssue,
                    preservesSourceNote: !row.notes.isEmpty,
                    statement: .init(
                        fileID: file.id, fileName: file.name, sourceLine: row.sourceLine,
                        canApplyPurchaseSign: row.canApplyPurchaseSign, isAdjustment: row.isAdjustment
                    )
                )
            }
        }
        self.init(source: .statements, rows: rows, snapshot: snapshot)
    }

    var items: [Item] {
        let baseItems = rows.map { baseItem(for: $0) }
        guard source == .statements else { return baseItems }

        var firstFileByTransaction: [StatementDuplicate: Int] = [:]
        return baseItems.map { item in
            guard var entry = item.entry, let fileID = item.row.statement?.fileID,
                  let date = item.row.date, let amount = item.row.amount,
                  let fingerprint = HistoryImportService.TransactionFingerprint(
                      date: date, amount: NSDecimalNumber(decimal: amount).doubleValue, merchant: item.row.merchant
                  )
            else { return item }

            let card = Self.duplicateTarget(for: entry.card)
            let key = StatementDuplicate(transaction: fingerprint, card: card, kind: entry.kind)
            let firstFile = firstFileByTransaction[key, default: fileID]
            firstFileByTransaction[key] = firstFile
            guard firstFile != fileID else { return item }
            guard duplicateApprovals[item.id] == DuplicateApproval(card: card, kind: entry.kind) else {
                return Item(row: item.row, status: .possibleDuplicate, entry: nil)
            }
            entry.acceptsPossibleDuplicate = true
            return Item(row: item.row, status: .ready, entry: entry)
        }
    }

    func item(for row: HistoryImportRow) -> Item {
        if row.statement != nil, let item = items.first(where: { $0.id == row.id }) {
            return item
        }
        return baseItem(for: row)
    }

    private func baseItem(for row: HistoryImportRow) -> Item {
        let status: Status

        if row.disposition == .invalid {
            status = .invalid
        } else if row.disposition == .transfer {
            status = .transfer
        } else if row.disposition == .openingBalance {
            status = .openingBalance
        } else if row.statement?.isAdjustment == true {
            status = .adjustment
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
        if let statement = row.statement, statement.canApplyPurchaseSign, let amount = row.amount,
           let sign = purchaseSigns[statement.fileID], sign == (amount < 0 ? .negative : .positive) {
            return .purchase
        }
        return nil
    }

    func setPurchaseSign(_ sign: StatementHistoryImportFile.PurchaseSign?, for fileID: Int) {
        purchaseSigns[fileID] = sign
    }

    func retainStatementSelections(from previous: HistoryImportReview) {
        for account in accounts where previous.accountDestinations[account] != nil {
            accountMappings[account] = previous.accountMappings[account]
        }
        for (category, destination) in previous.categoryDestinations where categoryDestinations[category] != nil {
            // Preserve the user's mapping, unless new data made the original creation ambiguous.
            if previous.categoryMappings[category] != .create
                || (destination.name == categoryDestinations[category]?.name && canCreateCategory(category)) {
                categoryMappings[category] = previous.categoryMappings[category]
            }
        }
        purchaseSigns = previous.purchaseSigns
        kinds = previous.kinds
        categories = Self.sortedCategories(categories + previous.categories)
        excludedRowIDs = previous.excludedRowIDs
        duplicateApprovals = previous.duplicateApprovals
        if let planning, let old = previous.planning {
            let knownMonths = Set(old.months.map(\.id))
            planning.includesMonthlyBudgets = old.includesMonthlyBudgets
            planning.selectedMonths.subtract(knownMonths)
            planning.selectedMonths.formUnion(old.selectedMonths)
            planning.selectedBudgetIDs.merge(old.selectedBudgetIDs) { _, previous in previous }
            planning.selectedPresets = old.selectedPresets
        }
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
        duplicateApprovals[row.id] = DuplicateApproval(card: Self.duplicateTarget(for: card), kind: kind)
    }

    func setAccountMapping(_ mapping: Mapping?, for account: String) {
        accountMappings[account] = mapping
    }

    var proposedCardNames: [String] {
        let names = accounts.compactMap { account -> String? in
            guard case .create(let name) = cardTarget(for: account) else { return nil }
            return name
        }
        let sorted = Set(names).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        var seen: Set<String> = []
        return sorted.filter { seen.insert(HistoryImportService.normalizedName($0)).inserted }
    }

    func mappingForCardName(_ value: String) -> Mapping? {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let key = HistoryImportService.normalizedName(name)
        let matches = snapshot.cards.filter { HistoryImportService.normalizedName($0.name) == key }
        if matches.count > 1 { return nil }
        if let existing = matches.first { return .existing(existing.id) }
        let sharedName = proposedCardNames.first { HistoryImportService.normalizedName($0) == key }
        return .namedCard(sharedName ?? name)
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
            if let entry = item.entry { return entry }
            guard source != .statements, item.status == .possibleDuplicate,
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
        if kind != .income && Self.hasMappableCategory(row) {
            let sourceCategory = SourceCategory(row: row)
            guard let mapping = categoryMappings[sourceCategory], let destination = categoryDestinations[sourceCategory],
                  mapping != .create || destination.allowsCreation else {
                return Item(row: row, status: .needsCategory, entry: nil)
            }
            category = mapping.target(named: destination.name)
        }

        var acceptsPossibleDuplicate = false
        if case .existing(let cardID) = card, snapshot.isPossibleDuplicate(row, cardID: cardID, kind: kind) {
            acceptsPossibleDuplicate = duplicateApprovals[row.id] == DuplicateApproval(card: card, kind: kind)
            if !acceptsPossibleDuplicate && !includingPossibleDuplicate {
                return Item(row: row, status: .possibleDuplicate, entry: nil)
            }
        }

        var transaction = row
        if row.statement != nil, let amount = row.amount {
            transaction.amount = kind == .purchase ? -abs(amount) : abs(amount)
        }
        let entry = HistoryImportService.Entry(
            row: transaction,
            kind: kind,
            card: card,
            category: category,
            acceptsPossibleDuplicate: acceptsPossibleDuplicate
        )
        return Item(row: row, status: .ready, entry: entry)
    }

    private static func duplicateTarget(for target: HistoryImportService.Target) -> HistoryImportService.Target {
        if case .create(let name) = target { return .create(HistoryImportService.normalizedName(name)) }
        return target
    }

    private func cardTarget(for row: HistoryImportRow) -> HistoryImportService.Target? {
        cardTarget(for: accountKey(for: row))
    }

    private func cardTarget(for key: String) -> HistoryImportService.Target? {
        guard let destination = accountDestinations[key], let mapping = accountMappings[key],
              mapping != .create || destination.allowsCreation else { return nil }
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
        if let statement = row.statement {
            if row.account.isEmpty { return "file:\(statement.fileID)" }
            return "account:\(HistoryImportService.normalizedName(row.account))"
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
            let existing = Dictionary(grouping: cards) { HistoryImportService.normalizedName($0.name) }
            let grouped = Dictionary(grouping: rows) { accountKey(for: $0, source: source) }
            let unnamedFiles = Dictionary(grouping: grouped.values.compactMap(\.first).filter { $0.account.isEmpty }) {
                $0.statement?.fileName ?? ""
            }
            return grouped.compactMapValues { group in
                guard let row = group.first, let file = row.statement else { return nil }
                if row.account.isEmpty {
                    let hasSameName = (unnamedFiles[file.fileName]?.count ?? 0) > 1
                    let title = hasSameName ? String(localized: "\(file.fileName) (file \(file.fileID + 1))") : file.fileName
                    return AccountDestination(title: title, name: "", suggestedMapping: nil, allowsCreation: true)
                }
                let matches = existing[HistoryImportService.normalizedName(row.account)] ?? []
                let suggested: Mapping? = matches.count > 1 ? nil : matches.first.map { .existing($0.id) } ?? .create
                return AccountDestination(title: row.account, name: row.account, suggestedMapping: suggested, allowsCreation: true)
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
