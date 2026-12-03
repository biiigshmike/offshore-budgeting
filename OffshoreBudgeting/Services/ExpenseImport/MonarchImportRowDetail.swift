import SwiftUI

struct MonarchImportRowDetail: View {
    let review: MonarchImportReview
    let row: MonarchImportRow

    var body: some View {
        let status = review.item(for: row).status
        List {
            Section("Transaction") {
                LabeledContent("Row", value: row.id.formatted())
                if !row.dateText.isEmpty { LabeledContent("Date", value: row.dateText) }
                if !row.amountText.isEmpty { LabeledContent("Amount", value: row.amountText) }
                if !row.account.isEmpty { LabeledContent("Account", value: row.account) }
                if !row.category.isEmpty { LabeledContent("Category", value: row.category) }
                if !row.originalDescription.isEmpty { LabeledContent("Original Description", value: row.originalDescription) }
                if !row.notes.isEmpty { LabeledContent("Notes", value: row.notes) }
                if !row.tags.isEmpty { LabeledContent("Tags", value: row.tags) }
            }

            Section("Import") {
                LabeledContent("Status", value: row.validationIssue?.message ?? status.title)

                switch status {
                case .ready, .needsAccount, .needsCategory, .needsClassification, .possibleDuplicate:
                    if status == .needsAccount {
                        MonarchImportMappingPicker(review: review, name: row.account, isAccount: true)
                    }
                    if status == .needsCategory {
                        MonarchImportMappingPicker(review: review, name: row.category, isAccount: false)
                    }
                    Picker("Transaction type", selection: classification) {
                        if review.kind(for: row) == nil {
                            Text("Choose a type").tag(nil as MonarchImportKind?)
                        }
                        if let amount = row.amount, amount < 0 {
                            Text("Purchase").tag(Optional(MonarchImportKind.purchase))
                        } else {
                            Text("Refund").tag(Optional(MonarchImportKind.refund))
                            Text("Income").tag(Optional(MonarchImportKind.income))
                        }
                    }
                    if status == .possibleDuplicate {
                        Button("Keep This Transaction") { review.acceptPossibleDuplicate(row) }
                    }
                    Button("Skip This Row") { review.setExcluded(true, for: row) }
                case .excluded:
                    Button("Review This Row Again") { review.setExcluded(false, for: row) }
                case .conflictingID:
                    Text("More than one transaction in the file uses this ID. Check the source file and try again.")
                        .foregroundStyle(.secondary)
                case .duplicate, .invalid, .transfer, .skippedAccount:
                    EmptyView()
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(row.merchant.isEmpty ? String(localized: "Transaction") : row.merchant)
    }

    private var classification: Binding<MonarchImportKind?> {
        Binding(
            get: { review.kind(for: row) },
            set: { if let kind = $0 { review.setKind(kind, for: row) } }
        )
    }
}
