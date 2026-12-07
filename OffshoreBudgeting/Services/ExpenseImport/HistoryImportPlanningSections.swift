import SwiftUI

struct HistoryImportPlanningSections: View {
    let plan: HistoryImportPlanningReview
    let review: HistoryImportReview
    let items: [HistoryImportReview.Item]
    let suggestions: [HistoryImportRecurringPresets.Suggestion]
    let request: HistoryImportPlanningReview.Request
    @State private var monthsExpanded = false
    @State private var expandedMonths: Set<Date> = []

    var body: some View {
        if !plan.months.isEmpty || plan.invalidPlanCount > 0 {
            monthlyBudgetsSection
        }

        if !suggestions.isEmpty {
            Section {
                ForEach(suggestions) { suggestion in
                    presetRow(suggestion)
                }
            } header: {
                Text("Suggested Presets")
                    .accessibilityIdentifier(review.source.accessibilityID("suggestedPresets"))
            } footer: {
                Text("Offshore looks for fixed payments on the same monthly schedule. Select the bills you want to keep as presets.")
            }
        }
    }

    private var monthlyBudgetsSection: some View {
        Section {
            if plan.includesMonthlyBudgets && !plan.months.isEmpty {
                TrailingDisclosureRow(
                    title: String(localized: "Monthly Budgets (\(request.months.count) selected)"),
                    isExpanded: $monthsExpanded
                )
                .accessibilityIdentifier(review.source.accessibilityID("monthlyBudgets"))
                if monthsExpanded {
                    ForEach(plan.months) { month in
                        TrailingDisclosureRow(title: month.title, isExpanded: Binding(
                            get: { expandedMonths.contains(month.id) },
                            set: { if $0 { expandedMonths.insert(month.id) } else { expandedMonths.remove(month.id) } }
                        ))
                        if expandedMonths.contains(month.id) {
                            monthDetails(month)
                        }
                    }
                }
            }
            if plan.invalidPlanCount > 0 {
                DisclosureGroup("Skipped Plan Rows (\(plan.invalidPlanCount))") {
                    ForEach(plan.planRows.filter { $0.validationIssue != nil }) { row in
                        LabeledContent("Row \(row.id)", value: row.validationIssue?.message ?? "")
                    }
                }
            }
        } footer: {
            if plan.includesMonthlyBudgets && monthsExpanded {
                if review.source == .rocketMoney {
                    Text("New months come from approved transactions. Open a month to review its cards or approve changes to an existing budget.")
                } else if review.source == .copilot {
                    Text("Months come from posted transactions. Open a month to review its card links or approve changes to an existing budget.")
                } else {
                    Text("Open a month to review its card links and limits or approve changes to an existing budget.")
                }
            }
        }
    }

    private func monthDetails(_ month: HistoryImportPlanningReview.Month) -> some View {
        let needsTransactions = plan.needsApprovedTransactions(for: month, approvedMonthIDs: plan.approvedMonthIDs(from: items))
        let selected = plan.selectedMonths.contains(month.id) && !needsTransactions
        let destination = plan.destination(for: month)
        let dateLabel = month.range.lowerBound.formatted(date: .abbreviated, time: .omitted)
            + " – " + month.range.upperBound.formatted(date: .abbreviated, time: .omitted)
        return Group {
            LabeledContent("Budget period", value: dateLabel)
            if month.matches.count > 1 {
                Picker("Existing budget", selection: Binding<UUID?>(
                    get: { plan.selectedBudgetIDs[month.id] },
                    set: {
                        plan.selectedBudgetIDs[month.id] = $0
                        plan.selectedMonths.remove(month.id)
                    }
                )) {
                    Text("Choose a budget").tag(nil as UUID?)
                    ForEach(month.matches) { budget in
                        Text(budget.name).tag(Optional(budget.id))
                    }
                }
            }
            if !month.overlaps.isEmpty, month.matches.isEmpty {
                LabeledContent("Overlapping budgets", value: month.overlaps.map(\.name).joined(separator: ", "))
            }
            Toggle(isOn: Binding(
                get: { selected },
                set: { if $0 { plan.selectedMonths.insert(month.id) } else { plan.selectedMonths.remove(month.id) } }
            )) {
                if let destination {
                    Text("Update \(destination.name)")
                } else if month.overlaps.isEmpty || !month.matches.isEmpty {
                    Text("Include budget")
                } else {
                    Text("Create overlapping budget")
                }
            }
            .tint(.accentColor)
            .disabled(needsTransactions || (!month.matches.isEmpty && destination == nil))

            if needsTransactions {
                Text("Approve a transaction in this month to include the budget.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if selected {
                let cards = request.cardTargets.map(cardName).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                if !cards.isEmpty {
                    LabeledContent("Mapped cards", value: cards.joined(separator: ", "))
                }
                ForEach(plan.limits(for: month, review: review)) { limit in
                    if let reason = limit.reason {
                        VStack(alignment: .leading, spacing: 4) {
                            LabeledContent(limit.title, value: CurrencyFormatter.string(from: limit.amount))
                            Text(reason).font(.subheadline).foregroundStyle(.secondary)
                        }
                    } else {
                        Toggle(isOn: Binding(
                            get: { plan.isSelected(limit) },
                            set: { plan.limitSelections[limit.id] = $0 }
                        )) {
                            LabeledContent(limit.title, value: CurrencyFormatter.string(from: limit.amount))
                        }
                        .tint(.accentColor)
                    }
                }
            }
        }
    }

    private func presetRow(_ suggestion: HistoryImportRecurringPresets.Suggestion) -> some View {
        let match = plan.presetMatch(for: suggestion, review: review)
        let toggle = Binding(
            get: { plan.selectedPresets.contains(suggestion.id) },
            set: { if $0 { plan.selectedPresets.insert(suggestion.id) } else { plan.selectedPresets.remove(suggestion.id) } }
        )
        let eligible = eligibleMonths(for: suggestion)
        let recorded = eligible.filter { $0.recorded }
        let upcoming = eligible.filter { !$0.recorded }
        let day = switch suggestion.billingDay {
        case .day(let number): String(localized: "Day \(number) each month")
        case .lastDay: String(localized: "Last day of each month")
        }
        let amount = CurrencyFormatter.string(from: NSDecimalNumber(decimal: suggestion.amount).doubleValue)
        return VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(suggestion.title).fixedSize(horizontal: true, vertical: false)
                    Spacer()
                    Text(amount).fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(suggestion.title)
                    Text(amount)
                }
            }
            .font(.headline)
            .monospacedDigit()

            VStack(alignment: .leading, spacing: 4) {
                Text(day)
                Text(cardName(suggestion.card))
                Text("\(suggestion.rowIDs.count) matching payments")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            if case .conflict = match {
                Text("An existing preset has a conflicting name or schedule.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Toggle(isOn: toggle) {
                    if case .reuse = match { Text("Use Existing Preset") } else { Text("Create preset") }
                }
                .tint(.accentColor)
                .accessibilityIdentifier(review.source.accessibilityID("assignPreset"))
                if toggle.wrappedValue {
                    if !recorded.isEmpty {
                        LabeledContent("Proposed recorded payments", value: recorded.map(\.name).joined(separator: ", "))
                    }
                    if !upcoming.isEmpty {
                        LabeledContent("Upcoming bills", value: upcoming.map(\.name).joined(separator: ", "))
                    }
                    let hasFallback = recorded.count < suggestion.rowIDs.count
                    if hasFallback {
                        Text(review.source == .rocketMoney
                             ? "Payments with notes stay in the ledger. Payments already in Offshore or outside an eligible budget keep their current treatment."
                             : "Payments already in Offshore, outside selected budgets, or in overlapping budgets keep their current treatment.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func eligibleMonths(for suggestion: HistoryImportRecurringPresets.Suggestion) -> [(name: String, recorded: Bool)] {
        guard request.cardTargets.contains(suggestion.card) else { return [] }
        let cutoff = max(plan.calendar.startOfDay(for: plan.previewDate), request.latestTransactionDate ?? .distantPast)
        let paidDates = items.filter { item in
            guard let entry = item.entry else { return false }
            return suggestion.rowIDs.contains(item.id) && !entry.acceptsPossibleDuplicate && !entry.row.hasHistoryNote
        }.compactMap(\.row.date)

        return request.months.compactMap { change in
            guard let month = plan.months.first(where: { $0.range == change.range }) else { return nil }
            let dueDate: Date?
            switch suggestion.billingDay {
            case .day(let day):
                let daysInMonth = plan.calendar.range(of: .day, in: .month, for: change.range.lowerBound)?.count ?? day
                dueDate = plan.calendar.date(byAdding: .day, value: min(day, daysInMonth) - 1, to: change.range.lowerBound)
            case .lastDay: dueDate = change.range.upperBound
            }
            guard let dueDate, change.range.contains(dueDate) else { return nil }
            let competingBudget = review.snapshot.budgets.contains { budget in
                guard budget.id != change.budgetID, budget.range.contains(dueDate),
                      let id = existingID(suggestion.card) else { return false }
                return budget.cardIDs.contains(id)
            }
            guard !competingBudget else { return nil }
            if paidDates.contains(dueDate) { return (month.title, true) }
            guard dueDate > cutoff else { return nil }
            if let cardID = existingID(suggestion.card), suggestion.payeeNames.contains(where: {
                review.snapshot.hasMatchingBill(cardID: cardID, date: dueDate, amount: suggestion.amount, payee: $0)
            }) { return nil }
            return (month.title, false)
        }
    }

    private func cardName(_ target: HistoryImportService.Target) -> String {
        switch target {
        case .existing(let id): review.snapshot.cards.first { $0.id == id }?.name ?? String(localized: "Mapped card")
        case .create(let name): name
        }
    }

    private func existingID(_ target: HistoryImportService.Target) -> UUID? {
        guard case .existing(let id) = target else { return nil }
        return id
    }
}
