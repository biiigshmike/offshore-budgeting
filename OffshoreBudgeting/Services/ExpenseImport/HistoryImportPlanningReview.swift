import Foundation
import Observation

@MainActor
@Observable
final class HistoryImportPlanningReview {
    struct Limits: Equatable {
        let minimum: Double?
        let maximum: Double?
        let hasConflict: Bool
    }

    struct BudgetSnapshot: Identifiable, Equatable {
        let id: UUID
        let name: String
        let range: ClosedRange<Date>
        let cardIDs: Set<UUID>
        let limits: [UUID: Limits]

        init(_ budget: Budget, calendar: Calendar = .current) {
            id = budget.id
            name = budget.name
            let first = calendar.startOfDay(for: budget.startDate)
            let last = calendar.startOfDay(for: budget.endDate)
            range = first...max(first, last)
            cardIDs = BudgetPlannedExpenseStore.linkedCardIDs(for: budget)
            let byCategory = Dictionary(grouping: (budget.categoryLimits ?? []).compactMap { limit in
                limit.category.map { ($0.id, limit) }
            }, by: \.0)
            limits = byCategory.compactMapValues { matches in
                matches.first.map { Limits(minimum: $0.1.minAmount, maximum: $0.1.maxAmount, hasConflict: matches.count > 1) }
            }
        }
    }

    struct Month: Identifiable {
        let range: ClosedRange<Date>
        let title: String
        let matches: [BudgetSnapshot]
        let overlaps: [BudgetSnapshot]

        var id: Date { range.lowerBound }
    }

    struct Limit: Identifiable {
        let id: Int
        let title: String
        let amount: Double
        let target: HistoryImportService.Target?
        let reason: String?
        let preselected: Bool
    }

    struct MonthChange {
        let range: ClosedRange<Date>
        let budgetID: UUID?
        let limits: [Limit]
    }

    struct Request {
        let months: [MonthChange]
        let expectedBudgets: [BudgetSnapshot]
        let cardTargets: Set<HistoryImportService.Target>
        let presets: [HistoryImportRecurringPresets.Suggestion]
        let latestTransactionDate: Date?
        let previewDate: Date
        let calendar: Calendar
        var isStatementImport = false

        var creates: Int { months.count(where: { $0.budgetID == nil }) }
        var limitCount: Int { months.reduce(0) { $0 + $1.limits.count } }
        var hasChanges: Bool {
            if creates > 0 || limitCount > 0 || !presets.isEmpty { return true }
            let hasNewCard = cardTargets.contains { target in
                if case .create = target { return true }
                return false
            }
            let existingCardIDs = Set(cardTargets.compactMap { target -> UUID? in
                guard case .existing(let id) = target else { return nil }
                return id
            })
            return months.contains { month in
                guard let budget = expectedBudgets.first(where: { $0.id == month.budgetID }) else { return false }
                return hasNewCard || !existingCardIDs.isSubset(of: budget.cardIDs)
            }
        }
    }

    let planRows: [YNABPlanImportRow]
    let months: [Month]
    let budgets: [BudgetSnapshot]
    let calendar: Calendar
    let previewDate: Date
    let requiresApprovedTransactionsForNewMonths: Bool
    let isStatementImport: Bool
    var selectedMonths: Set<Date>
    var selectedBudgetIDs: [Date: UUID]
    var limitSelections: [Int: Bool] = [:]
    var selectedPresets: Set<HistoryImportRecurringPresets.Suggestion.ID> = []
    private let planByMonth: [Date: [YNABPlanImportRow]]
    private let spendingCategories: Set<HistoryImportReview.SourceCategory>

    init(
        planRows: [YNABPlanImportRow], rows: [HistoryImportRow], budgets: [BudgetSnapshot],
        calendar localCalendar: Calendar = .current, now: Date = .now,
        requiresApprovedTransactionsForNewMonths: Bool = false,
        isStatementImport: Bool = false
    ) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = localCalendar.timeZone
        calendar.locale = localCalendar.locale
        self.planRows = planRows
        self.budgets = budgets
        self.requiresApprovedTransactionsForNewMonths = requiresApprovedTransactionsForNewMonths
        self.isStatementImport = isStatementImport
        self.calendar = calendar
        previewDate = now
        let datedRows = planRows.filter { $0.validationIssue == nil && Self.isCategory($0) }
        planByMonth = Dictionary(grouping: datedRows.compactMap { row in
            row.month.map { (Self.monthStart($0, calendar: calendar), row) }
        }, by: \.0).mapValues { $0.map(\.1) }
        let planDates = datedRows.compactMap { row in
            row.assigned.map({ $0 != 0 }) == true || row.activity.map({ $0 != 0 }) == true ? row.month : nil
        }
        let transactionDates = rows.filter { $0.disposition.allowsImport }.compactMap(\.date)
        let dates = Set((planDates + transactionDates).map { Self.monthStart($0, calendar: calendar) })
        let months = dates.sorted().map { start in
            let dates = BudgetingPeriod.monthly.defaultRange(containing: start, calendar: calendar)
            let range = dates.start...dates.end
            return Month(
                range: range,
                title: BudgetNameSuggestion.suggestedName(start: range.lowerBound, end: range.upperBound, calendar: calendar),
                matches: budgets.filter { $0.range == range },
                overlaps: budgets.filter { $0.range != range && $0.range.overlaps(range) }
            )
        }
        self.months = months
        selectedMonths = isStatementImport ? [] : Set(months.filter { $0.matches.isEmpty && $0.overlaps.isEmpty }.map(\.id))
        selectedBudgetIDs = Dictionary(uniqueKeysWithValues: months.compactMap { month in
            guard month.matches.count == 1, let match = month.matches.first else { return nil }
            return (month.id, match.id)
        })
        spendingCategories = Set(rows.filter { $0.disposition == .ready(.purchase) }.map(HistoryImportReview.SourceCategory.init(row:)))
    }

    var invalidPlanCount: Int { planRows.count(where: { $0.validationIssue != nil }) }

    static func isCategory(_ row: YNABPlanImportRow) -> Bool {
        let category = HistoryImportService.normalizedName(row.category)
        let group = HistoryImportService.normalizedName(row.categoryGroup)
        return !["", "ready to assign", "inflow", "income", "to be budgeted", "uncategorized", "category not needed"].contains(category)
            && !["inflow", "income", "credit card payments"].contains(group)
    }

    func destination(for month: Month) -> BudgetSnapshot? {
        month.matches.first { $0.id == selectedBudgetIDs[month.id] }
    }

    func limits(for month: Month, review: HistoryImportReview) -> [Limit] {
        let budget = destination(for: month)
        let candidates = (planByMonth[month.id] ?? []).compactMap { row -> (YNABPlanImportRow, HistoryImportReview.SourceCategory, Double, HistoryImportService.Target?)? in
            guard let assigned = row.assigned, assigned > 0 else { return nil }
            let amount = NSDecimalNumber(decimal: assigned).doubleValue
            guard amount.isFinite else { return nil }
            let category = HistoryImportReview.SourceCategory(name: row.category, group: row.categoryGroup)
            return (row, category, amount, review.categoryTarget(for: category))
        }
        let byDestination = Dictionary(grouping: candidates.compactMap { candidate in
            candidate.3.map { (Self.targetKey($0), candidate.2) }
        }, by: \.0).mapValues { Set($0.map(\.1)) }
        var shown: Set<String> = []
        return candidates.compactMap { row, source, amount, target in
            let key = target.map(Self.targetKey)
            var reason: String?
            if let key, (byDestination[key]?.count ?? 0) > 1 {
                reason = String(localized: "Multiple assignments map to this category. Change the category mappings to import a limit.")
            } else if let key, !shown.insert(key).inserted {
                return nil
            } else if target == nil {
                reason = String(localized: "Select a destination category to import this limit.")
            } else if let budget, let target, case .existing(let id) = target {
                if budget.limits[id]?.hasConflict == true {
                    reason = String(localized: "This budget has several limits for the same category.")
                } else if let minimum = budget.limits[id]?.minimum, amount < minimum {
                    reason = String(localized: "This maximum is below the budget’s existing minimum.")
                } else if budget.limits[id]?.maximum == amount {
                    reason = String(localized: "This limit is already set.")
                }
            }
            return Limit(id: row.id, title: source.title, amount: amount, target: target, reason: reason,
                         preselected: month.matches.isEmpty && spendingCategories.contains(source))
        }
    }

    func isSelected(_ limit: Limit) -> Bool {
        limit.reason == nil && (limitSelections[limit.id] ?? limit.preselected)
    }

    func needsApprovedTransactions(
        for month: Month, approvedMonthIDs: Set<Date>
    ) -> Bool {
        (isStatementImport || (requiresApprovedTransactionsForNewMonths && month.matches.isEmpty))
            && !approvedMonthIDs.contains(month.id)
    }

    func approvedMonthIDs(from items: [HistoryImportReview.Item]) -> Set<Date> {
        guard requiresApprovedTransactionsForNewMonths || isStatementImport else { return [] }
        return Set(items.compactMap { item in
            item.entry?.row.date.map { Self.monthStart($0, calendar: calendar) }
        })
    }

    func visibleMonths(approvedMonthIDs: Set<Date>) -> [Month] {
        isStatementImport ? months.filter { approvedMonthIDs.contains($0.id) } : months
    }

    func cardTargets(for month: Month, items: [HistoryImportReview.Item]) -> Set<HistoryImportService.Target> {
        Set(items.compactMap { item in
            guard let entry = item.entry, let date = entry.row.date,
                  month.range.contains(calendar.startOfDay(for: date)) else { return nil }
            return entry.card
        })
    }

    func request(review: HistoryImportReview, items: [HistoryImportReview.Item], suggestions: [HistoryImportRecurringPresets.Suggestion]) -> Request {
        let cards = Set(items.compactMap(\.entry).map(\.card)).union(
            review.accountMappings.values.compactMap { mapping in
                guard case .existing(let id) = mapping else { return nil }
                return .existing(id)
            }
        )
        let approvedMonthIDs = approvedMonthIDs(from: items)
        let approved = months.compactMap { month -> MonthChange? in
            guard selectedMonths.contains(month.id),
                  !needsApprovedTransactions(for: month, approvedMonthIDs: approvedMonthIDs) else { return nil }
            let budget = destination(for: month)
            guard month.matches.isEmpty || budget != nil else { return nil }
            return MonthChange(range: month.range, budgetID: budget?.id, limits: limits(for: month, review: review).filter(isSelected))
        }
        let presets = suggestions.filter { suggestion in
            selectedPresets.contains(suggestion.id) && presetMatch(for: suggestion, review: review) != .conflict
        }
        return Request(
            months: approved,
            expectedBudgets: budgets,
            cardTargets: cards,
            presets: presets,
            latestTransactionDate: isStatementImport ? items.compactMap { $0.entry?.row.date }.max() : review.latestPostedDate,
            previewDate: previewDate,
            calendar: calendar,
            isStatementImport: isStatementImport
        )
    }

    func presetMatch(for suggestion: HistoryImportRecurringPresets.Suggestion, review: HistoryImportReview) -> HistoryImportRecurringPresets.PresetMatch {
        HistoryImportRecurringPresets.presetMatch(
            for: suggestion, presets: review.snapshot.presets,
            cardID: Self.existingID(suggestion.card), categoryID: suggestion.category.flatMap(Self.existingID)
        )
    }

    private static func existingID(_ target: HistoryImportService.Target) -> UUID? {
        guard case .existing(let id) = target else { return nil }
        return id
    }

    private static func monthStart(_ date: Date, calendar: Calendar) -> Date {
        BudgetingPeriod.monthly.defaultRange(containing: date, calendar: calendar).start
    }

    private static func targetKey(_ target: HistoryImportService.Target) -> String {
        switch target {
        case .existing(let id): id.uuidString
        case .create(let name): HistoryImportService.normalizedName(name)
        }
    }
}
