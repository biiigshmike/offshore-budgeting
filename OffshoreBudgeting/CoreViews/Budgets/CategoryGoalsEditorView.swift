import SwiftUI

/// Shared, cancelable editor for creation drafts and existing budget goals.
/// The caller decides when to persist the returned values.
struct CategoryGoalsEditorView: View {
    let workspace: Workspace
    let categories: [Category]
    let plannedContributions: [UUID: Double]
    let variableContributions: [UUID: Double]
    let allowsPlannedMinimum: Bool
    let maximumSuggestionProvider: (() throws -> [UUID: CategoryGoalSuggestion])?
    let replacesExistingGoals: Bool
    let persistsGoals: Bool
    let opensCreatedCategory: Bool
    let autoConfigurePlannedContributions: [UUID: Double]?
    let onSave: ([UUID: CategoryGoalDraft], CategoryGoalAutoConfigurationDraft) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var autoConfigure: Bool
    @State private var generatedValues: CategoryGoalAutoConfigurationDraft
    @State private var maximumSuggestions: [UUID: CategoryGoalSuggestion]?
    @State private var showingHistoryError = false
    @State private var showingSaveError = false
    @State private var saveErrorMessage = ""
    @State private var showingAddCategory = false
    @State private var createdCategory: Category?
    @State private var selectedCategory: Category?
    @State private var drafts: [UUID: CategoryGoalDraft]

    init(
        workspace: Workspace,
        categories: [Category],
        drafts: [UUID: CategoryGoalDraft],
        plannedContributions: [UUID: Double] = [:],
        variableContributions: [UUID: Double] = [:],
        allowsPlannedMinimum: Bool = false,
        maximumSuggestionProvider: (() throws -> [UUID: CategoryGoalSuggestion])? = nil,
        replacesExistingGoals: Bool = false,
        persistsGoals: Bool = false,
        opensCreatedCategory: Bool = false,
        autoConfigurePlannedContributions: [UUID: Double]? = nil,
        autoConfiguration: CategoryGoalAutoConfigurationDraft = CategoryGoalAutoConfigurationDraft(),
        onSave: @escaping ([UUID: CategoryGoalDraft], CategoryGoalAutoConfigurationDraft) throws -> Void
    ) {
        self.workspace = workspace
        self.categories = categories
        self.plannedContributions = plannedContributions
        self.variableContributions = variableContributions
        self.allowsPlannedMinimum = allowsPlannedMinimum
        self.maximumSuggestionProvider = maximumSuggestionProvider
        self.replacesExistingGoals = replacesExistingGoals
        self.persistsGoals = persistsGoals
        self.opensCreatedCategory = opensCreatedCategory
        self.autoConfigurePlannedContributions = autoConfigurePlannedContributions
        self.onSave = onSave
        _drafts = State(initialValue: drafts)
        _autoConfigure = State(initialValue: autoConfiguration.isEnabled)
        _generatedValues = State(initialValue: autoConfiguration)
    }

    var body: some View {
        NavigationStack {
            List {
                if allowsPlannedMinimum && !categories.isEmpty {
                    Section {
                        Toggle("Auto-Configure", isOn: $autoConfigure)
                            .toggleStyle(.switch)
                            .tint(Color("AccentColor"))
                            .accessibilityIdentifier("categoryGoals.autoConfigure")
                            .onChange(of: autoConfigure) { _, enabled in
                                configureGoals(enabled: enabled)
                            }
                    } footer: {
                        Text("Auto-Configure sets minimums from attached presets on selected cards. Historical suggestions use comparable past budgets and your Extra Cushion setting. You can edit every amount. Turning Auto-Configure off restores previous values unless you edited them.")
                        if replacesExistingGoals {
                            Text("Existing goals are replaced where presets or history provide a value.")
                        } else {
                            Text("Only blank maximums are filled.")
                        }
                        Text("For categories without preset spending, historical minimum suggestions use the lowest comparable spending, including zero. Historical suggestions require Suggest Maximums to be enabled.")
                    }
                }
                if categories.isEmpty {
                    ContentUnavailableView {
                        Label("No Categories Yet", systemImage: "tag")
                    } description: {
                        Text("Create a category to set spending goals.")
                    } actions: {
                        Button(opensCreatedCategory ? "Create Category" : "Add Category") { showingAddCategory = true }
                            .glassProminentButtonStyleCompat()
                            .tint(.accentColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(categories) { category in
                            NavigationLink {
                                goalEditor(for: category)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        Circle()
                                            .fill(Color(hex: category.hexColor) ?? .secondary)
                                            .frame(width: 12, height: 12)
                                            .accessibilityHidden(true)
                                        Text(category.name)
                                    }
                                    goalSummary(for: category.id)
                                    if autoConfigure, let maximumSuggestions, maximumSuggestionProvider != nil {
                                        if let suggestion = maximumSuggestions[category.id] {
                                            Group {
                                                if suggestion.samples.count == 1 {
                                                    Text("History: 1 past budget · \(suggestion.cushionPercent / 100, format: .percent.precision(.fractionLength(0))) cushion")
                                                } else {
                                                    Text("History: \(suggestion.samples.count) past budgets · \(suggestion.cushionPercent / 100, format: .percent.precision(.fractionLength(0))) cushion")
                                                }
                                            }
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                        } else {
                                            Text("No comparable category history")
                                                .font(.footnote)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    } footer: {
                        Text("Goals apply only to this budget. Leave either amount blank if you don't want that goal.")
                        Text("Maximums also power Savings at Goal Maximums in Budget Detail and Category Goals on Home.")
                    }
                }
                Section {
                    HelpTopicLink(topicID: "budgets-category-goals", title: "Category Goals guide", font: .body)
                }
            }
            .navigationTitle("Category Goals")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $selectedCategory) { category in
                goalEditor(for: category)
            }
            .appSheet(isPresented: $showingAddCategory, onDismiss: {
                selectedCategory = createdCategory
                createdCategory = nil
            }) {
                NavigationStack {
                    AddCategoryView(workspace: workspace) { category in
                        if opensCreatedCategory {
                            createdCategory = category
                        }
                    }
                }
            }
            .alert("Couldn’t Load Budget History", isPresented: $showingHistoryError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Minimums are still configured from your presets. Maximums were left unchanged. Turn Auto-Configure off and on to try again.")
            }
            .alert("Couldn’t Save Category Goals", isPresented: $showingSaveError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(saveErrorMessage)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(persistsGoals ? "Save" : "Done") {
                        do {
                            try onSave(drafts, generatedValues)
                            dismiss()
                        } catch {
                            saveErrorMessage = error.localizedDescription
                            showingSaveError = true
                        }
                    }
                    .disabled(!drafts.values.allSatisfy(\.isValid))
                    .tint(.accentColor)
                    .glassProminentButtonStyleCompat()
                }
            }
        }
    }

    private func goalEditor(for category: Category) -> some View {
        CategoryGoalDraftEditorView(
            category: category,
            draft: draftBinding(for: category.id),
            plannedContribution: plannedContributions[category.id] ?? 0,
            variableContribution: variableContributions[category.id] ?? 0,
            maximumSuggestion: maximumSuggestions?[category.id],
            showsMaximumSuggestion: autoConfigure && maximumSuggestions != nil && maximumSuggestionProvider != nil
        )
    }

    @ViewBuilder
    private func goalSummary(for categoryID: UUID) -> some View {
        if let draft = drafts[categoryID], let message = draft.validationMessage {
            Text(message).font(.footnote).foregroundStyle(.red)
        } else if let draft = drafts[categoryID], draft.hasValues {
            HStack(spacing: 12) {
                if let minimum = draft.minimum {
                    LabeledContent("Min", value: CurrencyFormatter.string(from: minimum))
                }
                if let maximum = draft.maximum {
                    LabeledContent("Max", value: CurrencyFormatter.string(from: maximum))
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        } else {
            Text("No goals set").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func configureGoals(enabled: Bool) {
        if enabled {
            do {
                maximumSuggestions = try maximumSuggestionProvider?() ?? [:]
            } catch {
                maximumSuggestions = [:]
                showingHistoryError = true
            }
            generatedValues.apply(
                to: &drafts,
                categoryIDs: categories.map(\.id),
                plannedContributions: autoConfigurePlannedContributions ?? plannedContributions,
                suggestions: maximumSuggestions ?? [:],
                replacesExistingGoals: replacesExistingGoals
            )
        } else {
            generatedValues.restore(in: &drafts)
            maximumSuggestions = nil
        }
    }

    private func draftBinding(for categoryID: UUID) -> Binding<CategoryGoalDraft> {
        Binding(
            get: { drafts[categoryID] ?? CategoryGoalDraft() },
            set: { drafts[categoryID] = $0 }
        )
    }
}
