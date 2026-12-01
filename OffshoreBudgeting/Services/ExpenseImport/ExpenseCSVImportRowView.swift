//
//  ExpenseCSVImportRowView.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/25/26.
//

import SwiftUI

struct ExpenseCSVImportRowView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let row: ExpenseCSVImportRow
    let canSelect: Bool
    let onToggleSelection: () -> Void
    let onOpenDetails: () -> Void

    var body: some View {
        rowLayout {
            Group {
                if canSelect {
                    Button(action: onToggleSelection) {
                        selectionLabel
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(row.includeInImport ? .isSelected : [])
                } else {
                    summary
                }
            }
            .accessibilityIdentifier("importRow_\(row.sourceLine)")

            Button(action: onOpenDetails) {
                Label(
                    row.isBlocked ? "View Source Details" : "Edit",
                    systemImage: row.isBlocked ? "info.circle" : "pencil.circle.fill"
                )
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(
                row.isBlocked ? "View Source Details for \(displayName)" : "Edit \(displayName)"
            )
            .accessibilityIdentifier("importRowDetails_\(row.sourceLine)")
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var selectionLabel: some View {
        #if targetEnvironment(macCatalyst)
        HStack(spacing: 12) {
            Image(systemName: row.includeInImport ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(row.includeInImport ? Color.accentColor : Color.secondary)
                .accessibilityHidden(true)
            summary
        }
        #else
        summary
        #endif
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            DatedAmountRowLayout(
                title: displayName,
                titleFont: .headline,
                date: row.finalDate,
                dateFont: .subheadline,
                category: row.selectedCategory,
                showsCategory: !row.isBlocked && row.kind == .expense,
                card: nil
            ) {
                Text(
                    CurrencyFormatter.normalizedCurrencyDisplayValue(row.finalAmount),
                    format: CurrencyFormatter.currencyStyle()
                )
                .font(.headline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            } details: { _ in
                Text(row.kind.title)
                    .foregroundStyle(.secondary)
            }

            if !row.isBlocked, row.kind == .expense, row.reconciliationAction != .none {
                Text(reconciliationSummary)
                    .foregroundStyle(.secondary)
            }

            if !row.isBlocked, row.rememberMapping {
                Text("Save for Future Imports")
                    .foregroundStyle(.secondary)
            }

            if let issue = row.reviewIssue {
                Text(issue)
                    .foregroundStyle(row.isBlocked ? Color.secondary : .red)
            } else if !canSelect {
                Text("Review reconciliation details.")
                    .foregroundStyle(.red)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var rowLayout: AnyLayout {
        if dynamicTypeSize.isAccessibilitySize {
            return AnyLayout(VStackLayout(alignment: .trailing, spacing: 4))
        }
        return AnyLayout(HStackLayout(alignment: .top, spacing: 8))
    }

    private var displayName: String {
        let name = row.finalMerchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.isEmpty else { return name }
        return row.kind == .income ? String(localized: "Unnamed Income") : String(localized: "Unnamed Transaction")
    }

    private var reconciliationSummary: String {
        let action: String
        let account: AllocationAccount?
        let amount: String
        if row.reconciliationAction == .split {
            action = String(localized: "Split")
            account = row.selectedSplitAccount
            amount = row.splitAmountText
        } else {
            action = String(localized: "Offset")
            account = row.selectedOffsetAccount
            amount = row.offsetAmountText
        }
        let detail = amount.isEmpty ? action : String(localized: "\(action) \(amount)")
        guard let account else { return detail }
        return String(localized: "\(detail) (\(account.name))")
    }
}
