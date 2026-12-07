import SwiftUI

struct HistoryImportRowDetail: View {
    let review: HistoryImportReview
    let row: HistoryImportRow

    var body: some View {
        let status = review.item(for: row).status
        List {
            Section("Transaction") {
                if let fileName = row.statementFileName {
                    LabeledContent("File", value: fileName)
                }
                LabeledContent("Row", value: (row.statementRowNumber ?? row.id).formatted())
                if !row.dateText.isEmpty { LabeledContent("Date", value: row.dateText) }
                if !row.amountText.isEmpty { LabeledContent("Amount", value: row.amountText) }
                if !row.account.isEmpty {
                    LabeledContent("Account", value: review.accountTitle(for: review.accountKey(for: row)))
                }
                if !row.category.isEmpty { LabeledContent("Category", value: row.category) }
                if !row.categoryGroup.isEmpty { LabeledContent("Category Group", value: row.categoryGroup) }
                if !row.notes.isEmpty { LabeledContent(review.source == .ynab ? "Memo" : "Notes", value: row.notes) }
                if !row.clearingStatus.isEmpty { LabeledContent("Clearing Status", value: row.clearingStatus) }
                if !row.sourceStatus.isEmpty { LabeledContent("Transaction Status", value: row.sourceStatus) }
                if !row.recurringAssociation.isEmpty { LabeledContent("Recurring", value: row.recurringAssociation) }
                if !row.tags.isEmpty { LabeledContent("Tags", value: row.tags) }
            }

            Section("Import") {
                LabeledContent("Status", value: row.validationIssue?.message ?? status.title(for: review.source))

                switch status {
                case .ready, .needsAccount, .needsCategory, .needsClassification, .possibleDuplicate:
                    if status == .needsAccount {
                        HistoryImportMappingPicker(review: review, field: .account(review.accountKey(for: row)))
                    }
                    if status == .needsCategory {
                        HistoryImportMappingPicker(review: review, field: .category(.init(row: row)))
                    }
                    if review.source == .statements, review.kind(for: row) != .income,
                       row.category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || HistoryImportService.normalizedName(row.category) == "uncategorized" {
                        HistoryImportMappingPicker(review: review, field: .rowCategory(row))
                    }
                    Picker("Transaction type", selection: classification) {
                        if review.kind(for: row) == nil {
                            Text("Choose a type").tag(nil as HistoryImportKind?)
                        }
                        if review.source == .statements || (row.amount ?? 0) < 0 {
                            Text("Purchase").tag(Optional(HistoryImportKind.purchase))
                        }
                        if review.source == .statements || (row.amount ?? 0) >= 0 {
                            Text("Refund").tag(Optional(HistoryImportKind.refund))
                            Text("Income").tag(Optional(HistoryImportKind.income))
                        }
                    }
                    .accessibilityIdentifier(review.source.accessibilityID("transactionType"))
                    if status == .possibleDuplicate {
                        Button("Keep This Transaction") { review.acceptPossibleDuplicate(row) }
                    }
                    Button("Skip This Row") { review.setExcluded(true, for: row) }
                case .excluded:
                    Button("Review This Row Again") { review.setExcluded(false, for: row) }
                case .invalid, .transfer, .skippedAccount, .openingBalance, .splitParent, .unsupportedSplit,
                     .pending, .excludedAtSource:
                    EmptyView()
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(row.merchant.isEmpty ? String(localized: "Transaction") : row.merchant)
    }

    private var classification: Binding<HistoryImportKind?> {
        Binding(
            get: { review.kind(for: row) },
            set: { if let kind = $0 { review.setKind(kind, for: row) } }
        )
    }
}
