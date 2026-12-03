import SwiftUI

struct MonarchImportReceiptSection: View {
    let receipt: MonarchImportReceipt
    let workspaceName: String

    var body: some View {
        Section {
            Label {
                if receipt.importedCount > 0 {
                    Text("Imported into \(workspaceName)")
                } else {
                    Text("No new transactions to import")
                }
            } icon: {
                Image(systemName: receipt.importedCount > 0 ? "checkmark.circle.fill" : "info.circle")
                    .foregroundStyle(.tint)
            }
            .font(.headline)
            .accessibilityIdentifier("monarchImport.receipt")

            LabeledContent("Transactions", value: receipt.importedCount.formatted())
                .accessibilityIdentifier("monarchImport.receipt.importedCount")
            LabeledContent("Cards used", value: receipt.cardCount.formatted())
            LabeledContent("Categories used", value: receipt.categoryCount.formatted())

            if let range = receipt.dateRange {
                LabeledContent("Date range") {
                    Text(range.lowerBound..<range.upperBound, format: Date.IntervalFormatStyle(date: .abbreviated))
                }
            }
        }

        if !receipt.skippedCounts.isEmpty {
            Section {
                ForEach(receipt.skippedCounts.keys.sorted { $0.title < $1.title }, id: \.self) { status in
                    LabeledContent(status.title, value: receipt.skippedCounts[status, default: 0].formatted())
                }
            } header: {
                Text("Skipped Rows")
            } footer: {
                Text("To review rows again, open Manage Workspaces, choose Import History, and select the same CSV.")
            }
        }
    }
}
