import SwiftUI

struct HistoryImportReviewSections: View {
    let review: HistoryImportReview
    let items: [HistoryImportReview.Item]

    @State private var expandedReadyAccounts: Set<String> = []
    @State private var expandedSkippedAccounts: Set<String> = []

    var body: some View {
        let attention = items.filter { $0.status.needsAttention }
        let ready = items.filter { $0.status == .ready }
        let skipped = items.filter { $0.status != .ready && !$0.status.needsAttention }

        if !review.accounts.isEmpty {
            Section {
                ForEach(review.accounts, id: \.self) { account in
                    HistoryImportMappingPicker(review: review, field: .account(account))
                }
            } header: {
                Text("Match Accounts to Cards")
                    .id(HistoryImportSection.accounts)
            } footer: {
                Text("Choose an Offshore card for each imported account. Your choice applies to all its transactions.")
            }
        }

        if !review.categories.isEmpty {
            Section {
                ForEach(review.categories) { category in
                    HistoryImportMappingPicker(review: review, field: .category(category))
                }
            } header: {
                Text("Match Categories")
                    .id(HistoryImportSection.categories)
            }
        }

        if !attention.isEmpty {
            Section {
                groupedRows(attention)
            } header: {
                Text("Needs Attention")
                    .id(HistoryImportSection.needsAttention)
            } footer: {
                Text("Rows that still need review will be left out.")
            }
            .accessibilityIdentifier(review.source.accessibilityID("needsAttention"))
        }

        if !ready.isEmpty {
            Section {
                groupedRows(ready, expandedAccounts: $expandedReadyAccounts)
            } header: {
                Text("Ready to Import")
                    .id(HistoryImportSection.readyToImport)
            }
        }

        if !skipped.isEmpty {
            Section {
                groupedRows(skipped, expandedAccounts: $expandedSkippedAccounts)
            } header: {
                Text("Skipped")
            }
        }
    }

    private func groupedRows(
        _ items: [HistoryImportReview.Item],
        expandedAccounts: Binding<Set<String>>? = nil
    ) -> some View {
        let groups = Dictionary(grouping: items) { review.accountKey(for: $0.row) }
        let accounts = groups.keys.sorted {
            review.accountTitle(for: $0).localizedStandardCompare(review.accountTitle(for: $1)) == .orderedAscending
        }
        return ForEach(accounts, id: \.self) { account in
            let title = account.isEmpty ? String(localized: "Account Missing") : review.accountTitle(for: account)
            if let expandedAccounts {
                TrailingDisclosureRow(title: title, isExpanded: Binding(
                    get: { expandedAccounts.wrappedValue.contains(account) },
                    set: { expanded in
                        if expanded {
                            expandedAccounts.wrappedValue.insert(account)
                        } else {
                            expandedAccounts.wrappedValue.remove(account)
                        }
                    }
                ))
            } else if groups.count > 1 {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            }

            if expandedAccounts?.wrappedValue.contains(account) ?? true {
                ForEach(groups[account] ?? []) { item in
                    rowLink(item)
                }
            }
        }
    }

    private func rowLink(_ item: HistoryImportReview.Item) -> some View {
        NavigationLink {
            HistoryImportRowDetail(review: review, row: item.row)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                LabeledContent {
                    Text(item.row.amountText)
                        .monospacedDigit()
                } label: {
                    if item.row.merchant.isEmpty {
                        Text("Row \(item.row.statement?.sourceLine ?? item.row.id)")
                    } else {
                        Text(item.row.merchant)
                    }
                }

                if item.status != .ready {
                    Text(item.row.validationIssue?.message ?? item.status.title(for: review.source))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text(review.accountTitle(for: review.accountKey(for: item.row)))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

}
