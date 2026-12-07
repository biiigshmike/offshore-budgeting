import SwiftUI

struct ExpenseCSVImportRowEditor: View {
    let initialRow: ExpenseCSVImportRow
    @ObservedObject var vm: ExpenseCSVImportViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var amountDraft: String
    @State private var splitPercentage: Double = 0.5
    @State private var shouldApplyInitialSplitDefault = false
    @State private var hasAppliedInitialSplitDefault = false
    @FocusState private var isAmountFieldFocused: Bool

    init(row: ExpenseCSVImportRow, vm: ExpenseCSVImportViewModel) {
        self.initialRow = row
        self.vm = vm
        _amountDraft = State(initialValue: CurrencyFormatter.editingString(from: row.finalAmount))
    }

    private var row: ExpenseCSVImportRow {
        vm.rows.first { $0.id == initialRow.id } ?? initialRow
    }

    var body: some View {
        Form {
            if !row.isBlocked {
                Section("Details") {
                    transactionFields
                }

                if row.kind == .expense {
                    Section("Reconciliation") {
                        reconciliationFields
                    }
                }

                Section {
                    Toggle("Save for Future Imports", isOn: Binding(
                        get: { row.rememberMapping },
                        set: { _ in vm.toggleRemember(rowID: row.id) }
                    ))
                    .toggleStyle(.switch)
                    .tint(Color("AccentColor"))
                }
            } else if let issue = row.reviewIssue {
                Section {
                    Text(issue)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Source Data") {
                LabeledContent("Description", value: row.originalDescriptionText)
                if let merchant = row.originalMerchantText, !merchant.isEmpty,
                   merchant != row.originalDescriptionText {
                    LabeledContent("Merchant", value: merchant)
                }
                LabeledContent("Date", value: row.originalDateText)
                LabeledContent("Amount", value: row.originalAmountText)
                if let category = row.originalCategoryText, !category.isEmpty {
                    LabeledContent("Category", value: category)
                }
            }
        }
        .navigationTitle(row.isBlocked ? "Source Details" : "Edit Transaction")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
                    .accessibilityIdentifier("importRowEditorDone")
            }
        }
        .onAppear {
            syncSplitPercentageFromRow()
        }
        .onChange(of: row.finalAmount) { _, newValue in
            if !isAmountFieldFocused {
                amountDraft = CurrencyFormatter.editingString(from: newValue)
            }
            handleExpenseAmountChangedForSplit()
        }
        .onChange(of: row.splitAmountText) { _, _ in
            handleSplitAmountTextChanged()
        }
        .onChange(of: row.reconciliationAction) { _, newValue in
            if newValue == .split {
                shouldApplyInitialSplitDefault = !hasAppliedInitialSplitDefault
                applyInitialSplitDefaultIfNeeded()
            } else {
                shouldApplyInitialSplitDefault = false
            }
        }
    }

    @ViewBuilder
    private var transactionFields: some View {
        TextField(
            row.kind == .income ? "Name" : "Merchant",
            text: Binding(
                get: { row.finalMerchant },
                set: { vm.setMerchant(rowID: row.id, merchant: $0) }
            )
        )
        .textInputAutocapitalization(.words)
        .autocorrectionDisabled()
        .accessibilityIdentifier("importRowMerchant")

        TextField("Amount", text: $amountDraft)
            .keyboardType(.decimalPad)
            .focused($isAmountFieldFocused)
            .onChange(of: amountDraft) { _, newValue in
                vm.setAmount(rowID: row.id, amountText: newValue)
            }
            .onSubmit {
                vm.setAmount(rowID: row.id, amountText: amountDraft)
            }
            .accessibilityIdentifier("importRowAmount")

        DatePicker("Date", selection: Binding(
            get: { row.finalDate },
            set: { vm.setDate(rowID: row.id, date: $0) }
        ), displayedComponents: .date)

        if vm.mode == .cardTransactions {
            Picker("Type", selection: Binding(
                get: { row.kind },
                set: { vm.setKind(rowID: row.id, kind: $0) }
            )) {
                Text(ExpenseCSVImportKind.expense.title).tag(ExpenseCSVImportKind.expense)
                Text(ExpenseCSVImportKind.credit.title).tag(ExpenseCSVImportKind.credit)
                Text(ExpenseCSVImportKind.adjustment.title).tag(ExpenseCSVImportKind.adjustment)
                Text(ExpenseCSVImportKind.income.title).tag(ExpenseCSVImportKind.income)
            }
        } else {
            LabeledContent("Type", value: row.kind.title)
        }

        if row.kind == .expense {
            EntityMenuPicker(
                title: "Category",
                items: vm.categories,
                selection: Binding(
                    get: { row.selectedCategory?.id },
                    set: { newID in
                        let category = vm.categories.first { $0.id == newID }
                        vm.setCategory(rowID: row.id, category: category)
                    }
                )
            ) { category in
                CategoryMenuLabel(category: category)
            }
        }

        if let issue = row.reviewIssue {
            Text(issue)
                .font(.footnote)
                .foregroundStyle(.red)
        }
    }

    @ViewBuilder
    private var reconciliationFields: some View {
        Picker("Action", selection: Binding(
            get: { row.reconciliationAction },
            set: { vm.setReconciliationAction(rowID: row.id, action: $0) }
        )) {
            Text("None").tag(ExpenseCSVImportReconciliationAction.none)
            Text("Split").tag(ExpenseCSVImportReconciliationAction.split)
            Text("Offset").tag(ExpenseCSVImportReconciliationAction.offset)
        }
        .pickerStyle(.segmented)

        if row.reconciliationAction == .split {
            Picker("Reconciliation", selection: Binding(
                get: { row.selectedSplitAccount?.id },
                set: { newID in
                    let match = vm.allocationAccounts.first(where: { $0.id == newID })
                    vm.setSplitAccount(rowID: row.id, account: match)
                }
            )) {
                Text("None").tag(UUID?.none)
                ForEach(vm.allocationAccounts, id: \.id) { account in
                    Text(account.name).tag(Optional(account.id))
                }
            }

            TextField(
                "Amount",
                text: Binding(
                    get: { row.splitAmountText },
                    set: { vm.setSplitAmount(rowID: row.id, amountText: $0) }
                )
            )
            .keyboardType(.decimalPad)

            splitPercentageControl
        }

        if row.reconciliationAction == .offset {
            Picker("Reconciliation", selection: Binding(
                get: { row.selectedOffsetAccount?.id },
                set: { newID in
                    let match = vm.allocationAccounts.first(where: { $0.id == newID })
                    vm.setOffsetAccount(rowID: row.id, account: match)
                }
            )) {
                Text("None").tag(UUID?.none)
                ForEach(vm.allocationAccounts, id: \.id) { account in
                    Text(account.name).tag(Optional(account.id))
                }
            }

            TextField(
                "Amount",
                text: Binding(
                    get: { row.offsetAmountText },
                    set: { vm.setOffsetAmount(rowID: row.id, amountText: $0) }
                )
            )
            .keyboardType(.decimalPad)

            if let account = row.selectedOffsetAccount {
                HStack {
                    Text("Available Balance")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(
                        CurrencyFormatter.normalizedCurrencyDisplayValue(AllocationLedgerService.balance(for: account)),
                        format: CurrencyFormatter.currencyStyle()
                    )
                    .fontWeight(.semibold)
                }
            }
        }

        if let validationMessage = reconciliationValidationMessage {
            Text(validationMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var reconciliationValidationMessage: LocalizedStringKey? {
        switch row.reconciliationAction {
        case .none:
            return nil
        case .split:
            guard row.finalAmount > 0 else {
                return "Enter an expense amount first."
            }
            guard row.selectedSplitAccount != nil else {
                return "Choose a Reconciliation."
            }
            let trimmed = row.splitAmountText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return "Enter an amount." }
            guard let parsed = CurrencyFormatter.parseAmount(trimmed) else {
                return "Enter a valid amount."
            }
            guard parsed > 0 else {
                return "Amount must be greater than 0."
            }
            guard parsed <= row.finalAmount else {
                return "Amount can't exceed the expense amount."
            }
            return nil
        case .offset:
            guard row.finalAmount > 0 else {
                return "Enter an expense amount first."
            }
            guard let account = row.selectedOffsetAccount else {
                return "Choose a Reconciliation."
            }
            let trimmed = row.offsetAmountText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return "Enter an amount." }
            guard let parsed = CurrencyFormatter.parseAmount(trimmed) else {
                return "Enter a valid amount."
            }
            guard parsed > 0 else {
                return "Amount must be greater than 0."
            }
            guard parsed <= row.finalAmount else {
                return "Amount can't exceed the expense amount."
            }
            let available = max(0, AllocationLedgerService.balance(for: account))
            guard CurrencyFormatter.isLessThanOrEqualCurrency(parsed, available) else {
                return "Amount can't exceed the available balance."
            }
            return nil
        }
    }

    private var splitPercentageControl: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Split Percentage")
                Spacer()
                Text(splitPercentage.formatted(.percent.precision(.fractionLength(0))))
                    .foregroundStyle(.secondary)
            }

            Slider(
                value: Binding(
                    get: { splitPercentage },
                    set: { newValue in
                        splitPercentage = roundedSplitPercentage(newValue)
                        shouldApplyInitialSplitDefault = false
                        applySplitAmountFromPercentage()
                    }
                ),
                in: 0...1,
                step: 0.01
            ) {
                Text("Split Percentage")
            } minimumValueLabel: {
                Text(0.0.formatted(.percent.precision(.fractionLength(0))))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } maximumValueLabel: {
                Text(1.0.formatted(.percent.precision(.fractionLength(0))))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .disabled(row.finalAmount <= 0)
            .accessibilityValue(splitPercentage.formatted(.percent.precision(.fractionLength(0))))
        }
    }

    private func handleExpenseAmountChangedForSplit() {
        guard row.reconciliationAction == .split else { return }

        if shouldApplyInitialSplitDefault {
            applyInitialSplitDefaultIfNeeded()
            return
        }

        guard row.finalAmount > 0 else { return }

        let trimmed = row.splitAmountText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        applySplitAmountFromPercentage()
    }

    private func handleSplitAmountTextChanged() {
        guard row.reconciliationAction == .split else { return }

        let trimmed = row.splitAmountText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        hasAppliedInitialSplitDefault = true
        shouldApplyInitialSplitDefault = false
        syncSplitPercentageFromRow()
    }

    private func applyInitialSplitDefaultIfNeeded() {
        guard row.reconciliationAction == .split else { return }
        guard shouldApplyInitialSplitDefault else { return }
        guard row.finalAmount > 0 else { return }

        let trimmed = row.splitAmountText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty else {
            hasAppliedInitialSplitDefault = true
            shouldApplyInitialSplitDefault = false
            syncSplitPercentageFromRow()
            return
        }

        splitPercentage = 0.5
        hasAppliedInitialSplitDefault = true
        shouldApplyInitialSplitDefault = false
        applySplitAmountFromPercentage()
    }

    private func applySplitAmountFromPercentage() {
        guard row.reconciliationAction == .split else { return }
        guard row.finalAmount > 0 else { return }

        let splitAmount = normalizedSplitAmount(baseAmount: row.finalAmount, percentage: splitPercentage)
        vm.setSplitAmount(
            rowID: row.id,
            amountText: CurrencyFormatter.editingString(from: splitAmount)
        )
    }

    private func syncSplitPercentageFromRow() {
        guard row.reconciliationAction == .split else { return }
        guard row.finalAmount > 0 else { return }

        let trimmed = row.splitAmountText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let splitAmount = CurrencyFormatter.parseAmount(trimmed) else { return }

        hasAppliedInitialSplitDefault = true
        splitPercentage = roundedSplitPercentage(splitAmount / row.finalAmount)
    }

    private func normalizedSplitAmount(baseAmount: Double, percentage: Double) -> Double {
        let safeBaseAmount = max(0, baseAmount)
        let clampedPercentage = min(max(percentage, 0), 1)
        let rawSplitAmount = safeBaseAmount * clampedPercentage
        let cappedSplitAmount = min(safeBaseAmount, max(0, rawSplitAmount))
        return CurrencyFormatter.roundedToCurrency(cappedSplitAmount)
    }

    private func roundedSplitPercentage(_ value: Double) -> Double {
        let clamped = min(max(value, 0), 1)
        return (clamped * 100).rounded() / 100
    }
}
