import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct HistoryImportView: View {
    private struct SummaryRow: Identifiable {
        let label: String
        let value: String

        var id: String { label }
    }

    let source: HistoryImportSource
    let workspace: Workspace
    let isOnboarding: Bool
    let onFinish: (HistoryImportReceipt?) -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var review: HistoryImportReview?
    @State private var receipt: HistoryImportReceipt?
    @State private var fileName: String?
    @State private var isChoosingFile = false
    @State private var isShowingExportHelp = false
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

    var body: some View {
        let items = review.map { review in review.rows.map { review.item(for: $0) } } ?? []
        let entries = items.compactMap(\.entry)
        let attentionCount = items.count(where: { $0.status.needsAttention })
        let suggestions = review?.recurringSuggestions(from: items) ?? []
        let planning = review.flatMap { review in
            review.planning?.request(review: review, items: items, suggestions: suggestions)
        }
        let summary = importSummary(entries: entries, attentionCount: attentionCount, planning: planning)

        List {
            if let receipt {
                HistoryImportReceiptSection(source: source, receipt: receipt, workspaceName: workspace.name)
            } else {
                if let review {
                    summarySection(summary, plan: review.planning)
                }
                fileSection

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
        .toggleStyle(.switch)
        .navigationTitle(source.displayName)
        .toolbar {
            if receipt == nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onFinish(nil) }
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
                        isConfirming = true
                    }
                        .disabled(isLoading || (entries.isEmpty && planning?.hasChanges != true))
                        .tint(.accentColor)
                        .glassProminentButtonStyleCompat()
                        .accessibilityIdentifier(source.accessibilityID("commit"))
                }
            }
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: source.allowedContentTypes,
                      allowsMultipleSelection: source == .ynab) { result in
            let add = isAddingCompanion
            isAddingCompanion = false
            switch result {
            case .success(let urls):
                load(add ? loadedFiles + urls : urls, dateOrder: add ? loadedDateOrder : nil)
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .appSheet(isPresented: $isShowingExportHelp) {
            HistoryImportExportHelpView(source: source)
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
        .alert(planning?.hasChanges == true ? String(localized: "Import selected changes?") : String(localized: "Import selected transactions?"), isPresented: $isConfirming) {
            Button("Import") { commit(items: items, planning: planning) }
            Button("Cancel", role: .cancel) { }
        } message: {
            let details = summary.map { row in String(localized: "\(row.label): \(row.value)") }.joined(separator: "\n")
            let note = attentionCount > 0 ? String(localized: "Rows that still need review will be left out.") : ""
            Text(note.isEmpty ? details : details + "\n\n" + note)
        }
    }

    private func summarySection(_ summary: [SummaryRow], plan: HistoryImportPlanningReview?) -> some View {
        Section {
            VStack(spacing: 8) {
                ForEach(summary) { row in
                    LabeledContent(row.label, value: row.value)
                }
            }
            if let plan, !plan.months.isEmpty {
                @Bindable var plan = plan
                Toggle("Include monthly budgets", isOn: $plan.includesMonthlyBudgets)
                    .tint(.accentColor)
                    .accessibilityIdentifier(source.accessibilityID("includeMonthlyBudgets"))
            }
        } header: {
            Text("Import Summary")
        } footer: {
            if let plan, plan.includesMonthlyBudgets, !plan.months.isEmpty, source.isTransactionOnly {
                Text("Based on transaction dates.")
            }
        }
    }

    private var fileSection: some View {
        Section {
            if review == nil {
                LabeledContent("Import into", value: workspace.name)
                Text(source.fileInstructions)
            }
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
                Button(source.fileButtonTitle(isReplacing: !loadedFiles.isEmpty), systemImage: "doc", action: chooseFile)
                    .accessibilityIdentifier(source.accessibilityID("chooseFile"))
                if source == .ynab, loadedFiles.count == 1, loadedFiles.first?.pathExtension.lowercased() != "zip",
                   (planFileName == nil) != (registerFileName == nil) {
                    Button(planFileName == nil ? "Add Plan File" : "Add Register File", systemImage: "plus") {
                        isAddingCompanion = true
                        isChoosingFile = true
                    }
                }
            }
        } footer: {
            Button {
                isShowingExportHelp = true
            } label: {
                Label(source.exportHelpTitle, systemImage: "info.circle")
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .font(.subheadline)
            .accessibilityIdentifier(source.accessibilityID("exportHelp"))
        }
    }

    private var isShowingError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func importSummary(
        entries: [HistoryImportService.Entry], attentionCount: Int, planning: HistoryImportPlanningReview.Request?
    ) -> [SummaryRow] {
        var rows = [
            SummaryRow(label: String(localized: "Destination workspace"), value: workspace.name),
            SummaryRow(label: String(localized: "Transactions ready"), value: entries.count.formatted())
        ]
        if attentionCount > 0 {
            rows.append(SummaryRow(label: String(localized: "Needs review"), value: attentionCount.formatted()))
        }
        let cards = Self.creations(in: entries.map(\.card))
        let limitCategories = planning?.months.flatMap { $0.limits.compactMap(\.target) } ?? []
        let categories = Self.creations(in: entries.compactMap(\.category) + limitCategories)
        if cards > 0 {
            rows.append(SummaryRow(label: String(localized: "New cards"), value: cards.formatted()))
        }
        if categories > 0 {
            rows.append(SummaryRow(label: String(localized: "New categories"), value: categories.formatted()))
        }
        if let planning {
            if planning.creates > 0 {
                rows.append(SummaryRow(label: String(localized: "Monthly budgets to create"), value: planning.creates.formatted()))
            }
            let updates = planning.updates
            if updates > 0 {
                rows.append(SummaryRow(label: String(localized: "Monthly budgets to update"), value: updates.formatted()))
            }
            if planning.limitCount > 0 {
                rows.append(SummaryRow(label: String(localized: "Category limits"), value: planning.limitCount.formatted()))
            }
            if !planning.presets.isEmpty {
                rows.append(SummaryRow(label: String(localized: "Presets selected"), value: planning.presets.count.formatted()))
            }
        }
        return rows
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
        }
    }
    #endif

    private func chooseDateOrder(_ dateOrder: YNABRegisterImportParser.DateOrder) {
        let urls = dateOrderFiles
        dateOrderFiles = []
        load(urls, dateOrder: dateOrder)
    }

    private func load(_ urls: [URL], dateOrder: YNABRegisterImportParser.DateOrder? = nil) {
        guard let first = urls.first, !isLoading else { return }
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
