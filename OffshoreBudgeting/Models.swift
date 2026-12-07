//  Models.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/20/26.
//

import Foundation
import SwiftData

// MARK: - Shared helpers

// MARK: - BudgetingPeriod

enum BudgetingPeriod: String, CaseIterable, Identifiable {
    case daily
    case weekly
    case monthly
    case quarterly
    case yearly

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .daily:
            return String(localized: "budgetingPeriod.daily", defaultValue: "Daily", comment: "Label for daily budgeting period.")
        case .weekly:
            return String(localized: "budgetingPeriod.weekly", defaultValue: "Weekly", comment: "Label for weekly budgeting period.")
        case .monthly:
            return String(localized: "budgetingPeriod.monthly", defaultValue: "Monthly", comment: "Label for monthly budgeting period.")
        case .quarterly:
            return String(localized: "budgetingPeriod.quarterly", defaultValue: "Quarterly", comment: "Label for quarterly budgeting period.")
        case .yearly:
            return String(localized: "budgetingPeriod.yearly", defaultValue: "Yearly", comment: "Label for yearly budgeting period.")
        }
    }

    var accessibilityLabel: String {
        displayTitle
    }

    nonisolated func defaultRange(
        containing date: Date, calendar: Calendar = .current, weeklyInterval: Int = 1
    ) -> (start: Date, end: Date) {
        let day = calendar.startOfDay(for: date)

        switch self {
        case .daily:
            return (start: day, end: day)

        case .weekly:
            let weekStart = startOfWeek(containing: day, calendar: calendar)
            let interval = DefaultBudgetingPeriod.weeklyIntervalBounds.contains(weeklyInterval) ? weeklyInterval : 1
            guard interval > 1 else {
                let end = calendar.date(byAdding: .day, value: 6, to: weekStart) ?? day
                return (start: weekStart, end: end)
            }

            // A fixed local calendar week keeps the cadence continuous across years.
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = calendar.timeZone
            let anchorDay = gregorian.date(from: DateComponents(year: 2000, month: 1, day: 3)) ?? weekStart
            let anchor = startOfWeek(containing: anchorDay, calendar: calendar)
            let anchorNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: anchor) ?? anchor
            let weekNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: weekStart) ?? weekStart
            let weeks = calendar.dateComponents([.weekOfYear], from: anchorNoon, to: weekNoon).weekOfYear ?? 0
            let offset = (weeks % interval + interval) % interval
            let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: weekStart) ?? weekStart
            let end = calendar.date(byAdding: .day, value: interval * 7 - 1, to: start) ?? day
            return (start: calendar.startOfDay(for: start), end: calendar.startOfDay(for: end))

        case .monthly:
            let start = startOfMonth(containing: day, calendar: calendar)
            let end = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: start) ?? day
            return (start: start, end: end)

        case .quarterly:
            let start = startOfQuarter(containing: day, calendar: calendar)
            let end = calendar.date(byAdding: DateComponents(month: 3, day: -1), to: start) ?? day
            return (start: start, end: end)

        case .yearly:
            let start = startOfYear(containing: day, calendar: calendar)
            let end = calendar.date(byAdding: DateComponents(year: 1, day: -1), to: start) ?? day
            return (start: start, end: end)
        }
    }

    // MARK: - Period boundaries

    nonisolated private func startOfWeek(containing date: Date, calendar: Calendar) -> Date {
        if let interval = calendar.dateInterval(of: .weekOfYear, for: date) {
            return calendar.startOfDay(for: interval.start)
        }

        // Fallback: if dateInterval fails, compute from the calendar's first weekday.
        let weekday = calendar.component(.weekday, from: date)
        let daysToSubtract = (weekday - calendar.firstWeekday + 7) % 7
        let start = calendar.date(byAdding: .day, value: -daysToSubtract, to: date) ?? date
        return calendar.startOfDay(for: start)
    }

    nonisolated private func startOfMonth(containing date: Date, calendar: Calendar) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? calendar.startOfDay(for: date)
    }

    nonisolated private func startOfQuarter(containing date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        let year = comps.year ?? calendar.component(.year, from: date)
        let month = comps.month ?? calendar.component(.month, from: date)

        let quarterStartMonth: Int
        switch month {
        case 1...3: quarterStartMonth = 1
        case 4...6: quarterStartMonth = 4
        case 7...9: quarterStartMonth = 7
        default: quarterStartMonth = 10
        }

        return calendar.date(from: DateComponents(year: year, month: quarterStartMonth, day: 1)) ?? calendar.startOfDay(for: date)
    }

    nonisolated private func startOfYear(containing date: Date, calendar: Calendar) -> Date {
        let year = calendar.component(.year, from: date)
        return calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? calendar.startOfDay(for: date)
    }
}

// MARK: - Budget name suggestion

enum BudgetNameSuggestion {
    static func suggestedName(start: Date, end: Date, calendar: Calendar = .current) -> String {
        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.startOfDay(for: end)

        if startDay == endDay {
            return formatSingleDay(startDay, calendar: calendar)
        }

        if isFullYear(start: startDay, end: endDay, calendar: calendar) {
            return yearString(for: startDay, calendar: calendar)
        }

        if let quarter = quarterStringIfFullQuarter(start: startDay, end: endDay, calendar: calendar) {
            return quarter
        }

        if let month = monthStringIfFullMonth(start: startDay, end: endDay, calendar: calendar) {
            return month
        }

        if isFullWeek(start: startDay, end: endDay, calendar: calendar) {
            return formatRange(start: startDay, end: endDay, includeYear: false, calendar: calendar)
        }

        let includeYear = calendar.component(.year, from: startDay) != calendar.component(.year, from: endDay)
        return formatRange(start: startDay, end: endDay, includeYear: includeYear, calendar: calendar)
    }

    // MARK: - Period detection

    private static func isFullWeek(start: Date, end: Date, calendar: Calendar) -> Bool {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: start) else { return false }
        let weekStart = calendar.startOfDay(for: interval.start)
        let weekEnd = calendar.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart

        return start == weekStart && end == calendar.startOfDay(for: weekEnd)
    }

    private static func isFullYear(start: Date, end: Date, calendar: Calendar) -> Bool {
        guard let interval = calendar.dateInterval(of: .year, for: start) else { return false }
        let yearStart = calendar.startOfDay(for: interval.start)
        let yearEnd = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? yearStart
        return start == yearStart && end == calendar.startOfDay(for: yearEnd)
    }

    private static func quarterStringIfFullQuarter(start: Date, end: Date, calendar: Calendar) -> String? {
        guard let interval = calendar.dateInterval(of: .quarter, for: start) else { return nil }
        let quarterStart = calendar.startOfDay(for: interval.start)
        let quarterEnd = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? quarterStart

        guard start == quarterStart && end == calendar.startOfDay(for: quarterEnd) else { return nil }

        let format = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .quarter(.abbreviated)
            .year()
        return start.formatted(format)
    }

    private static func monthStringIfFullMonth(start: Date, end: Date, calendar: Calendar) -> String? {
        guard let interval = calendar.dateInterval(of: .month, for: start) else { return nil }
        let monthStart = calendar.startOfDay(for: interval.start)
        let monthEnd = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? monthStart

        guard start == monthStart && end == calendar.startOfDay(for: monthEnd) else { return nil }
        return formatMonthYear(start, calendar: calendar)
    }

    // MARK: - Formatting

    private static func yearString(for date: Date, calendar: Calendar) -> String {
        localizedInt(calendar.component(.year, from: date))
    }

    private static func localizedInt(_ value: Int) -> String {
        AppNumberFormat.integer(value)
    }

    private static func formatMonthYear(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("yMMMM")
        return formatter.string(from: date)
    }

    private static func formatSingleDay(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("yMMMd")
        return formatter.string(from: date)
    }

    private static func formatRange(start: Date, end: Date, includeYear: Bool, calendar: Calendar) -> String {
        let sameMonth = calendar.component(.month, from: start) == calendar.component(.month, from: end)
        let sameYear = calendar.component(.year, from: start) == calendar.component(.year, from: end)

        let startFormatter = DateFormatter()
        let endFormatter = DateFormatter()

        startFormatter.calendar = calendar
        startFormatter.locale = .autoupdatingCurrent
        endFormatter.calendar = calendar
        endFormatter.locale = .autoupdatingCurrent

        if sameMonth && sameYear {
            startFormatter.setLocalizedDateFormatFromTemplate(includeYear ? "yMMMd" : "MMMd")
            endFormatter.setLocalizedDateFormatFromTemplate(includeYear ? "yd" : "d")
        } else if sameYear {
            startFormatter.setLocalizedDateFormatFromTemplate(includeYear ? "yMMMd" : "MMMd")
            endFormatter.setLocalizedDateFormatFromTemplate(includeYear ? "yMMMd" : "MMMd")
        } else {
            startFormatter.setLocalizedDateFormatFromTemplate("yMMMd")
            endFormatter.setLocalizedDateFormatFromTemplate("yMMMd")
        }

        return "\(startFormatter.string(from: start)) – \(endFormatter.string(from: end))"
    }
}

enum TransactionType: String, CaseIterable, Identifiable {
    case expense = "Expense"
    case income = "Income"
    var id: String { rawValue }
}

enum VariableExpenseKind: String, CaseIterable, Identifiable {
    case debit
    case credit
    case adjustment

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .debit:
            return String(localized: "Debit", defaultValue: "Debit", comment: "Variable expense kind label for debit card ledger entries.")
        case .credit:
            return String(localized: "Credit", defaultValue: "Credit", comment: "Variable expense kind label for credit card ledger entries.")
        case .adjustment:
            return String(localized: "Adjustment", defaultValue: "Adjustment", comment: "Variable expense kind label for balance-affecting non-spend card ledger entries.")
        }
    }
}

enum ExpenseScope: String, Identifiable {
    case planned
    case variable
    case unified
    var id: String { rawValue }
}

enum RecurrenceFrequency: String, CaseIterable, Identifiable {
    case none
    case daily
    case weekly
    case monthly
    case yearly

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none:
            return String(localized: "recurrence.none", defaultValue: "None", comment: "Recurrence frequency option for no repeat.")
        case .daily:
            return String(localized: "recurrence.daily", defaultValue: "Daily", comment: "Recurrence frequency option for daily repeat.")
        case .weekly:
            return String(localized: "recurrence.weekly", defaultValue: "Weekly", comment: "Recurrence frequency option for weekly repeat.")
        case .monthly:
            return String(localized: "recurrence.monthly", defaultValue: "Monthly", comment: "Recurrence frequency option for monthly repeat.")
        case .yearly:
            return String(localized: "recurrence.yearly", defaultValue: "Yearly", comment: "Recurrence frequency option for yearly repeat.")
        }
    }
}

// MARK: - Workspace

@Model
final class Workspace {

    var id: UUID = UUID()
    var name: String = ""
    var hexColor: String = "#3B82F6"

    // Defaulted scalar settings are additive for existing local and CloudKit stores.
    var categoryGoalSuggestMaximums: Bool = true
    var categoryGoalHistoryCount: Int = 3
    var categoryGoalCushionPercent: Double = 0

    var hideWorkspaceProgress: Bool? = nil

    // Permanent setup milestones. Additive defaults preserve existing local and CloudKit stores.
    var setupHasCreatedCard: Bool = false
    var setupHasCreatedCategory: Bool = false
    var setupHasCreatedPreset: Bool = false
    var setupHasCreatedIncome: Bool = false
    var setupHasCreatedBudget: Bool = false

    @Relationship(deleteRule: .cascade)
    var budgets: [Budget]? = nil

    @Relationship(deleteRule: .cascade)
    var cards: [Card]? = nil

    @Relationship(deleteRule: .cascade)
    var categories: [Category]? = nil

    @Relationship(deleteRule: .cascade)
    var presets: [Preset]? = nil

    @Relationship(deleteRule: .cascade)
    var incomes: [Income]? = nil

    @Relationship(deleteRule: .cascade)
    var incomeSeries: [IncomeSeries]? = nil

    @Relationship(deleteRule: .cascade)
    var plannedExpenses: [PlannedExpense]? = nil

    @Relationship(deleteRule: .cascade)
    var variableExpenses: [VariableExpense]? = nil

    @Relationship(deleteRule: .cascade)
    var allocationAccounts: [AllocationAccount]? = nil

    @Relationship(deleteRule: .cascade)
    var expenseAllocations: [ExpenseAllocation]? = nil

    @Relationship(deleteRule: .cascade)
    var allocationSettlements: [AllocationSettlement]? = nil

    @Relationship(deleteRule: .cascade)
    var savingsAccounts: [SavingsAccount]? = nil

    @Relationship(deleteRule: .cascade)
    var savingsLedgerEntries: [SavingsLedgerEntry]? = nil

    @Relationship(deleteRule: .cascade)
    var importMerchantRules: [ImportMerchantRule]? = nil

    @Relationship(deleteRule: .cascade)
    var importRecords: [WorkspaceImportRecord]? = nil

    // Retired assistant storage: preserve relationship names and cascades for existing stores.
    @Relationship(deleteRule: .cascade)
    var assistantAliasRules: [AssistantAliasRule]? = nil

    @Relationship(deleteRule: .cascade)
    var marinaChatSessions: [MarinaChatSession]? = nil

    init(id: UUID = UUID(), name: String, hexColor: String) {
        self.id = id
        self.name = name
        self.hexColor = hexColor
    }
}

// MARK: - Budget

@Model
final class Budget {

    var id: UUID = UUID()
    var name: String = ""

    var startDate: Date = Date.now
    var endDate: Date = Date.now
    var categoryGoalAutoConfigurationData: Data? = nil

    @Relationship(inverse: \Workspace.budgets)
    var workspace: Workspace? = nil

    @Relationship(deleteRule: .cascade)
    var cardLinks: [BudgetCardLink]? = nil

    @Relationship(deleteRule: .cascade)
    var presetLinks: [BudgetPresetLink]? = nil

    @Relationship(deleteRule: .cascade)
    var categoryLimits: [BudgetCategoryLimit]? = nil

    init(
        id: UUID = UUID(),
        name: String,
        startDate: Date,
        endDate: Date,
        workspace: Workspace? = nil
    ) {
        self.id = id
        self.name = name
        self.startDate = startDate
        self.endDate = endDate
        self.workspace = workspace
    }
}

// MARK: - Card

@Model
final class Card {

    var id: UUID = UUID()
    var name: String = ""

    var theme: String = "default"
    var effect: String = "none"

    @Relationship(inverse: \Workspace.cards)
    var workspace: Workspace? = nil

    @Relationship(deleteRule: .cascade)
    var budgetLinks: [BudgetCardLink]? = nil

    @Relationship(deleteRule: .cascade)
    var plannedExpenses: [PlannedExpense]? = nil

    @Relationship(deleteRule: .cascade)
    var variableExpenses: [VariableExpense]? = nil

    // IMPORTANT:
    // Do NOT annotate these with @Relationship(inverse:) on this toolchain.
    // The inverse is declared on Preset.defaultCard / Income.card instead.
    var defaultForPresets: [Preset]? = nil
    @Relationship(deleteRule: .cascade)
    var incomes: [Income]? = nil

    init(
        id: UUID = UUID(),
        name: String,
        theme: String = "default",
        effect: String = "none",
        workspace: Workspace? = nil
    ) {
        self.id = id
        self.name = name
        self.theme = theme
        self.effect = effect
        self.workspace = workspace
    }
}

// MARK: - BudgetCardLink (Join model)

@Model
final class BudgetCardLink {

    var id: UUID = UUID()

    @Relationship(inverse: \Budget.cardLinks)
    var budget: Budget? = nil

    @Relationship(inverse: \Card.budgetLinks)
    var card: Card? = nil

    init(id: UUID = UUID(), budget: Budget? = nil, card: Card? = nil) {
        self.id = id
        self.budget = budget
        self.card = card
    }
}

// MARK: - Category

@Model
final class Category {

    var id: UUID = UUID()
    var name: String = ""
    var hexColor: String = "#3B82F6"

    // MARK: - Archiving
    // When true, this category is hidden from new selection flows.
    // Archiving never removes the category from existing expenses, presets, or reports.
    var isArchived: Bool = false
    var archivedAt: Date? = nil

    // Keep this as a relationship, but do NOT specify inverse here.
    // The inverse is defined on ImportMerchantRule.preferredCategory.
    @Relationship
    var importMerchantRules: [ImportMerchantRule]? = nil

    @Relationship(inverse: \Workspace.categories)
    var workspace: Workspace? = nil

    @Relationship var budgetCategoryLimits: [BudgetCategoryLimit]? = nil
    @Relationship var plannedExpenses: [PlannedExpense]? = nil
    @Relationship var variableExpenses: [VariableExpense]? = nil

    // IMPORTANT:
    // Do NOT annotate with @Relationship(inverse:) here.
    // The inverse is declared on Preset.defaultCategory instead.
    var defaultForPresets: [Preset]? = nil

    init(
        id: UUID = UUID(),
        name: String,
        hexColor: String,
        workspace: Workspace? = nil,
        isArchived: Bool = false,
        archivedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.hexColor = hexColor
        self.workspace = workspace
        self.isArchived = isArchived
        self.archivedAt = archivedAt
    }
}

// MARK: - Preset

@Model
final class Preset {

    var id: UUID = UUID()
    var title: String = ""
    var plannedAmount: Double = 0

    // MARK: - Archiving
    // When true, this preset is hidden from normal selection/management flows.
    // Archiving never deletes any Planned Expenses that were already created from this preset.
    var isArchived: Bool = false
    var archivedAt: Date? = nil

    var frequencyRaw: String = RecurrenceFrequency.monthly.rawValue
    var interval: Int = 1
    var weeklyWeekday: Int = 6
    var monthlyDayOfMonth: Int = 15
    var monthlyIsLastDay: Bool = false
    var yearlyMonth: Int = 1
    var yearlyDayOfMonth: Int = 15

    @Relationship(inverse: \Workspace.presets)
    var workspace: Workspace? = nil

    // Inverse is defined here (to-one side). Card.defaultForPresets stays un-annotated.
    @Relationship(inverse: \Card.defaultForPresets)
    var defaultCard: Card? = nil

    // Inverse is defined here (to-one side). Category.defaultForPresets stays un-annotated.
    @Relationship(inverse: \Category.defaultForPresets)
    var defaultCategory: Category? = nil

    @Relationship var budgetPresetLinks: [BudgetPresetLink]? = nil

    init(
        id: UUID = UUID(),
        title: String,
        plannedAmount: Double,
        frequencyRaw: String = RecurrenceFrequency.monthly.rawValue,
        interval: Int = 1,
        weeklyWeekday: Int = 6,
        monthlyDayOfMonth: Int = 15,
        monthlyIsLastDay: Bool = false,
        yearlyMonth: Int = 1,
        yearlyDayOfMonth: Int = 15,
        workspace: Workspace? = nil,
        defaultCard: Card? = nil,
        defaultCategory: Category? = nil,
        isArchived: Bool = false,
        archivedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.plannedAmount = plannedAmount

        self.frequencyRaw = frequencyRaw
        self.interval = max(1, interval)
        self.weeklyWeekday = min(7, max(1, weeklyWeekday))
        
        self.monthlyDayOfMonth = min(31, max(1, monthlyDayOfMonth))

        self.monthlyIsLastDay = monthlyIsLastDay
        self.yearlyMonth = min(12, max(1, yearlyMonth))
        self.yearlyDayOfMonth = min(31, max(1, yearlyDayOfMonth))

        self.workspace = workspace
        self.defaultCard = defaultCard
        self.defaultCategory = defaultCategory

        self.isArchived = isArchived
        self.archivedAt = archivedAt
    }
}

extension Preset {
    var frequency: RecurrenceFrequency {
        RecurrenceFrequency(rawValue: frequencyRaw) ?? .monthly
    }
}

// MARK: - BudgetPresetLink

@Model
final class BudgetPresetLink {

    var id: UUID = UUID()

    @Relationship(inverse: \Budget.presetLinks)
    var budget: Budget? = nil

    @Relationship(inverse: \Preset.budgetPresetLinks)
    var preset: Preset? = nil

    init(id: UUID = UUID(), budget: Budget? = nil, preset: Preset? = nil) {
        self.id = id
        self.budget = budget
        self.preset = preset
    }
}

// MARK: - BudgetCategoryLimit

@Model
final class BudgetCategoryLimit {

    var id: UUID = UUID()

    var minAmount: Double? = nil
    var maxAmount: Double? = nil

    @Relationship(inverse: \Budget.categoryLimits)
    var budget: Budget? = nil

    @Relationship(inverse: \Category.budgetCategoryLimits)
    var category: Category? = nil

    init(
        id: UUID = UUID(),
        minAmount: Double? = nil,
        maxAmount: Double? = nil,
        budget: Budget? = nil,
        category: Category? = nil
    ) {
        self.id = id
        self.minAmount = minAmount
        self.maxAmount = maxAmount
        self.budget = budget
        self.category = category
    }
}

// MARK: - PlannedExpense

@Model
final class PlannedExpense {

    var id: UUID = UUID()
    var title: String = ""
    var plannedAmount: Double = 0
    var actualAmount: Double = 0
    var expenseDate: Date = Date.now

    @Relationship(inverse: \Workspace.plannedExpenses)
    var workspace: Workspace? = nil

    @Relationship(inverse: \Card.plannedExpenses)
    var card: Card? = nil

    @Relationship(inverse: \Category.plannedExpenses)
    var category: Category? = nil

    // IMPORTANT:
    // Keep this un-annotated on this toolchain to avoid circular macro expansion.
    // The inverse is declared on ExpenseAllocation.plannedExpense.
    var allocation: ExpenseAllocation? = nil

    // IMPORTANT:
    // Keep this un-annotated on this toolchain to avoid circular macro expansion.
    // The inverse is declared on AllocationSettlement.plannedExpense.
    var offsetSettlement: AllocationSettlement? = nil

    // IMPORTANT:
    // Keep this un-annotated on this toolchain to avoid circular macro expansion.
    // The inverse is declared on SavingsLedgerEntry.plannedExpense.
    var savingsLedgerEntry: SavingsLedgerEntry? = nil

    var sourcePresetID: UUID? = nil
    var sourceBudgetID: UUID? = nil
    /// Original payee when an imported transaction recorded this occurrence.
    var recordedImportPayee: String? = nil

    init(
        id: UUID = UUID(),
        title: String,
        plannedAmount: Double,
        actualAmount: Double = 0,
        expenseDate: Date,
        workspace: Workspace? = nil,
        card: Card? = nil,
        category: Category? = nil,
        sourcePresetID: UUID? = nil,
        sourceBudgetID: UUID? = nil,
        recordedImportPayee: String? = nil
    ) {
        self.id = id
        self.title = title
        self.plannedAmount = plannedAmount
        self.actualAmount = actualAmount
        self.expenseDate = expenseDate
        self.workspace = workspace
        self.card = card
        self.category = category
        self.sourcePresetID = sourcePresetID
        self.sourceBudgetID = sourceBudgetID
        self.recordedImportPayee = recordedImportPayee
    }
}

// MARK: - VariableExpense

@Model
final class VariableExpense {

    var id: UUID = UUID()
    var descriptionText: String = ""
    var amount: Double = 0
    var kindRaw: String = VariableExpenseKind.debit.rawValue
    var transactionDate: Date = Date.now
    var importSourceKey: String? = nil

    @Relationship(inverse: \Workspace.variableExpenses)
    var workspace: Workspace? = nil

    @Relationship(inverse: \Card.variableExpenses)
    var card: Card? = nil

    @Relationship(inverse: \Category.variableExpenses)
    var category: Category? = nil

    // IMPORTANT:
    // Keep this un-annotated on this toolchain to avoid circular macro expansion.
    // The inverse is declared on ExpenseAllocation.expense.
    var allocation: ExpenseAllocation? = nil

    // IMPORTANT:
    // Keep this un-annotated on this toolchain to avoid circular macro expansion.
    // The inverse is declared on AllocationSettlement.expense.
    var offsetSettlement: AllocationSettlement? = nil

    // IMPORTANT:
    // Keep this un-annotated on this toolchain to avoid circular macro expansion.
    // The inverse is declared on SavingsLedgerEntry.variableExpense.
    var savingsLedgerEntry: SavingsLedgerEntry? = nil

    init(
        id: UUID = UUID(),
        descriptionText: String,
        amount: Double,
        kindRaw: String = VariableExpenseKind.debit.rawValue,
        transactionDate: Date,
        workspace: Workspace? = nil,
        card: Card? = nil,
        category: Category? = nil
    ) {
        self.id = id
        self.descriptionText = descriptionText
        self.amount = amount
        self.kindRaw = kindRaw
        self.transactionDate = transactionDate
        self.workspace = workspace
        self.card = card
        self.category = category
    }
}

extension VariableExpense {
    var kind: VariableExpenseKind {
        get { VariableExpenseKind(rawValue: kindRaw) ?? .debit }
        set { kindRaw = newValue.rawValue }
    }

    nonisolated func spendingAmount() -> Double {
        guard kind == .debit else { return 0 }
        return abs(amount)
    }

    nonisolated func ledgerSignedAmount() -> Double {
        let normalizedAmount = abs(amount)
        switch kind {
        case .debit:
            return normalizedAmount
        case .credit:
            return -normalizedAmount
        case .adjustment:
            return normalizedAmount
        }
    }

    nonisolated func ledgerDisplayAmount() -> Double {
        abs(amount)
    }
}

// MARK: - AllocationAccount

@Model
final class AllocationAccount {

    var id: UUID = UUID()
    var name: String = ""
    var hexColor: String = "#3B82F6"
    var isArchived: Bool = false
    var archivedAt: Date? = nil

    @Relationship(inverse: \Workspace.allocationAccounts)
    var workspace: Workspace? = nil

    // IMPORTANT:
    // Keep these un-annotated on this toolchain.
    // The inverse is declared on ExpenseAllocation.account / AllocationSettlement.account.
    var expenseAllocations: [ExpenseAllocation]? = nil

    var settlements: [AllocationSettlement]? = nil

    init(
        id: UUID = UUID(),
        name: String,
        hexColor: String = "#3B82F6",
        isArchived: Bool = false,
        archivedAt: Date? = nil,
        workspace: Workspace? = nil
    ) {
        self.id = id
        self.name = name
        self.hexColor = hexColor
        self.isArchived = isArchived
        self.archivedAt = archivedAt
        self.workspace = workspace
    }
}

// MARK: - ExpenseAllocation

@Model
final class ExpenseAllocation {

    var id: UUID = UUID()
    var allocatedAmount: Double = 0
    var preservesGrossAmount: Bool = false
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    @Relationship(inverse: \Workspace.expenseAllocations)
    var workspace: Workspace? = nil

    @Relationship(inverse: \AllocationAccount.expenseAllocations)
    var account: AllocationAccount? = nil

    @Relationship(inverse: \VariableExpense.allocation)
    var expense: VariableExpense? = nil

    @Relationship(inverse: \PlannedExpense.allocation)
    var plannedExpense: PlannedExpense? = nil

    init(
        id: UUID = UUID(),
        allocatedAmount: Double,
        preservesGrossAmount: Bool = false,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        workspace: Workspace? = nil,
        account: AllocationAccount? = nil,
        expense: VariableExpense? = nil,
        plannedExpense: PlannedExpense? = nil
    ) {
        self.id = id
        self.allocatedAmount = allocatedAmount
        self.preservesGrossAmount = preservesGrossAmount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.workspace = workspace
        self.account = account
        self.expense = expense
        self.plannedExpense = plannedExpense
    }
}

// MARK: - AllocationSettlement

@Model
final class AllocationSettlement {

    var id: UUID = UUID()
    var date: Date = Date.now
    var note: String = ""
    var amount: Double = 0

    @Relationship(inverse: \Workspace.allocationSettlements)
    var workspace: Workspace? = nil

    @Relationship(inverse: \AllocationAccount.settlements)
    var account: AllocationAccount? = nil

    @Relationship(inverse: \VariableExpense.offsetSettlement)
    var expense: VariableExpense? = nil

    @Relationship(inverse: \PlannedExpense.offsetSettlement)
    var plannedExpense: PlannedExpense? = nil

    init(
        id: UUID = UUID(),
        date: Date,
        note: String,
        amount: Double,
        workspace: Workspace? = nil,
        account: AllocationAccount? = nil,
        expense: VariableExpense? = nil,
        plannedExpense: PlannedExpense? = nil
    ) {
        self.id = id
        self.date = date
        self.note = note
        self.amount = amount
        self.workspace = workspace
        self.account = account
        self.expense = expense
        self.plannedExpense = plannedExpense
    }
}

// MARK: - IncomeSeries

@Model
final class IncomeSeries {

    var id: UUID = UUID()

    var source: String = ""
    var amount: Double = 0
    var isPlanned: Bool = false

    var frequencyRaw: String = RecurrenceFrequency.none.rawValue
    var interval: Int = 1
    var weeklyWeekday: Int = 6
    var monthlyDayOfMonth: Int = 15
    var monthlyIsLastDay: Bool = false
    var yearlyMonth: Int = 1
    var yearlyDayOfMonth: Int = 15

    var startDate: Date = Date.now
    var endDate: Date = Date.now

    @Relationship(inverse: \Workspace.incomeSeries)
    var workspace: Workspace? = nil

    @Relationship(deleteRule: .cascade)
    var incomes: [Income]? = nil

    init(
        id: UUID = UUID(),
        source: String,
        amount: Double,
        isPlanned: Bool,
        frequencyRaw: String,
        interval: Int,
        weeklyWeekday: Int,
        monthlyDayOfMonth: Int,
        monthlyIsLastDay: Bool,
        yearlyMonth: Int,
        yearlyDayOfMonth: Int,
        startDate: Date,
        endDate: Date,
        workspace: Workspace? = nil
    ) {
        self.id = id
        self.source = source
        self.amount = amount
        self.isPlanned = isPlanned

        self.frequencyRaw = frequencyRaw
        self.interval = max(1, interval)
        self.weeklyWeekday = min(7, max(1, weeklyWeekday))
        self.monthlyDayOfMonth = min(31, max(1, monthlyDayOfMonth))
        self.monthlyIsLastDay = monthlyIsLastDay
        self.yearlyMonth = min(12, max(1, yearlyMonth))
        self.yearlyDayOfMonth = min(31, max(1, yearlyDayOfMonth))

        self.startDate = startDate
        self.endDate = endDate
        self.workspace = workspace
    }
}

// MARK: - Savings

enum SavingsLedgerEntryKind: String, CaseIterable, Identifiable {
    case periodClose
    case manualAdjustment
    case expenseOffset
    case reconciliationSettlement

    var id: String { rawValue }
}

@Model
final class SavingsAccount {

    var id: UUID = UUID()
    var name: String = "Savings Account"
    var total: Double = 0
    var didBackfillHistory: Bool = false
    var autoCaptureThroughDate: Date? = nil
    var requiresPeriodReview: Bool = true
    var requiresPeriodReviewChangedAt: Date? = nil
    var automaticPostingStartsAt: Date? = nil
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    @Relationship(inverse: \Workspace.savingsAccounts)
    var workspace: Workspace? = nil

    @Relationship(deleteRule: .cascade)
    var entries: [SavingsLedgerEntry]? = nil

    init(
        id: UUID = UUID(),
        name: String = "Savings Account",
        total: Double = 0,
        didBackfillHistory: Bool = false,
        autoCaptureThroughDate: Date? = nil,
        requiresPeriodReview: Bool = true,
        requiresPeriodReviewChangedAt: Date? = nil,
        automaticPostingStartsAt: Date? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        workspace: Workspace? = nil
    ) {
        self.id = id
        self.name = name
        self.total = total
        self.didBackfillHistory = didBackfillHistory
        self.autoCaptureThroughDate = autoCaptureThroughDate
        self.requiresPeriodReview = requiresPeriodReview
        self.requiresPeriodReviewChangedAt = requiresPeriodReviewChangedAt
        self.automaticPostingStartsAt = automaticPostingStartsAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.workspace = workspace
    }
}

@Model
final class SavingsLedgerEntry {

    var id: UUID = UUID()
    var date: Date = Date.now
    var amount: Double = 0
    var note: String = ""
    var kindRaw: String = SavingsLedgerEntryKind.manualAdjustment.rawValue
    var setAsideAsSavings: Bool? = nil
    var linkedAllocationSettlementID: UUID? = nil
    var periodStartDate: Date? = nil
    var periodEndDate: Date? = nil
    var reviewedAt: Date? = nil
    var reviewedCalculatedAmount: Double? = nil
    var reviewedInputFingerprint: String? = nil
    var correctedCloseAmount: Double? = nil
    var correctionExplanation: String? = nil
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    @Relationship(inverse: \Workspace.savingsLedgerEntries)
    var workspace: Workspace? = nil

    @Relationship(inverse: \SavingsAccount.entries)
    var account: SavingsAccount? = nil

    @Relationship(inverse: \VariableExpense.savingsLedgerEntry)
    var variableExpense: VariableExpense? = nil

    @Relationship(inverse: \PlannedExpense.savingsLedgerEntry)
    var plannedExpense: PlannedExpense? = nil

    init(
        id: UUID = UUID(),
        date: Date,
        amount: Double,
        note: String,
        kindRaw: String,
        setAsideAsSavings: Bool? = nil,
        linkedAllocationSettlementID: UUID? = nil,
        periodStartDate: Date? = nil,
        periodEndDate: Date? = nil,
        reviewedAt: Date? = nil,
        reviewedCalculatedAmount: Double? = nil,
        reviewedInputFingerprint: String? = nil,
        correctedCloseAmount: Double? = nil,
        correctionExplanation: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        workspace: Workspace? = nil,
        account: SavingsAccount? = nil,
        variableExpense: VariableExpense? = nil,
        plannedExpense: PlannedExpense? = nil
    ) {
        self.id = id
        self.date = date
        self.amount = amount
        self.note = note
        self.kindRaw = kindRaw
        self.setAsideAsSavings = setAsideAsSavings
        self.linkedAllocationSettlementID = linkedAllocationSettlementID
        self.periodStartDate = periodStartDate
        self.periodEndDate = periodEndDate
        self.reviewedAt = reviewedAt
        self.reviewedCalculatedAmount = reviewedCalculatedAmount
        self.reviewedInputFingerprint = reviewedInputFingerprint
        self.correctedCloseAmount = correctedCloseAmount
        self.correctionExplanation = correctionExplanation
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.workspace = workspace
        self.account = account
        self.variableExpense = variableExpense
        self.plannedExpense = plannedExpense
    }
}

extension SavingsLedgerEntry {
    static let setAsideDefaultNote = "Set Aside as Savings"

    var isSetAsideAsSavings: Bool {
        guard kind == .manualAdjustment else { return false }
        return setAsideAsSavings ?? (amount < 0 && (
            note == Self.setAsideDefaultNote || note == "Transfer to True Savings"
        ))
    }

    var kind: SavingsLedgerEntryKind {
        get { SavingsLedgerEntryKind(rawValue: kindRaw) ?? .manualAdjustment }
        set { kindRaw = newValue.rawValue }
    }
}

// MARK: - PlannedExpenseDeletionService

@MainActor
enum PlannedExpenseDeletionService {

    static func delete(_ expense: PlannedExpense, modelContext: ModelContext) {
        if let allocation = expense.allocation {
            expense.allocation = nil
            modelContext.delete(allocation)
        }

        if let offsetSettlement = expense.offsetSettlement {
            expense.offsetSettlement = nil
            modelContext.delete(offsetSettlement)
        }

        if let savingsEntry = expense.savingsLedgerEntry {
            expense.savingsLedgerEntry = nil
            modelContext.delete(savingsEntry)
        }

        modelContext.delete(expense)
    }
}

@MainActor
enum VariableExpenseDeletionService {

    static func delete(_ expense: VariableExpense, modelContext: ModelContext) {
        if let allocation = expense.allocation {
            expense.allocation = nil
            modelContext.delete(allocation)
        }

        if let offsetSettlement = expense.offsetSettlement {
            expense.offsetSettlement = nil
            modelContext.delete(offsetSettlement)
        }

        if let savingsEntry = expense.savingsLedgerEntry {
            expense.savingsLedgerEntry = nil
            modelContext.delete(savingsEntry)
        }

        modelContext.delete(expense)
    }
}

extension IncomeSeries {
    var frequency: RecurrenceFrequency {
        RecurrenceFrequency(rawValue: frequencyRaw) ?? .none
    }
}

// MARK : - Merchant Rule

@Model
final class ImportMerchantRule {

    var id: UUID = UUID()

    var merchantKey: String = ""
    var preferredName: String? = nil

    @Relationship(inverse: \Workspace.importMerchantRules)
    var workspace: Workspace? = nil

    // Define the inverse on the to-one side only.
    @Relationship(inverse: \Category.importMerchantRules)
    var preferredCategory: Category? = nil

    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
        id: UUID = UUID(),
        merchantKey: String,
        preferredName: String? = nil,
        preferredCategory: Category? = nil,
        workspace: Workspace? = nil,
        createdAt: Date = Date.now,
        updatedAt: Date = Date.now
    ) {
        self.id = id
        self.merchantKey = merchantKey
        self.preferredName = preferredName
        self.preferredCategory = preferredCategory
        self.workspace = workspace
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - Retired Assistant Alias Storage

// Compatibility only. Keep persisted names, fields, and relationships unchanged for local/iCloud upgrades.

enum MarinaAliasEntityType: String, Codable, CaseIterable, Identifiable {
    case card
    case category
    case incomeSource
    case merchant
    case budget
    case preset

    var id: String { rawValue }
}

@Model
final class AssistantAliasRule {

    var id: UUID = UUID()
    var aliasKey: String = ""
    var targetValue: String = ""
    var entityTypeRaw: String = MarinaAliasEntityType.category.rawValue

    @Relationship(inverse: \Workspace.assistantAliasRules)
    var workspace: Workspace? = nil

    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    var entityType: MarinaAliasEntityType {
        get { MarinaAliasEntityType(rawValue: entityTypeRaw) ?? .category }
        set { entityTypeRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        aliasKey: String,
        targetValue: String,
        entityType: MarinaAliasEntityType,
        workspace: Workspace? = nil,
        createdAt: Date = Date.now,
        updatedAt: Date = Date.now
    ) {
        self.id = id
        self.aliasKey = aliasKey
        self.targetValue = targetValue
        self.entityTypeRaw = entityType.rawValue
        self.workspace = workspace
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - Retired Chat Session Storage

// Compatibility only. Opaque payloads remain dormant; no chat runtime reads or writes them.

@Model
final class MarinaChatSession {

    var id: UUID = UUID()
    var title: String = ""
    var hasCustomTitle: Bool = false
    var visibleAnswersData: Data = Data()
    var followUpContextData: Data = Data()

    @Relationship(inverse: \Workspace.marinaChatSessions)
    var workspace: Workspace? = nil

    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var lastOpenedAt: Date = Date.now

    init(
        id: UUID = UUID(),
        title: String = "",
        hasCustomTitle: Bool = false,
        visibleAnswersData: Data = Data(),
        followUpContextData: Data = Data(),
        workspace: Workspace? = nil,
        createdAt: Date = Date.now,
        updatedAt: Date = Date.now,
        lastOpenedAt: Date = Date.now
    ) {
        self.id = id
        self.title = title
        self.hasCustomTitle = hasCustomTitle
        self.visibleAnswersData = visibleAnswersData
        self.followUpContextData = followUpContextData
        self.workspace = workspace
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastOpenedAt = lastOpenedAt
    }
}

// MARK: - Income

@Model
final class Income {

    var id: UUID = UUID()
    var source: String = ""
    var amount: Double = 0
    var date: Date = Date.now
    var isPlanned: Bool = false
    var isException: Bool = false
    var sourcePlannedIncomeID: UUID? = nil
    var importSourceKey: String? = nil

    @Relationship(inverse: \Workspace.incomes)
    var workspace: Workspace? = nil

    @Relationship(inverse: \IncomeSeries.incomes)
    var series: IncomeSeries? = nil

    // Inverse is defined here (to-one side). Card.incomes stays un-annotated.
    @Relationship(inverse: \Card.incomes)
    var card: Card? = nil

    init(
        id: UUID = UUID(),
        source: String,
        amount: Double,
        date: Date,
        isPlanned: Bool,
        isException: Bool = false,
        workspace: Workspace? = nil,
        series: IncomeSeries? = nil,
        card: Card? = nil,
        sourcePlannedIncomeID: UUID? = nil
    ) {
        self.id = id
        self.source = source
        self.amount = amount
        self.date = date
        self.isPlanned = isPlanned
        self.isException = isException
        self.workspace = workspace
        self.series = series
        self.card = card
        self.sourcePlannedIncomeID = sourcePlannedIncomeID
    }
}
