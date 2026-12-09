import SwiftUI

struct HistoryImportReceiptSection: View {
    let source: HistoryImportSource
    let receipt: HistoryImportReceipt
    let workspaceName: String
    var showsReviewInstructions = true

    var body: some View {
        Section {
            Label {
                if receipt.result.didSave {
                    Text("Imported into \(workspaceName)")
                } else {
                    Text("No new transactions to import")
                }
            } icon: {
                Image(systemName: receipt.result.didSave ? "checkmark.circle.fill" : "info.circle")
                    .foregroundStyle(.tint)
            }
            .font(.headline)
            .accessibilityIdentifier(source.accessibilityID("receipt"))

            LabeledContent("Transactions", value: receipt.importedCount.formatted())
                .accessibilityIdentifier(source.accessibilityID("receipt.importedCount"))
            LabeledContent("Cards used", value: receipt.cardCount.formatted())
            LabeledContent("Categories used", value: receipt.categoryCount.formatted())

            if let range = receipt.dateRange {
                LabeledContent("Date range") {
                    Text(range.lowerBound..<range.upperBound, format: Date.IntervalFormatStyle(date: .abbreviated))
                }
            }
        }

        if receipt.includesPlanning {
            Section("Budget Setup") {
                LabeledContent("Budgets created", value: receipt.result.createdBudgetCount.formatted())
                    .accessibilityIdentifier(source.accessibilityID("receipt.budgets"))
                if receipt.result.updatedBudgetCount > 0 {
                    LabeledContent("Budgets updated", value: receipt.result.updatedBudgetCount.formatted())
                }
                if source != .statements {
                    LabeledContent("Limits applied", value: receipt.result.appliedLimitCount.formatted())
                        .accessibilityIdentifier(source.accessibilityID("receipt.limits"))
                }
                LabeledContent("Presets created", value: receipt.result.createdPresetCount.formatted())
                    .accessibilityIdentifier(source.accessibilityID("receipt.presets"))
                LabeledContent("Recorded payments", value: receipt.result.recordedPaymentCount.formatted())
                    .accessibilityIdentifier(source.accessibilityID("receipt.recordedPayments"))
                LabeledContent("Upcoming bills", value: receipt.result.upcomingBillCount.formatted())
                ForEach(receipt.result.recurringFallbacks.keys.sorted(), id: \.self) { reason in
                    LabeledContent(reason, value: receipt.result.recurringFallbacks[reason, default: 0].formatted())
                }
            }
        }

        if !receipt.skippedCounts.isEmpty {
            Section {
                ForEach(receipt.skippedCounts.keys.sorted { $0.title(for: source) < $1.title(for: source) }, id: \.self) { status in
                    LabeledContent(status.title(for: source), value: receipt.skippedCounts[status, default: 0].formatted())
                }
            } header: {
                Text("Skipped Rows")
            } footer: {
                if showsReviewInstructions && source != .statements {
                    Text("To review rows again, open Manage Workspaces, choose Import from Another App, and select the same source and file.")
                }
            }
        }
    }
}
