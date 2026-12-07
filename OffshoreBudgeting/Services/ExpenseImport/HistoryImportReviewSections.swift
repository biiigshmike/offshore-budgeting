import SwiftUI

struct HistoryImportReviewSections: View {
    let review: HistoryImportReview
    let items: [HistoryImportReview.Item]

    @State private var categoriesExpanded = false
    @State private var readyExpanded = false
    @State private var skippedExpanded = false

    var body: some View {
        let attention = items.filter { $0.status.needsAttention }
        let ready = items.filter { $0.status == .ready }
        let skipped = items.filter { $0.status != .ready && !$0.status.needsAttention }

        if !attention.isEmpty {
            Section("Needs Attention (\(attention.count))") {
                groupedRows(attention)
            }
            .accessibilityIdentifier(review.source.accessibilityID("needsAttention"))
        }

        if !review.accounts.isEmpty {
            Section("Match Accounts to Cards") {
                ForEach(review.accounts, id: \.self) { account in
                    HistoryImportMappingPicker(review: review, field: .account(account))
                }
            }
        }

        if !review.categories.isEmpty {
            Section {
                TrailingDisclosureRow(
                    title: String(localized: "Match Categories (\(review.categories.count))"),
                    isExpanded: $categoriesExpanded
                )

                if categoriesExpanded {
                    ForEach(review.categories) { category in
                        HistoryImportMappingPicker(review: review, field: .category(category))
                    }
                }
            }
        }

        if !ready.isEmpty {
            Section {
                TrailingDisclosureRow(
                    title: String(localized: "Ready to Import (\(ready.count))"),
                    isExpanded: $readyExpanded
                )
                .accessibilityIdentifier(review.source.accessibilityID("ready"))

                if readyExpanded {
                    groupedRows(ready)
                }
            }
        }

        if !skipped.isEmpty {
            Section {
                TrailingDisclosureRow(
                    title: String(localized: "Skipped (\(skipped.count))"),
                    isExpanded: $skippedExpanded
                )
                .accessibilityIdentifier(review.source.accessibilityID("skipped"))

                if skippedExpanded {
                    groupedRows(skipped)
                }
            }
        }
    }

    private func groupedRows(_ items: [HistoryImportReview.Item]) -> some View {
        let groups = Dictionary(grouping: items) { review.accountKey(for: $0.row) }
        let accounts = groups.keys.sorted {
            review.accountTitle(for: $0).localizedStandardCompare(review.accountTitle(for: $1)) == .orderedAscending
        }
        return ForEach(accounts, id: \.self) { account in
            if groups.count > 1 {
                Group {
                    if account.isEmpty {
                        Text("Account Missing")
                    } else {
                        Text(review.accountTitle(for: account))
                    }
                }
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            }
            ForEach(groups[account] ?? []) { item in
                rowLink(item)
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
                        if item.row.statementFileName == nil {
                            Text("Row \(item.row.id)")
                        } else {
                            Text("Unnamed Transaction")
                        }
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

                if let fileName = item.row.statementFileName, let rowNumber = item.row.statementRowNumber {
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            Text(fileName).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            Text("Row \(rowNumber)").fixedSize(horizontal: true, vertical: false)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fileName)
                            Text("Row \(rowNumber)")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

}
