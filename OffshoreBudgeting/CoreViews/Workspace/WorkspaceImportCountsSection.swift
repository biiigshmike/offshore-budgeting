import SwiftUI

struct WorkspaceImportCountsSection: View {
    let counts: WorkspaceArchivePayloadCounts

    var body: some View {
        Section("Counts") {
            ForEach(rows, id: \.title) { row in
                LabeledContent(row.title, value: AppNumberFormat.integer(row.count))
            }
        }
    }

    private var rows: [(title: String, count: Int)] {
        let rows = [
            (String(localized: "Budgets"), counts.budgets),
            (String(localized: "Budget Links"), counts.budgetCardLinks + counts.budgetPresetLinks + counts.budgetCategoryLimits),
            (String(localized: "Cards"), counts.cards),
            (String(localized: "Categories"), counts.categories),
            (String(localized: "Presets"), counts.presets),
            (String(localized: "Planned Expenses"), counts.plannedExpenses),
            (String(localized: "Variable Expenses"), counts.variableExpenses),
            (String(localized: "Reconciliation Records"), counts.allocationAccounts + counts.expenseAllocations + counts.allocationSettlements),
            (String(localized: "Savings Records"), counts.savingsAccounts + counts.savingsLedgerEntries),
            (String(localized: "Expense Import Rules"), counts.importMerchantRules),
            (String(localized: "Income Records"), counts.incomeSeries + counts.incomes)
        ]
        return rows.filter { $0.1 > 0 }
    }
}
