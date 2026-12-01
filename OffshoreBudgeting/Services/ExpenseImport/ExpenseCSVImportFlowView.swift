import SwiftUI
import SwiftData
import PhotosUI
import Photos
import UniformTypeIdentifiers

struct ExpenseCSVImportFlowView: View {
    let workspace: Workspace
    let card: Card?
    let mode: ExpenseCSVImportViewModel.ImportMode
    let initialClipboardText: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @StateObject private var vm: ExpenseCSVImportViewModel

    @State private var showingFileImporter: Bool = false
    @State private var showingPhotoPicker: Bool = false
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var selectedFileName: String? = nil
    @State private var editingRow: ExpenseCSVImportRow?

    init(workspace: Workspace, card: Card, initialClipboardText: String? = nil) {
        self.workspace = workspace
        self.card = card
        self.mode = .cardTransactions
        self.initialClipboardText = initialClipboardText
        _vm = StateObject(wrappedValue: ExpenseCSVImportViewModel(mode: .cardTransactions))
    }

    init(workspace: Workspace, initialClipboardText: String? = nil) {
        self.workspace = workspace
        self.card = nil
        self.mode = .incomeOnly
        self.initialClipboardText = initialClipboardText
        _vm = StateObject(wrappedValue: ExpenseCSVImportViewModel(mode: .incomeOnly))
    }

    var body: some View {
        List(selection: nativeSelection) {
            Section {
                HStack {
                    Text(card == nil ? "Destination" : "Card")
                    Spacer()
                    Text(card?.name ?? String(localized: "Income"))
                        .foregroundStyle(.secondary)
                }
                .selectionDisabled()

                HStack {
                    Text("File")
                    Spacer()
                    Text(selectedFileName ?? String(localized: "None"))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .selectionDisabled()

                Menu {
                    Button {
                        showingFileImporter = true
                    } label: {
                        Label("Import from Files", systemImage: "doc")
                    }

                    Button {
                        showingPhotoPicker = true
                    } label: {
                        Label("Import from Photos", systemImage: "photo.on.rectangle")
                    }
                } label: {
                    Label(selectedFileName == nil ? "Choose Source" : "Choose Another Source", systemImage: "square.and.arrow.down")
                }
                .selectionDisabled()
            } header: {
                Text("Import")
            } footer: {
                if vm.state != .loaded {
                    Text(importHintText)
                }
            }

            if vm.state == .idle {
                Section {
                    Text(idlePromptText)
                        .foregroundStyle(.secondary)
                        .selectionDisabled()
                }
            }

            if vm.state == .loading {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Parsing file…")
                            .foregroundStyle(.secondary)
                    }
                    .selectionDisabled()
                }
            }

            if case .failed(let message) = vm.state {
                Section {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .selectionDisabled()
                } header: {
                    Text("Error")
                }
            }

            if vm.state == .loaded {
                if !vm.readyRows.isEmpty {
                    sectionView(title: "Ready to Import", rows: vm.readyRows)
                }

                if !vm.possibleMatchRows.isEmpty {
                    sectionView(title: "Possible Matches", rows: vm.possibleMatchRows)
                }

                if !vm.paymentRows.isEmpty {
                    sectionView(title: paymentSectionTitle, rows: vm.paymentRows)
                }

                if !vm.possibleDuplicateRows.isEmpty {
                    sectionView(title: "Possible Duplicates", rows: vm.possibleDuplicateRows)
                }

                if !vm.needsMoreDataRows.isEmpty {
                    sectionView(title: "Needs More Data", rows: vm.needsMoreDataRows)
                }

                let skippedRows = vm.blockedRows
                if !skippedRows.isEmpty {
                    sectionView(title: "Skipped (Expenses)", rows: skippedRows)
                }

                Section {
                    ExpenseCSVImportSummaryView(
                        counts: vm.selectedCountsByKind,
                        skippedCount: skippedRows.count
                    )
                    .selectionDisabled()
                    .accessibilityIdentifier("importSelectionSummary")
                }
            }
        }
        .listStyle(.insetGrouped)
        #if !targetEnvironment(macCatalyst)
        .environment(\.editMode, .constant(vm.state == .loaded ? .active : .inactive))
        #endif
        .tint(.accentColor)
        .navigationTitle(navigationTitle)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button("Import") {
                    vm.commitImport(workspace: workspace, card: card, modelContext: modelContext)
                    dismiss()
                }
                .disabled(!(vm.state == .loaded && vm.canCommit))
            }

            if vm.state == .loaded {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Select All", action: vm.selectAll)
                        .disabled(!vm.canSelectAll)
                        .accessibilityIdentifier("importSelectAll")
                    Spacer()
                    Button("Deselect All") { vm.setSelectedRowIDs([]) }
                        .disabled(!vm.canCommit)
                        .accessibilityIdentifier("importDeselectAll")
                }
            }
        }
        .sheet(item: $editingRow, onDismiss: { vm.setSelectedRowIDs(vm.selectedRowIDs) }) { row in
            NavigationStack {
                ExpenseCSVImportRowEditor(row: row, vm: vm)
            }
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.commaSeparatedText, .pdf, .image],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                selectedFileName = url.lastPathComponent
                vm.load(url: url, workspace: workspace, card: card, modelContext: modelContext, referenceDate: nil)

            case .failure(let error):
                vm.state = .failed(error.localizedDescription)
            }
        }
        .photosPicker(
            isPresented: $showingPhotoPicker,
            selection: $selectedPhotoItem,
            matching: .images,
            photoLibrary: .shared()
        )
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                await importFromPhotos(item: newItem)
            }
        }
        .onAppear {
            vm.prepare(workspace: workspace, modelContext: modelContext)

            let clipboard = (initialClipboardText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !clipboard.isEmpty, vm.state == .idle {
                selectedFileName = String(localized: "Clipboard")
                vm.loadClipboard(
                    text: clipboard,
                    workspace: workspace,
                    card: card,
                    modelContext: modelContext,
                    referenceDate: .now
                )
                return
            }

            #if DEBUG
            if vm.state == .idle,
               DebugSeeder.isScreenshotModeEnabledForDebugTools,
               let debugSampleURL = DebugSeeder.ensureDebugImportSampleCSV(modelContext: modelContext) {
                selectedFileName = "Debug Sample CSV"
                vm.load(
                    url: debugSampleURL,
                    workspace: workspace,
                    card: card,
                    modelContext: modelContext,
                    referenceDate: nil
                )
            }
            #endif
        }
    }

    // MARK: - Photos Import

    @MainActor
    private func importFromPhotos(item: PhotosPickerItem) async {
        defer {
            selectedPhotoItem = nil
        }

        do {
            vm.state = .loading

            guard let data = try await item.loadTransferable(type: Data.self), !data.isEmpty else {
                vm.state = .failed(String(localized: "No image data was returned from Photos."))
                return
            }

            let fileExtension = preferredImageExtension(for: item)
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("offshore-photo-import-\(UUID().uuidString).\(fileExtension)")

            try data.write(to: tempURL, options: .atomic)
            selectedFileName = String(localized: "Photo (\(tempURL.lastPathComponent))")
            let referenceDate = photoReferenceDate(for: item)
            vm.load(url: tempURL, workspace: workspace, card: card, modelContext: modelContext, referenceDate: referenceDate)
            try? FileManager.default.removeItem(at: tempURL)
        } catch {
            vm.state = .failed(String(localized: "Could not load the selected photo."))
        }
    }

    private func photoReferenceDate(for item: PhotosPickerItem) -> Date? {
        guard let identifier = item.itemIdentifier else { return nil }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil)
        guard let asset = assets.firstObject else { return nil }
        return asset.creationDate ?? asset.modificationDate
    }

    private func preferredImageExtension(for item: PhotosPickerItem) -> String {
        if let type = item.supportedContentTypes.first(where: { $0.conforms(to: .image) }),
           let ext = type.preferredFilenameExtension,
           !ext.isEmpty {
            return ext
        }
        return "jpg"
    }

    @ViewBuilder
    private func sectionView(title: LocalizedStringKey, rows: [ExpenseCSVImportRow]) -> some View {
        Section(title) {
            ForEach(rows) { row in
                let canSelect = vm.canSelect(row)
                ExpenseCSVImportRowView(row: row, canSelect: canSelect) {
                    vm.toggleRowSelection(row.id)
                } onOpenDetails: {
                    editingRow = row
                }
                .tag(row.id)
                .selectionDisabled(!canSelect)
            }
        }
    }

    private var nativeSelection: Binding<Set<UUID>>? {
        #if targetEnvironment(macCatalyst)
        // A pointer click on Catalyst's native checkmark can replace the list selection.
        nil
        #else
        Binding(get: { vm.selectedRowIDs }, set: vm.setSelectedRowIDs)
        #endif
    }

    private var navigationTitle: LocalizedStringKey {
        mode == .cardTransactions ? "Import Expenses" : "Import Income"
    }

    private var paymentSectionTitle: LocalizedStringKey {
        mode == .cardTransactions ? "Credits / Adjustments / Income" : "Income"
    }

    private var idlePromptText: LocalizedStringKey {
        mode == .cardTransactions
            ? "Choose a CSV, PDF, or image from Files or Photos to begin."
            : "Choose a CSV, PDF, or image from Files or Photos to begin. Expense rows will be skipped."
    }

    private var importHintText: LocalizedStringKey {
        mode == .cardTransactions
            ? "You can import one file at a time (CSV, PDF, or image) from Files or Photos. You will review everything before saving."
            : "You can import one file at a time (CSV, PDF, or image) from Files or Photos. Expense rows are skipped in Income import."
    }
}
