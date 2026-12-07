import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct HistoryImportView: View {
    let source: HistoryImportSource
    let workspace: Workspace
    let isOnboarding: Bool
    let onFinish: (HistoryImportReceipt?) -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var review: HistoryImportReview?
    @State private var receipt: HistoryImportReceipt?
    @State private var fileName: String?
    @State private var isChoosingFile = false
    @State private var isLoading = false
    @State private var isConfirming = false
    @State private var errorMessage: String?
    @State private var dateOrderFiles: [URL] = []
    @State private var loadedFiles: [URL] = []
    @State private var loadedDateOrder: YNABRegisterImportParser.DateOrder?
    @State private var planFileName: String?
    @State private var registerFileName: String?
    @State private var isAddingCompanion = false
    @State private var isChoosingDateOrder = false
    @State private var statementFiles: [StatementHistoryImportFile] = []
    @State private var nextStatementFileID = 1
    @State private var statementConventions: [Int: StatementHistoryImportFile.PurchaseConvention] = [:]
    @State private var statementDateOrderFile: StatementHistoryImportFile?
    @State private var isChoosingStatementDateOrder = false

    var body: some View {
        let items = review?.itemsForReview() ?? []
        let readyCount = items.count(where: { $0.status == .ready })
        let suggestions = review?.recurringSuggestions(from: items) ?? []
        let planning = review.flatMap { review in
            review.planning?.request(review: review, items: items, suggestions: suggestions)
        }

        List {
            if let receipt {
                HistoryImportReceiptSection(source: source, receipt: receipt, workspaceName: workspace.name)
            } else {
                if source == .statements {
                    Section {
                        LabeledContent("Import into", value: workspace.name)
                    }
                    statementFilesSection
                } else {
                    fileSection
                }

                if let review {
                    HistoryImportReviewSections(review: review, items: items)
                    if let plan = review.planning, let planning {
                        HistoryImportPlanningSections(plan: plan, review: review, items: items, suggestions: suggestions, request: planning)
                    }
                }
            }
        }
        .id(receipt != nil)
        .listStyle(.insetGrouped)
        .navigationTitle(source.navigationTitle)
        .toolbar {
            if receipt == nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button(source == .statements && isOnboarding ? "Skip" : "Cancel") { onFinish(nil) }
                        .accessibilityIdentifier(source.accessibilityID(isOnboarding ? "skip" : "cancel"))
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                if let receipt {
                    Button {
                        onFinish(receipt)
                    } label: {
                        Text(isOnboarding ? "Continue" : "Done")
                    }
                    .tint(.accentColor)
                    .glassProminentButtonStyleCompat()
                    .accessibilityIdentifier(source.accessibilityID("continue"))
                } else {
                    Button("Import") {
                        if source == .rocketMoney {
                            commit(items: items, planning: planning)
                        } else {
                            isConfirming = true
                        }
                    }
                        .disabled(isLoading || (readyCount == 0 && planning?.hasChanges != true))
                        .tint(.accentColor)
                        .glassProminentButtonStyleCompat()
                        .accessibilityIdentifier(source.accessibilityID("commit"))
                }
            }
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: source.allowedContentTypes,
                      allowsMultipleSelection: source == .ynab || source == .statements) { result in
            let add = isAddingCompanion
            isAddingCompanion = false
            switch result {
            case .success(let urls):
                if source == .statements {
                    addStatementFiles(urls)
                } else {
                    load(add ? loadedFiles + urls : urls, dateOrder: add ? loadedDateOrder : nil)
                }
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        #if OFFSHORE_SCREENSHOTS
        .onAppear(perform: preloadScreenshotSample)
        #endif
        .alert("Choose the YNAB date format", isPresented: $isChoosingDateOrder) {
            Button("Month / Day / Year") { chooseDateOrder(.monthDayYear) }
            Button("Day / Month / Year") { chooseDateOrder(.dayMonthYear) }
            Button("Cancel", role: .cancel) { dateOrderFiles = [] }
        } message: {
            Text("Choose the date order used by your YNAB plan to read dates like 04/05/2026.")
        }
        .alert("Couldn’t import history", isPresented: isShowingError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
        .alert(
            (source == .statements ? planning?.hasChanges != true : planning == nil)
                ? String(localized: "Import selected transactions?") : String(localized: "Import selected history and budgets?"),
            isPresented: $isConfirming
        ) {
            Button("Import") { commit(items: items, planning: planning) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(confirmationMessage(entries: items.compactMap(\.entry), planning: planning))
        }
        .alert("Choose the statement date format", isPresented: $isChoosingStatementDateOrder, presenting: statementDateOrderFile) { file in
            Button("Month / Day / Year") { readStatementAgain(file, dateOrder: .monthDayYear) }
            Button("Day / Month / Year") { readStatementAgain(file, dateOrder: .dayMonthYear) }
            Button("Cancel", role: .cancel) { statementDateOrderFile = nil }
        } message: { file in
            Text("Confirm the date order used in \(file.name).")
        }
    }

    private var statementFilesSection: some View {
        StatementHistoryFilesSection(
            files: statementFiles,
            isLoading: isLoading,
            isReviewing: review != nil,
            onChoose: chooseFile,
            onRemove: { file in
                statementFiles.removeAll { $0.id == file.id }
                statementConventions.removeValue(forKey: file.id)
            },
            onChooseDateOrder: { file in
                statementDateOrderFile = file
                isChoosingStatementDateOrder = true
            },
            convention: { id in
                Binding(
                    get: { statementConventions[id, default: .reviewEach] },
                    set: { statementConventions[id] = $0 }
                )
            },
            onReview: reviewStatements,
            onChangeFiles: { review = nil }
        )
    }

    private var fileSection: some View {
        Section {
            LabeledContent("Import into", value: workspace.name)
            if let fileName {
                LabeledContent("File", value: fileName)
            }
            if source == .ynab {
                if let planFileName, planFileName != fileName { LabeledContent("Plan", value: planFileName) }
                if let registerFileName, registerFileName != fileName { LabeledContent("Register", value: registerFileName) }
            }
            if let range = review?.dateRange {
                LabeledContent("Date range") {
                    Text(range.lowerBound..<range.upperBound, format: Date.IntervalFormatStyle(date: .abbreviated))
                }
            }
            if isLoading {
                ProgressView(source == .ynab ? "Reading YNAB export…" : "Reading CSV…")
            } else {
                Button(loadedFiles.isEmpty ? "Choose File" : "Choose Another File", systemImage: "doc", action: chooseFile)
                    .accessibilityIdentifier(source.accessibilityID("chooseFile"))
                if source == .ynab, loadedFiles.count == 1, loadedFiles.first?.pathExtension.lowercased() != "zip",
                   (planFileName == nil) != (registerFileName == nil) {
                    Button(planFileName == nil ? "Add Plan File" : "Add Register File", systemImage: "plus") {
                        isAddingCompanion = true
                        isChoosingFile = true
                    }
                }
            }
            if let title = source.exportHelpTitle, let url = source.exportHelpURL {
                Link(title, destination: url)
            }
        } footer: {
            Text(source.exportInstructions)
        }
    }

    private var isShowingError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func confirmationMessage(entries: [HistoryImportService.Entry], planning: HistoryImportPlanningReview.Request?) -> String {
        if let planning {
            let updated = planning.months.count - planning.creates
            var changes = [String(localized: "Import into \(workspace.name).")]
            if !entries.isEmpty {
                changes[0] = String(localized: "Import \(entries.count) transactions into \(workspace.name).")
                if source == .statements {
                    let cards = Self.creations(in: entries.map(\.card))
                    let categories = Self.creations(in: entries.compactMap(\.category))
                    if cards > 0 || categories > 0 {
                        changes[0] = String(localized: "Import \(entries.count) transactions into \(workspace.name) and create \(cards) cards and \(categories) categories.")
                    }
                }
            }
            if planning.creates > 0 {
                changes.append(String(localized: "Create \(planning.creates) budgets."))
            }
            if updated > 0 {
                changes.append(String(localized: "Apply changes to \(updated) existing budgets."))
            }
            if planning.limitCount > 0 {
                changes.append(String(localized: "Apply \(planning.limitCount) limits."))
            }
            if planning.presets.count == 1 {
                changes.append(String(localized: "Assign 1 preset."))
            } else if planning.presets.count > 1 {
                changes.append(String(localized: "Assign \(planning.presets.count) presets."))
            }
            return changes.joined(separator: " ")
        }
        let cards = Self.creations(in: entries.map(\.card))
        let categories = Self.creations(in: entries.compactMap(\.category))
        return String(localized: "Import \(entries.count) transactions into \(workspace.name) and create \(cards) cards and \(categories) categories.")
    }

    private static func creations(in targets: [HistoryImportService.Target]) -> Int {
        let names = targets.compactMap { target -> String? in
            guard case .create(let name) = target else { return nil }
            return HistoryImportService.normalizedName(name)
        }
        return Set(names).count
    }

    private func chooseFile() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if UITestSupport.isEnabled {
            do {
                switch source {
                case .ynab where arguments.contains("-uiTestUseYNABFullExportFixture"):
                    load([try YNABImportTestFixture.fullExportFileURL()])
                    return
                case .ynab where arguments.contains("-uiTestUseYNABImportFixture"):
                    load([try YNABImportTestFixture.fileURL()])
                    return
                case .copilot where arguments.contains("-uiTestUseCopilotImportFixture"):
                    load([try CopilotImportTestFixture.fileURL()])
                    return
                case .rocketMoney where arguments.contains("-uiTestUseRocketMoneyImportFixture"):
                    load([try RocketMoneyImportTestFixture.fileURL()])
                    return
                case .statements where arguments.contains("-uiTestUseStatementsImportFixture"):
                    addStatementFiles(try StatementHistoryImportTestFixture.fileURLs())
                    return
                default:
                    break
                }
            } catch {
                errorMessage = error.localizedDescription
                return
            }
        }
        #endif

        isAddingCompanion = false
        isChoosingFile = true
    }

    #if OFFSHORE_SCREENSHOTS
    private func preloadScreenshotSample() {
        guard review == nil, !isLoading, dateOrderFiles.isEmpty else { return }
        switch source {
        case .ynab:
            if let url = DebugSeeder.ensureDebugYNABImportSampleArchive() { load([url]) }
        case .copilot:
            if let url = DebugSeeder.ensureDebugCopilotImportSampleCSV() { load([url]) }
        case .rocketMoney:
            if let url = DebugSeeder.ensureDebugRocketMoneyImportSampleCSV() { load([url]) }
        case .statements:
            guard isOnboarding, nextStatementFileID == 1 else { return }
            addStatementFiles(DebugSeeder.ensureDebugStatementSampleFiles())
        }
    }
    #endif

    private func chooseDateOrder(_ dateOrder: YNABRegisterImportParser.DateOrder) {
        let urls = dateOrderFiles
        dateOrderFiles = []
        load(urls, dateOrder: dateOrder)
    }

    private func load(_ urls: [URL], dateOrder: YNABRegisterImportParser.DateOrder? = nil) {
        guard source != .statements, let first = urls.first, !isLoading else { return }
        isLoading = true
        let source = source
        Task {
            defer { isLoading = false }
            do {
                let files = try await Task.detached {
                    switch source {
                    case .ynab:
                        try YNABExportImportParser.parse(urls: urls, dateOrder: dateOrder)
                    case .copilot:
                        try YNABImportFiles(
                            transactions: CopilotCSVImportParser.parse(url: first), planRows: [],
                            registerFileName: nil, planFileName: nil
                        )
                    case .rocketMoney:
                        try YNABImportFiles(
                            transactions: RocketMoneyCSVImportParser.parse(url: first), planRows: [],
                            registerFileName: nil, planFileName: nil
                        )
                    case .statements:
                        throw CocoaError(.fileReadUnknown)
                    }
                }.value
                let snapshot = try HistoryImportService.load(workspaceID: workspace.id, container: modelContext.container)
                review = HistoryImportReview(
                    source: source, rows: files.transactions, snapshot: snapshot,
                    ynabPlan: files.planFileName == nil ? nil : files.planRows
                )
                fileName = urls.count == 1 ? first.lastPathComponent : nil
                loadedFiles = urls
                loadedDateOrder = dateOrder
                planFileName = files.planFileName
                registerFileName = files.registerFileName
            } catch YNABRegisterImportParser.ParseError.ambiguousDateOrder {
                dateOrderFiles = urls
                isChoosingDateOrder = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func addStatementFiles(_ urls: [URL]) {
        guard !isLoading else { return }
        var seen = Set(statementFiles.map(\.url))
        let additions = urls.filter { seen.insert($0).inserted }
        guard !additions.isEmpty else { return }
        let startID = nextStatementFileID
        nextStatementFileID += additions.count
        isLoading = true
        Task {
            let files = await Task.detached {
                additions.enumerated().map { index, url in
                    StatementHistoryImportFile.read(url, id: startID + index)
                }
            }.value
            statementFiles.append(contentsOf: files)
            isLoading = false
        }
    }

    private func readStatementAgain(_ file: StatementHistoryImportFile, dateOrder: YNABRegisterImportParser.DateOrder) {
        guard !isLoading else { return }
        statementDateOrderFile = nil
        isLoading = true
        Task {
            let parsed = await Task.detached {
                StatementHistoryImportFile.read(file.url, id: file.id, dateOrder: dateOrder)
            }.value
            if let index = statementFiles.firstIndex(where: { $0.id == file.id }) {
                statementFiles[index] = parsed
            }
            isLoading = false
        }
    }

    private func reviewStatements() {
        guard !statementFiles.isEmpty, statementFiles.allSatisfy({ $0.rows != nil }) else { return }
        do {
            let snapshot = try HistoryImportService.load(workspaceID: workspace.id, container: modelContext.container)
            review = HistoryImportReview(
                source: .statements,
                rows: statementFiles.flatMap { $0.rows(for: statementConventions[$0.id, default: .reviewEach]) },
                snapshot: snapshot
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func commit(items: [HistoryImportReview.Item], planning: HistoryImportPlanningReview.Request?) {
        let entries = items.compactMap(\.entry)
        guard !entries.isEmpty || planning?.hasChanges == true else { return }

        do {
            let result = try HistoryImportService.commit(
                workspaceID: workspace.id,
                container: modelContext.container,
                entries: entries,
                planning: planning,
                history: (source, items)
            )
            receipt = HistoryImportReceipt(result: result, items: items, includesPlanning: planning != nil)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
