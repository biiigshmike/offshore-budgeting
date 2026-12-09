import SwiftUI

struct StatementHistoryFileReview: View {
    let file: StatementHistoryImportFile
    let review: HistoryImportReview?
    let chooseDateOrder: (YNABRegisterImportParser.DateOrder) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("File", value: file.name)
            switch file.result {
            case .ready(let rows):
                if let review, rows.contains(where: \.canApplyPurchaseSign) {
                    Picker("Purchase Amounts", selection: purchaseSign(for: review)) {
                        Text("Review each row").tag(nil as StatementHistoryImportFile.PurchaseSign?)
                        Text("Negative amounts").tag(Optional(StatementHistoryImportFile.PurchaseSign.negative))
                        Text("Positive amounts").tag(Optional(StatementHistoryImportFile.PurchaseSign.positive))
                    }
                    .pickerStyle(.menu)
                }
            case .needsDateOrder:
                Menu("Choose Date Format") {
                    Button("Month / Day / Year") { chooseDateOrder(.monthDayYear) }
                    Button("Day / Month / Year") { chooseDateOrder(.dayMonthYear) }
                }
            case .failed(let message):
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func purchaseSign(for review: HistoryImportReview) -> Binding<StatementHistoryImportFile.PurchaseSign?> {
        Binding(
            get: { review.purchaseSigns[file.id] },
            set: { review.setPurchaseSign($0, for: file.id) }
        )
    }
}
