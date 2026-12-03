import SwiftUI

struct MonarchImportReviewSections: View {
    let review: MonarchImportReview
    let items: [MonarchImportReview.Item]

    var body: some View {
        let attention = items.filter { $0.status.needsAttention }
        let ready = items.filter { $0.status == .ready }
        let skipped = items.filter { $0.status != .ready && !$0.status.needsAttention }

        if !attention.isEmpty {
            Section("Needs Attention (\(attention.count))") {
                groupedRows(attention)
            }
            .accessibilityIdentifier("monarchImport.needsAttention")
        }

        if !review.accounts.isEmpty {
            Section("Match Accounts to Cards") {
                ForEach(review.accounts, id: \.self) { account in
                    MonarchImportMappingPicker(review: review, name: account, isAccount: true)
                }
            }
        }

        if !review.categories.isEmpty {
            Section {
                DisclosureGroup("Match Categories (\(review.categories.count))") {
                    ForEach(review.categories, id: \.self) { category in
                        MonarchImportMappingPicker(review: review, name: category, isAccount: false)
                    }
                }
            }
        }

        if !ready.isEmpty {
            Section {
                DisclosureGroup("Ready to Import (\(ready.count))") {
                    groupedRows(ready)
                }
                .accessibilityIdentifier("monarchImport.ready")
            }
        }

        if !skipped.isEmpty {
            Section {
                DisclosureGroup("Skipped (\(skipped.count))") {
                    groupedRows(skipped)
                }
                .accessibilityIdentifier("monarchImport.skipped")
            }
        }
    }

    private func groupedRows(_ items: [MonarchImportReview.Item]) -> some View {
        let groups = Dictionary(grouping: items, by: \.row.account)
        let accounts = groups.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return ForEach(accounts, id: \.self) { account in
            if groups.count > 1 {
                Group {
                    if account.isEmpty {
                        Text("Account Missing")
                    } else {
                        Text(account)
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

    private func rowLink(_ item: MonarchImportReview.Item) -> some View {
        NavigationLink {
            MonarchImportRowDetail(review: review, row: item.row)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                LabeledContent {
                    Text(item.row.amountText)
                        .monospacedDigit()
                } label: {
                    if item.row.merchant.isEmpty {
                        Text("Row \(item.row.id)")
                    } else {
                        Text(item.row.merchant)
                    }
                }

                if item.status != .ready {
                    Text(item.row.validationIssue?.message ?? item.status.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text(item.row.account)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

}
