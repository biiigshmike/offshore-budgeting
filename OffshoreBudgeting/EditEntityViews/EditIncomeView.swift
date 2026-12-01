//
//  EditIncomeView.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/21/26.
//

import SwiftUI
import SwiftData

struct EditIncomeView: View {

    let workspace: Workspace
    let income: Income

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var cards: [Card]

    @State private var source: String
    @State private var amountText: String
    @State private var date: Date
    @State private var isPlanned: Bool
    @State private var selectedCardID: UUID?

    @State private var frequencyRaw: String
    @State private var interval: Int
    @State private var weeklyWeekday: Int
    @State private var monthlyDayOfMonth: Int
    @State private var monthlyIsLastDay: Bool
    @State private var yearlyMonth: Int
    @State private var yearlyDayOfMonth: Int
    @State private var endDate: Date?

    @State private var showingInvalidAmountAlert: Bool = false
    @State private var showingInvalidRepeatAlert: Bool = false

    @State private var showingSeriesApplyDialog: Bool = false

    init(workspace: Workspace, income: Income) {
        self.workspace = workspace
        self.income = income

        _source = State(initialValue: income.source)
        _amountText = State(initialValue: CurrencyFormatter.editingString(from: income.amount))
        _date = State(initialValue: income.date)
        _isPlanned = State(initialValue: income.isPlanned)
        _selectedCardID = State(initialValue: income.card?.workspace?.id == workspace.id ? income.card?.id : nil)

        let workspaceID = workspace.id
        _cards = Query(
            filter: #Predicate<Card> { $0.workspace?.id == workspaceID },
            sort: [SortDescriptor(\Card.name)]
        )

        if let series = income.series {
            _frequencyRaw = State(initialValue: series.frequencyRaw)
            _interval = State(initialValue: max(1, series.interval))
            _weeklyWeekday = State(initialValue: series.weeklyWeekday)
            _monthlyDayOfMonth = State(initialValue: series.monthlyDayOfMonth)
            _monthlyIsLastDay = State(initialValue: series.monthlyIsLastDay)
            _yearlyMonth = State(initialValue: series.yearlyMonth)
            _yearlyDayOfMonth = State(initialValue: series.yearlyDayOfMonth)
            _endDate = State(initialValue: series.endDate)
        } else {
            _frequencyRaw = State(initialValue: RecurrenceFrequency.none.rawValue)
            _interval = State(initialValue: 1)
            _weeklyWeekday = State(initialValue: 6)
            _monthlyDayOfMonth = State(initialValue: 15)
            _monthlyIsLastDay = State(initialValue: false)
            _yearlyMonth = State(initialValue: 1)
            _yearlyDayOfMonth = State(initialValue: 15)
            _endDate = State(initialValue: nil)
        }
    }

    var body: some View {
        IncomeFormView(
            detailsTitle: "Details",
            source: $source,
            amountText: $amountText,
            date: $date,
            isPlanned: $isPlanned,
            selectedCardID: $selectedCardID,
            cards: cards,
            allowsCardAssignment: true,
            frequencyRaw: $frequencyRaw,
            interval: $interval,
            weeklyWeekday: $weeklyWeekday,
            monthlyDayOfMonth: $monthlyDayOfMonth,
            monthlyIsLastDay: $monthlyIsLastDay,
            yearlyMonth: $yearlyMonth,
            yearlyDayOfMonth: $yearlyDayOfMonth,
            endDate: $endDate
        )
        .navigationTitle("Edit Income")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { onTapUpdate() }
                    .disabled(!canSave)
                    .tint(.accentColor)
                    .glassProminentButtonStyleCompat()
            }
        }
        .blocksAutomaticExpenseReview(while: showingInvalidAmountAlert)
        .alert("Invalid Amount", isPresented: $showingInvalidAmountAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Please enter a valid amount greater than 0.")
        }
        .blocksAutomaticExpenseReview(while: showingInvalidRepeatAlert)
        .alert("Repeat Requires an End Date", isPresented: $showingInvalidRepeatAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("When Repeat is set, you must also set an End Date (and it cannot be before the start date).")
        }
        .blocksAutomaticExpenseReview(while: showingSeriesApplyDialog)
        .alert(
            "Apply changes to…",
            isPresented: $showingSeriesApplyDialog
        ) {
            Button("Just This Income") { applyJustThis() }
            if !cardAssignmentChanged {
                Button("This and Future") { applyThisAndFuture() }
                Button("All in Series") { applyAllInSeries() }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            if cardAssignmentChanged {
                Text("Card changes apply to this income only.")
            } else {
                Text("This income is part of a repeating series.")
            }
        }
        .onAppear {
            guard DebugScreenshotFormDefaults.isEnabled else { return }

            if trimmedSource.isEmpty {
                source = DebugScreenshotFormDefaults.incomeSource
            }

            let trimmedAmount = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedAmount.isEmpty {
                amountText = DebugScreenshotFormDefaults.incomeAmountText
            }
        }
    }

    // MARK: - Validation

    private var trimmedSource: String {
        source.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsedAmount: Double? {
        return CurrencyFormatter.parseAmount(amountText)
    }

    private var frequency: RecurrenceFrequency {
        RecurrenceFrequency(rawValue: frequencyRaw) ?? .none
    }

    private var startDay: Date {
        Calendar.current.startOfDay(for: date)
    }

    private var endDay: Date? {
        endDate.map { Calendar.current.startOfDay(for: $0) }
    }

    private var selectedCard: Card? {
        cards.first { $0.id == selectedCardID }
    }

    private var cardAssignmentChanged: Bool {
        selectedCard?.id != income.card?.id
    }

    private var canSave: Bool {
        guard !trimmedSource.isEmpty else { return false }
        guard let amt = parsedAmount, amt > 0 else { return false }

        if frequency != .none {
            guard let endDay else { return false }
            if endDay < startDay { return false }
        }

        return true
    }

    // MARK: - Update flow

    private func onTapUpdate() {
        guard let _ = parsedAmount else {
            showingInvalidAmountAlert = true
            return
        }

        if frequency != .none && endDate == nil {
            showingInvalidRepeatAlert = true
            return
        }

        if income.series != nil {
            showingSeriesApplyDialog = true
        } else {
            applyNonSeriesUpdateOrConvert()
        }
    }

    // MARK: - Apply: Non-series

    private func applyNonSeriesUpdateOrConvert() {
        guard let amt = parsedAmount, amt > 0 else {
            showingInvalidAmountAlert = true
            return
        }

        // If the user set Repeat, convert this entry into a series.
        if frequency != .none {
            guard let endDay else {
                showingInvalidRepeatAlert = true
                return
            }

            let newSeries = IncomeSeries(
                source: trimmedSource,
                amount: amt,
                isPlanned: isPlanned,
                frequencyRaw: frequencyRaw,
                interval: interval,
                weeklyWeekday: weeklyWeekday,
                monthlyDayOfMonth: monthlyDayOfMonth,
                monthlyIsLastDay: monthlyIsLastDay,
                yearlyMonth: yearlyMonth,
                yearlyDayOfMonth: yearlyDayOfMonth,
                startDate: startDay,
                endDate: endDay,
                workspace: workspace
            )

            modelContext.insert(newSeries)

            if income.card != nil || selectedCard != nil {
                applyEntryChanges(amount: amt)
                income.isException = true
                income.series = newSeries
            } else {
                modelContext.delete(income)
            }

            regenerateSeries(newSeries)
            WorkspaceProgressService.markCompleted(.income, in: workspace)

            dismiss()
            return
        }

        // Otherwise, normal one-off edit.
        applyEntryChanges(amount: amt)
        dismiss()
    }

    // MARK: - Apply: Series choices

    private func applyJustThis() {
        guard let amt = parsedAmount, amt > 0 else {
            showingInvalidAmountAlert = true
            return
        }

        applyEntryChanges(amount: amt)
        income.isException = true

        dismiss()
    }

    private func applyEntryChanges(amount: Double) {
        income.source = trimmedSource
        income.amount = amount
        income.date = startDay
        income.isPlanned = isPlanned
        income.card = selectedCard
    }

    private func applyAllInSeries() {
        guard let series = income.series else {
            applyNonSeriesUpdateOrConvert()
            return
        }
        guard let amt = parsedAmount, amt > 0 else {
            showingInvalidAmountAlert = true
            return
        }
        guard let endDay else {
            showingInvalidRepeatAlert = true
            return
        }

        // Update series defaults/rule
        series.source = trimmedSource
        series.amount = amt
        series.isPlanned = isPlanned

        series.frequencyRaw = frequencyRaw
        series.interval = max(1, interval)
        series.weeklyWeekday = min(7, max(1, weeklyWeekday))
        series.monthlyDayOfMonth = min(31, max(1, monthlyDayOfMonth))
        series.monthlyIsLastDay = monthlyIsLastDay
        series.yearlyMonth = min(12, max(1, yearlyMonth))
        series.yearlyDayOfMonth = min(31, max(1, yearlyDayOfMonth))

        // Start stays as-is to preserve the historical anchor.
        series.endDate = endDay

        regenerateSeries(series)

        dismiss()
    }

    private func applyThisAndFuture() {
        guard let series = income.series else {
            applyNonSeriesUpdateOrConvert()
            return
        }
        guard let amt = parsedAmount, amt > 0 else {
            showingInvalidAmountAlert = true
            return
        }
        guard let endDay else {
            showingInvalidRepeatAlert = true
            return
        }

        let splitDay = startDay
        let originalSeriesEnd = Calendar.current.startOfDay(for: series.endDate)

        // If split day is after original end, treat as "just this" (nothing future exists).
        if splitDay > originalSeriesEnd {
            applyJustThis()
            return
        }

        // A split at the start has no past schedule to regenerate.
        if splitDay <= Calendar.current.startOfDay(for: series.startDate) {
            series.startDate = splitDay
            applyAllInSeries()
            return
        }

        series.endDate = Calendar.current.date(byAdding: .day, value: -1, to: splitDay) ?? series.endDate

        // Create the future series with the edited settings.
        let futureSeries = IncomeSeries(
            source: trimmedSource,
            amount: amt,
            isPlanned: isPlanned,
            frequencyRaw: frequencyRaw,
            interval: interval,
            weeklyWeekday: weeklyWeekday,
            monthlyDayOfMonth: monthlyDayOfMonth,
            monthlyIsLastDay: monthlyIsLastDay,
            yearlyMonth: yearlyMonth,
            yearlyDayOfMonth: yearlyDayOfMonth,
            startDate: splitDay,
            endDate: endDay,
            workspace: workspace
        )

        modelContext.insert(futureSeries)

        // Move future exceptions to the new series before regenerating both schedules.
        let oldIncomes = series.incomes ?? []
        for item in oldIncomes {
            let itemDay = Calendar.current.startOfDay(for: item.date)
            guard itemDay >= splitDay else { continue }

            if item.isException || item.card != nil {
                item.series = futureSeries
            } else {
                modelContext.delete(item)
            }
        }

        regenerateSeries(series)
        regenerateSeries(futureSeries)

        dismiss()
    }

    // MARK: - Regeneration

    private func regenerateSeries(_ series: IncomeSeries) {
        let cal = Calendar.current
        guard cal.startOfDay(for: series.endDate) >= cal.startOfDay(for: series.startDate) else { return }

        var exceptionDays = Set<Date>()
        for item in series.incomes ?? [] {
            if item.isException || item.card != nil {
                exceptionDays.insert(cal.startOfDay(for: item.date))
            } else {
                modelContext.delete(item)
            }
        }

        let occurrences = IncomeScheduleEngine.occurrences(for: series)
        for occ in occurrences {
            let occDay = cal.startOfDay(for: occ)
            guard !exceptionDays.contains(occDay) else { continue }

            let created = Income(
                source: series.source,
                amount: series.amount,
                date: occDay,
                isPlanned: series.isPlanned,
                isException: false,
                workspace: series.workspace,
                series: series
            )
            modelContext.insert(created)
            if let workspace = series.workspace {
                WorkspaceProgressService.markCompleted(.income, in: workspace)
            }
        }
    }

}
