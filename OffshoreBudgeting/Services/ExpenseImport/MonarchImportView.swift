import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct MonarchImportView: View {
    let workspace: Workspace
    let isOnboarding: Bool
    let onFinish: (MonarchImportReceipt?) -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var review: MonarchImportReview?
    @State private var receipt: MonarchImportReceipt?
    @State private var fileName: String?
    @State private var isChoosingFile = false
    @State private var isLoading = false
    @State private var isConfirming = false
    @State private var errorMessage: String?

    var body: some View {
        let items = review.map { review in review.rows.map { review.item(for: $0) } } ?? []
        let readyCount = items.count(where: { $0.status == .ready })

        List {
            if let receipt {
                MonarchImportReceiptSection(receipt: receipt, workspaceName: workspace.name)
            } else {
                fileSection

                if let review {
                    MonarchImportReviewSections(review: review, items: items)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Import from Monarch Money")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if receipt == nil && !isOnboarding {
                    Button("Cancel") { onFinish(nil) }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            actions(readyCount: readyCount)
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.commaSeparatedText]) { result in
            switch result {
            case .success(let url): load(url)
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
        #if OFFSHORE_SCREENSHOTS
        .onAppear {
            if review == nil, !isLoading, let sampleURL = DebugSeeder.ensureDebugMonarchImportSampleCSV() {
                load(sampleURL)
            }
        }
        #endif
        .alert("Couldn’t import history", isPresented: isShowingError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("Import selected transactions?", isPresented: $isConfirming) {
            Button("Import", action: commit)
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(confirmationMessage)
        }
    }

    private var fileSection: some View {
        Section {
            LabeledContent("Import into", value: workspace.name)
            if let fileName {
                LabeledContent("File", value: fileName)
            }
            if let range = review?.dateRange {
                LabeledContent("Date range") {
                    Text(range.lowerBound..<range.upperBound, format: Date.IntervalFormatStyle(date: .abbreviated))
                }
            }
            if isLoading {
                ProgressView("Reading CSV…")
            } else {
                Button(fileName == nil ? "Choose File" : "Choose Another File", systemImage: "doc", action: chooseFile)
                    .accessibilityIdentifier("monarchImport.chooseFile")
            }
            Link(
                "How to export from Monarch",
                destination: URL(string: "https://help.monarch.com/hc/en-us/articles/15526600975764-Downloading-Transaction-or-Account-History")!
            )
        } footer: {
            Text("In Monarch on the web, open Settings, then Data, and download transactions as a CSV.")
        }
    }

    private func actions(readyCount: Int) -> some View {
        VStack(spacing: 8) {
            if let receipt {
                Button {
                    onFinish(receipt)
                } label: {
                    Text(isOnboarding ? "Continue Setup" : "Done")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("monarchImport.continue")
            } else {
                if review != nil {
                    Button {
                        isConfirming = true
                    } label: {
                        Group {
                            if readyCount == 1 {
                                Text("Import 1 Transaction")
                            } else {
                                Text("Import \(readyCount) Transactions")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isLoading || readyCount == 0)
                    .accessibilityIdentifier("monarchImport.commit")
                }
                if isOnboarding {
                    Button("Continue Without Importing") { onFinish(nil) }
                        .accessibilityIdentifier("monarchImport.skip")
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private var isShowingError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private var readyEntries: [MonarchImportService.Entry] {
        guard let review else { return [] }
        return review.rows.compactMap { review.item(for: $0).entry }
    }

    private var confirmationMessage: String {
        let entries = readyEntries
        let cards = Self.creations(in: entries.map(\.card))
        let categories = Self.creations(in: entries.compactMap(\.category))
        return String(localized: "Import \(entries.count) transactions into \(workspace.name) and create \(cards) cards and \(categories) categories.")
    }

    private static func creations(in targets: [MonarchImportService.Target]) -> Int {
        let names = targets.compactMap { target -> String? in
            guard case .create(let name) = target else { return nil }
            return MonarchImportService.normalizedName(name)
        }
        return Set(names).count
    }

    private func chooseFile() {
        #if DEBUG
        if UITestSupport.isEnabled, ProcessInfo.processInfo.arguments.contains("-uiTestUseMonarchImportFixture") {
            do {
                load(try MonarchImportTestFixture.fileURL())
            } catch {
                errorMessage = error.localizedDescription
            }
            return
        }
        #endif

        isChoosingFile = true
    }

    private func load(_ url: URL) {
        isLoading = true
        Task {
            defer { isLoading = false }
            do {
                let rows = try await Task.detached {
                    try MonarchCSVImportParser.parse(url: url)
                }.value
                let snapshot = try MonarchImportService.load(workspaceID: workspace.id, container: modelContext.container)
                review = MonarchImportReview(rows: rows, snapshot: snapshot)
                fileName = url.lastPathComponent
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func commit() {
        guard let review else { return }
        let items = review.rows.map { review.item(for: $0) }
        let entries = items.compactMap(\.entry)
        guard !entries.isEmpty else { return }

        do {
            let result = try MonarchImportService.commit(
                workspaceID: workspace.id,
                container: modelContext.container,
                entries: entries
            )
            receipt = MonarchImportReceipt(result: result, items: items)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
