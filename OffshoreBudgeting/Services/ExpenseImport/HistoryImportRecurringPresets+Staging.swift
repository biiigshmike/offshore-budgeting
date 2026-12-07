import Foundation
import SwiftData

extension HistoryImportRecurringPresets {
    struct ResolvedSuggestion {
        let suggestion: Suggestion
        let card: Card
        let category: Category?
    }

    enum FallbackReason: Hashable {
        case noEligibleBudget
        case overlappingBudgets
        case conflictingPreset
        case existingOccurrence
        case sourceNote

        var title: String {
            switch self {
            case .noEligibleBudget: String(localized: "No approved budget for this card and date")
            case .overlappingBudgets: String(localized: "Overlapping budgets for this card and date")
            case .conflictingPreset: String(localized: "A preset with the same name needs review")
            case .existingOccurrence: String(localized: "A planned expense already exists for this date")
            case .sourceNote: String(localized: "Kept in the ledger to preserve the source note")
            }
        }
    }

    struct StagingResult {
        fileprivate(set) var recordedRowIDs: Set<Int> = []
        fileprivate(set) var createdPresetCount = 0
        fileprivate(set) var upcomingCount = 0
        fileprivate(set) var fallbackByRowID: [Int: FallbackReason] = [:]
    }

    /// Stages against the caller's transaction. The import saves these writes together with its other rows.
    static func stage(
        _ resolved: [ResolvedSuggestion],
        approvedBudgetIDs: Set<UUID>,
        approvedRowIDs: Set<Int>,
        in workspace: Workspace,
        latestTransactionDate: Date?,
        today: Date = .now,
        calendar: Calendar = .current,
        modelContext: ModelContext
    ) throws -> StagingResult {
        guard !resolved.isEmpty else { return StagingResult() }
        let workspaceID = workspace.id
        let windows = try modelContext.fetch(FetchDescriptor<Budget>(
            predicate: #Predicate { $0.workspace?.id == workspaceID }
        )).filter { !$0.isDeleted }.compactMap { BudgetWindow(budget: $0, calendar: calendar) }
        let existingPresets = try modelContext.fetch(FetchDescriptor<Preset>(
            predicate: #Predicate { $0.workspace?.id == workspaceID }
        )).filter { !$0.isDeleted }
        var presetsByID = Dictionary(uniqueKeysWithValues: existingPresets.map { ($0.id, $0) })
        var presetDetails = existingPresets.map(PresetDetails.init(preset:))
        let existingExpenses = try modelContext.fetch(FetchDescriptor<PlannedExpense>(
            predicate: #Predicate { $0.workspace?.id == workspaceID }
        )).filter { !$0.isDeleted }
        var expensesByDay = Dictionary(grouping: existingExpenses) { calendar.startOfDay(for: $0.expenseDate) }
        let cutoff = max(calendar.startOfDay(for: today), latestTransactionDate.map { calendar.startOfDay(for: $0) } ?? .distantPast)
        let firstUpcomingDay = calendar.date(byAdding: .day, value: 1, to: cutoff)
        let futureDebits = try modelContext.fetch(FetchDescriptor<VariableExpense>(
            predicate: #Predicate { $0.workspace?.id == workspaceID && $0.transactionDate > cutoff }
        )).filter { !$0.isDeleted && $0.kind == .debit }
        let futureDebitsByDay = Dictionary(grouping: futureDebits) { calendar.startOfDay(for: $0.transactionDate) }
        var result = StagingResult()

        for value in resolved {
            guard !value.card.isDeleted, value.card.workspace?.id == workspaceID,
                  value.category == nil || (value.category?.workspace?.id == workspaceID && value.category?.isDeleted == false)
            else { throw HistoryImportService.ImportError.destinationUnavailable }
            if let category = value.category, category.isArchived {
                throw HistoryImportService.ImportError.archivedCategory(category.name)
            }

            let suggestion = value.suggestion
            let purchases = suggestion.purchases.filter { approvedRowIDs.contains($0.id) }
            let cardWindows = windows.filter { $0.cardIDs.contains(value.card.id) }
            let approvedWindows = cardWindows.filter { approvedBudgetIDs.contains($0.budget.id) }

            let sameNameChoice = presetMatch(
                for: suggestion, presets: presetDetails, cardID: value.card.id, categoryID: value.category?.id
            )
            let preset: Preset
            switch sameNameChoice {
            case .create:
                preset = makePreset(for: value, workspace: workspace)
                modelContext.insert(preset)
                presetsByID[preset.id] = preset
                presetDetails.append(PresetDetails(preset: preset))
                result.createdPresetCount += 1
            case .reuse(let id):
                guard let existing = presetsByID[id] else { throw HistoryImportService.ImportError.destinationUnavailable }
                preset = existing
            case .conflict:
                for purchase in purchases { result.fallbackByRowID[purchase.id] = .conflictingPreset }
                continue
            }

            guard !approvedWindows.isEmpty else {
                for purchase in purchases { result.fallbackByRowID[purchase.id] = .noEligibleBudget }
                continue
            }

            for purchase in purchases {
                guard !purchase.hasHistoryNote else {
                    result.fallbackByRowID[purchase.id] = .sourceNote
                    continue
                }
                let date = calendar.startOfDay(for: purchase.date)
                let containingWindows = cardWindows.filter { $0.contains(date) }
                guard containingWindows.count <= 1 else {
                    result.fallbackByRowID[purchase.id] = .overlappingBudgets
                    continue
                }
                guard let window = containingWindows.first, approvedBudgetIDs.contains(window.budget.id) else {
                    result.fallbackByRowID[purchase.id] = .noEligibleBudget
                    continue
                }

                let existing = matchingExpenses(on: date, for: value, preset: preset, expensesByDay: expensesByDay)
                let expense: PlannedExpense
                if existing.isEmpty {
                    expense = newExpense(on: date, budget: window.budget, preset: preset, workspace: workspace)
                    modelContext.insert(expense)
                    expensesByDay[date, default: []].append(expense)
                } else if existing.count == 1, let match = existing.first,
                          canRecord(match, budget: window.budget, preset: preset, suggestion: value) {
                    expense = match
                } else {
                    result.fallbackByRowID[purchase.id] = .existingOccurrence
                    continue
                }
                ensureLinked(preset, to: window.budget, modelContext: modelContext)
                expense.sourceBudgetID = window.budget.id
                expense.sourcePresetID = preset.id
                expense.actualAmount = NSDecimalNumber(decimal: suggestion.amount).doubleValue
                expense.recordedImportPayee = purchase.payee
                result.recordedRowIDs.insert(purchase.id)
            }

            guard let firstUpcomingDay else { continue }
            for window in approvedWindows where window.end >= firstUpcomingDay {
                let dates = PresetScheduleEngine.occurrences(
                    for: preset,
                    startDate: max(window.start, firstUpcomingDay),
                    endDate: window.end,
                    calendar: calendar
                )
                for occurrence in dates {
                    let date = calendar.startOfDay(for: occurrence)
                    guard cardWindows.filter({ $0.contains(date) }).count == 1,
                          matchingExpenses(on: date, for: value, preset: preset, expensesByDay: expensesByDay).isEmpty,
                          !futureDebitsByDay[date, default: []].contains(where: {
                              $0.card?.id == value.card.id && suggestion.matchesPayee($0.descriptionText)
                                  && matches(amount: $0.spendingAmount(), expected: suggestion.amount)
                          })
                    else { continue }

                    ensureLinked(preset, to: window.budget, modelContext: modelContext)
                    let expense = newExpense(on: date, budget: window.budget, preset: preset, workspace: workspace)
                    modelContext.insert(expense)
                    expensesByDay[date, default: []].append(expense)
                    result.upcomingCount += 1
                }
            }
        }
        return result
    }

    private static func ensureLinked(_ preset: Preset, to budget: Budget, modelContext: ModelContext) {
        if !BudgetPresetApplicationService.isLinked(preset, to: budget) {
            modelContext.insert(BudgetPresetLink(budget: budget, preset: preset))
        }
    }

    private static func makePreset(for value: ResolvedSuggestion, workspace: Workspace) -> Preset {
        let day: Int
        let isLastDay: Bool
        switch value.suggestion.billingDay {
        case .day(let value):
            day = value
            isLastDay = false
        case .lastDay:
            day = 31
            isLastDay = true
        }
        return Preset(
            title: value.suggestion.title,
            plannedAmount: NSDecimalNumber(decimal: value.suggestion.amount).doubleValue,
            frequencyRaw: RecurrenceFrequency.monthly.rawValue,
            interval: 1,
            monthlyDayOfMonth: day,
            monthlyIsLastDay: isLastDay,
            workspace: workspace,
            defaultCard: value.card,
            defaultCategory: value.category
        )
    }

    private static func matchingExpenses(
        on date: Date,
        for value: ResolvedSuggestion,
        preset: Preset,
        expensesByDay: [Date: [PlannedExpense]]
    ) -> [PlannedExpense] {
        (expensesByDay[date] ?? []).filter {
            $0.sourcePresetID == preset.id || (
                $0.card?.id == value.card.id && value.suggestion.matchesPayee($0.title)
                    && matches(amount: $0.plannedAmount, expected: value.suggestion.amount)
            )
        }
    }

    private static func canRecord(
        _ expense: PlannedExpense,
        budget: Budget,
        preset: Preset,
        suggestion: ResolvedSuggestion
    ) -> Bool {
        (expense.sourceBudgetID == nil || expense.sourceBudgetID == budget.id)
            && (expense.sourcePresetID == nil || expense.sourcePresetID == preset.id)
            && expense.actualAmount == 0 && expense.recordedImportPayee == nil
            && expense.allocation == nil && expense.offsetSettlement == nil && expense.savingsLedgerEntry == nil
            && expense.card?.id == suggestion.card.id && expense.category?.id == suggestion.category?.id
            && suggestion.suggestion.matchesPayee(expense.title)
            && matches(amount: expense.plannedAmount, expected: suggestion.suggestion.amount)
    }

    private static func newExpense(on date: Date, budget: Budget, preset: Preset, workspace: Workspace) -> PlannedExpense {
        PlannedExpense(
            title: preset.title,
            plannedAmount: preset.plannedAmount,
            expenseDate: date,
            workspace: workspace,
            card: preset.defaultCard,
            category: preset.defaultCategory,
            sourcePresetID: preset.id,
            sourceBudgetID: budget.id
        )
    }

    private struct BudgetWindow {
        let budget: Budget
        let start: Date
        let end: Date
        let cardIDs: Set<UUID>

        init?(budget: Budget, calendar: Calendar) {
            let start = calendar.startOfDay(for: budget.startDate)
            let end = calendar.startOfDay(for: budget.endDate)
            guard start <= end else { return nil }
            self.budget = budget
            self.start = start
            self.end = end
            cardIDs = Set((budget.cardLinks ?? []).filter { !$0.isDeleted }.compactMap(\.card?.id))
        }

        func contains(_ date: Date) -> Bool { date >= start && date <= end }
    }
}
