import SwiftUI

struct ExpenseCSVImportSummaryView: View {
    let counts: [ExpenseCSVImportKind: Int]
    let skippedCount: Int

    private let kindOrder: [ExpenseCSVImportKind] = [.expense, .credit, .adjustment, .income]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent {
                Text(AppNumberFormat.integer(counts.values.reduce(0, +)))
                    .monospacedDigit()
                    .foregroundStyle(.tint)
            } label: {
                Text("Selected for Import")
            }
            .font(.headline)

            if counts.count == 1, let kind = counts.keys.first {
                Text(title(for: kind))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(kindOrder, id: \.self) { kind in
                    if let count = counts[kind] {
                        LabeledContent(title(for: kind), value: AppNumberFormat.integer(count))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }

            if skippedCount > 0 {
                LabeledContent("Skipped rows", value: AppNumberFormat.integer(skippedCount))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func title(for kind: ExpenseCSVImportKind) -> String {
        switch kind {
        case .expense: String(localized: "Expenses")
        case .credit: String(localized: "Credits")
        case .adjustment: String(localized: "Adjustments")
        case .income: String(localized: "Income")
        }
    }
}
