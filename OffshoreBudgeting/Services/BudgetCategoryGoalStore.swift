import Foundation
import SwiftData

@MainActor
enum BudgetCategoryGoalStore {
    private enum SaveError: LocalizedError {
        case missingBudget, invalidGoals

        var errorDescription: String? {
            switch self {
            case .missingBudget: String(localized: "This budget is no longer available.")
            case .invalidGoals: String(localized: "Check the category goal amounts and try again.")
            }
        }
    }

    private static let legacyKeyPrefix = "categoryGoals.autoConfiguration."

    static func autoConfiguration(for budget: Budget, defaults: UserDefaults = .standard) -> CategoryGoalAutoConfigurationDraft {
        storedAutoConfiguration(for: budget, defaults: defaults)?.formattedForEditing() ?? CategoryGoalAutoConfigurationDraft()
    }

    static func storedAutoConfiguration(
        for budget: Budget,
        defaults: UserDefaults = .standard
    ) -> CategoryGoalAutoConfigurationDraft? {
        guard let data = budget.categoryGoalAutoConfigurationData ?? legacyData(for: budget, defaults: defaults) else { return nil }
        return try? JSONDecoder().decode(CategoryGoalAutoConfigurationDraft.self, from: data)
    }

    static func migrateLegacyAutoConfigurations(
        workspaceIDs: Set<UUID>,
        modelContainer: ModelContainer,
        defaults: UserDefaults = .standard
    ) throws {
        guard !workspaceIDs.isEmpty else { return }
        let budgetIDs = defaults.dictionaryRepresentation().keys.compactMap { key -> UUID? in
            guard key.hasPrefix(legacyKeyPrefix) else { return nil }
            let identifiers = key.dropFirst(legacyKeyPrefix.count).split(separator: ".")
            guard identifiers.count == 2, let workspaceID = UUID(uuidString: String(identifiers[0])),
                  workspaceIDs.contains(workspaceID) else { return nil }
            return UUID(uuidString: String(identifiers[1]))
        }
        guard !budgetIDs.isEmpty else { return }

        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        let descriptor = FetchDescriptor<Budget>(predicate: #Predicate {
            budgetIDs.contains($0.id) && $0.categoryGoalAutoConfigurationData == nil
        })
        for budget in try context.fetch(descriptor) {
            guard let workspaceID = budget.workspace?.id, workspaceIDs.contains(workspaceID),
                  let data = legacyData(for: budget, defaults: defaults),
                  (try? JSONDecoder().decode(CategoryGoalAutoConfigurationDraft.self, from: data)) != nil else { continue }
            budget.categoryGoalAutoConfigurationData = data
        }
        if context.hasChanges { try context.save() }
    }

    private static func legacyData(for budget: Budget, defaults: UserDefaults) -> Data? {
        guard let workspaceID = budget.workspace?.id else { return nil }
        return defaults.data(forKey: "\(legacyKeyPrefix)\(workspaceID.uuidString).\(budget.id.uuidString)")
    }

    /// Shared on-demand history lookup for creation and existing-budget editors.
    static func maximumSuggestions(
        workspace: Workspace, categories: [Category], startDate: Date, endDate: Date,
        excludingBudgetID: UUID? = nil, modelContext: ModelContext
    ) throws -> [UUID: CategoryGoalSuggestion] {
        let workspaceID = workspace.id
        let cutoff = min(Calendar.current.startOfDay(for: startDate), Calendar.current.startOfDay(for: .now))
        let budgets = try modelContext.fetch(FetchDescriptor<Budget>(predicate: #Predicate {
            $0.workspace?.id == workspaceID && $0.startDate < cutoff
        }))
        let planned = try modelContext.fetch(FetchDescriptor<PlannedExpense>(predicate: #Predicate {
            $0.workspace?.id == workspaceID && $0.expenseDate < cutoff
        }))
        let variable = try modelContext.fetch(FetchDescriptor<VariableExpense>(predicate: #Predicate {
            $0.workspace?.id == workspaceID && $0.transactionDate < cutoff
        }))
        let settings = workspace.categoryGoalAutoConfiguration
        return CategoryGoalSuggestionCalculator.calculate(
            workspaceID: workspaceID,
            budgets: budgets.filter { $0.id != excludingBudgetID },
            categories: categories,
            plannedExpenses: planned,
            variableExpenses: variable,
            startDate: startDate,
            endDate: endDate,
            historyCount: settings.historyCount,
            cushionPercent: settings.cushionPercent
        )
    }

    /// Previews only spending that will participate in the new budget's category totals.
    static func plannedContributions(
        presets: [Preset],
        selectedPresetIDs: Set<UUID>,
        selectedCardIDs: Set<UUID>,
        workspaceID: UUID,
        startDate: Date,
        endDate: Date,
        calendar: Calendar = .current
    ) -> [UUID: Double] {
        var totals: [UUID: Double] = [:]
        for preset in presets {
            guard selectedPresetIDs.contains(preset.id), !preset.isArchived,
                  preset.workspace?.id == workspaceID,
                  let card = preset.defaultCard, card.workspace?.id == workspaceID,
                  selectedCardIDs.contains(card.id),
                  let category = preset.defaultCategory, category.workspace?.id == workspaceID else { continue }
            let count = PresetScheduleEngine.occurrences(
                for: preset, startDate: startDate, endDate: endDate, calendar: calendar
            ).count
            guard count > 0 else { continue }
            totals[category.id, default: 0] += preset.plannedAmount * Double(count)
        }
        return totals
    }

    static func drafts(for budget: Budget) -> [UUID: CategoryGoalDraft] {
        var result: [UUID: CategoryGoalDraft] = [:]
        for goal in budget.categoryLimits ?? [] {
            guard let category = goal.category,
                  category.workspace?.id == budget.workspace?.id,
                  result[category.id] == nil else { continue }
            result[category.id] = CategoryGoalDraft(minimum: goal.minAmount, maximum: goal.maxAmount)
        }
        return result
    }

    static func save(
        _ drafts: [UUID: CategoryGoalDraft],
        autoConfiguration: CategoryGoalAutoConfigurationDraft,
        categoryIDs: Set<UUID>,
        budgetID: UUID,
        workspaceID: UUID,
        modelContainer: ModelContainer
    ) throws {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        var budgetDescriptor = FetchDescriptor<Budget>(predicate: #Predicate {
            $0.id == budgetID && $0.workspace?.id == workspaceID
        })
        budgetDescriptor.fetchLimit = 1
        guard let budget = try context.fetch(budgetDescriptor).first else { throw SaveError.missingBudget }
        let categories = try context.fetch(FetchDescriptor<Category>(predicate: #Predicate { $0.workspace?.id == workspaceID }))
        guard apply(
            drafts, autoConfiguration: autoConfiguration,
            categories: categories.filter { categoryIDs.contains($0.id) },
            budget: budget, workspaceID: workspaceID, modelContext: context
        ) else { throw SaveError.invalidGoals }
        try context.save()
    }

    /// Applies only explicitly supplied categories in this budget's workspace.
    /// Other budgets, hidden categories, and historical expenses are untouched.
    @discardableResult
    static func apply(
        _ drafts: [UUID: CategoryGoalDraft],
        autoConfiguration: CategoryGoalAutoConfigurationDraft? = nil,
        categories: [Category],
        budget: Budget,
        workspaceID: UUID,
        modelContext: ModelContext
    ) -> Bool {
        guard budget.workspace?.id == workspaceID, drafts.values.allSatisfy(\.isValid) else { return false }
        if let autoConfiguration, autoConfiguration.hasChoice {
            guard let data = try? JSONEncoder().encode(autoConfiguration.normalizedForStorage()) else { return false }
            budget.categoryGoalAutoConfigurationData = data
        }

        for category in categories where category.workspace?.id == workspaceID {
            guard let draft = drafts[category.id] else { continue }
            let existing = (budget.categoryLimits ?? []).first { $0.category?.id == category.id }

            if let existing {
                if !draft.hasValues {
                    modelContext.delete(existing)
                } else {
                    existing.minAmount = draft.minimum
                    existing.maxAmount = draft.maximum
                }
            } else if draft.hasValues {
                modelContext.insert(BudgetCategoryLimit(
                    minAmount: draft.minimum,
                    maxAmount: draft.maximum,
                    budget: budget,
                    category: category
                ))
            }
        }
        return true
    }
}
