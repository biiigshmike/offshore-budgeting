import SwiftUI

struct StatementHistoryFilesSection: View {
    let files: [StatementHistoryImportFile]
    let isLoading: Bool
    let isReviewing: Bool
    let onChoose: () -> Void
    let onRemove: (StatementHistoryImportFile) -> Void
    let onChooseDateOrder: (StatementHistoryImportFile) -> Void
    let convention: (Int) -> Binding<StatementHistoryImportFile.PurchaseConvention>
    let onReview: () -> Void
    let onChangeFiles: () -> Void

    var body: some View {
        Section {
            ForEach(files) { file in
                VStack(alignment: .leading, spacing: 8) {
                    Text(file.name)
                        .font(.headline)
                    switch file.result {
                    case .ready(let rows):
                        Text("Rows: \(rows.count)")
                            .foregroundStyle(.secondary)
                        if !isReviewing && rows.contains(where: \.statementMayUseAmountConvention) {
                            Picker("Purchase Amounts", selection: convention(file.id)) {
                                Text("Review each row").tag(StatementHistoryImportFile.PurchaseConvention.reviewEach)
                                Text("Negative amounts").tag(StatementHistoryImportFile.PurchaseConvention.negative)
                                Text("Positive amounts").tag(StatementHistoryImportFile.PurchaseConvention.positive)
                            }
                            .accessibilityIdentifier("statementsImport.purchaseAmounts.\(file.id)")
                        }
                    case .needsDateOrder:
                        Button("Choose Date Format") { onChooseDateOrder(file) }
                    case .failed(let message):
                        Text(message)
                            .foregroundStyle(.secondary)
                    }
                    if !isReviewing {
                        Button {
                            onRemove(file)
                        } label: {
                            Text("Remove File")
                        }
                        .accessibilityLabel("Remove \(file.name)")
                    }
                }
                .buttonStyle(.borderless)
            }

            if isReviewing {
                Button("Change Files", action: onChangeFiles)
            } else if isLoading {
                ProgressView("Reading statements…")
            } else {
                Button(files.isEmpty ? "Choose Files" : "Add Files", systemImage: "doc", action: onChoose)
                    .accessibilityIdentifier(HistoryImportSource.statements.accessibilityID("chooseFile"))
                if !files.isEmpty {
                    Button("Review Statements", action: onReview)
                        .disabled(files.contains { $0.rows == nil })
                        .accessibilityIdentifier(HistoryImportSource.statements.accessibilityID("review"))
                }
            }
        } footer: {
            if !isReviewing {
                Text(HistoryImportSource.statements.exportInstructions)
            }
        }
        .disabled(isLoading)
    }
}
