import SwiftData
import SwiftUI

struct WorkspaceImportHistoryView: View {
    let workspace: Workspace

    @Environment(\.dismiss) private var dismiss
    @Query private var records: [WorkspaceImportRecord]

    init(workspace: Workspace) {
        self.workspace = workspace
        let workspaceID = workspace.id
        _records = Query(
            filter: #Predicate<WorkspaceImportRecord> { $0.workspace?.id == workspaceID },
            sort: \WorkspaceImportRecord.importedAt,
            order: .reverse
        )
    }

    var body: some View {
        Group {
            if records.isEmpty {
                ContentUnavailableView("No imports yet", systemImage: "clock.arrow.circlepath")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(records) { record in
                    let details = record.details
                    NavigationLink {
                        receiptView(importedAt: record.importedAt, details: details)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title(for: details))
                            Text(record.importedAt, format: .dateTime.month().day().year().hour().minute())
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("workspace.importReceipt")
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("Past Imports")
        .toolbar {
            SheetCloseToolbarItem { dismiss() }
        }
    }

    private func title(for details: WorkspaceImportRecord.Details?) -> String {
        switch details {
        case .transactions(let source, _): source.displayName
        case .workspaceFile: String(localized: "Workspace File")
        case nil: String(localized: "Import Receipt")
        }
    }

    private func receiptView(importedAt: Date, details: WorkspaceImportRecord.Details?) -> some View {
        List {
            Section {
                LabeledContent("Imported") {
                    Text(importedAt, format: .dateTime.month().day().year().hour().minute())
                }
            }

            switch details {
            case .transactions(let source, let receipt):
                HistoryImportReceiptSection(
                    source: source,
                    receipt: receipt,
                    workspaceName: workspace.name,
                    showsReviewInstructions: false
                )
            case .workspaceFile(let counts):
                Section {
                    Label("Imported into \(workspace.name)", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                    LabeledContent("Records", value: AppNumberFormat.integer(counts.userVisibleTotalRecords))
                }
                WorkspaceImportCountsSection(counts: counts)
            case nil:
                Text("Receipt details are unavailable.")
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title(for: details))
        .navigationBarTitleDisplayMode(.inline)
    }
}
