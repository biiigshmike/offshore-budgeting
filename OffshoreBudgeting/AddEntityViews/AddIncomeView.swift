//
//  AddIncomeView.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/21/26.
//

import SwiftUI
import SwiftData

struct AddIncomeView: View {

    let workspace: Workspace
    let initialDate: Date
    let initialIsPlanned: Bool

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var cards: [Card]

    @State private var source: String = ""
    @State private var amountText: String = ""
    @State private var date: Date
    @State private var isPlanned: Bool = false
    @State private var selectedCardID: UUID?
    @State private var showingAddCard = false

    // Repeat (series fields)
    @State private var frequencyRaw: String = RecurrenceFrequency.none.rawValue
    @State private var interval: Int = 1
    @State private var weeklyWeekday: Int = 6
    @State private var monthlyDayOfMonth: Int = 15
    @State private var monthlyIsLastDay: Bool = false
    @State private var yearlyMonth: Int = 1
    @State private var yearlyDayOfMonth: Int = 15
    @State private var endDate: Date? = nil

    @State private var showingInvalidAmountAlert: Bool = false
    @State private var showingInvalidRepeatAlert: Bool = false

    init(workspace: Workspace, initialDate: Date, initialIsPlanned: Bool = false) {
        self.workspace = workspace
        self.initialDate = initialDate
        self.initialIsPlanned = initialIsPlanned
        _date = State(initialValue: initialDate)
        _isPlanned = State(initialValue: initialIsPlanned)

        let workspaceID = workspace.id
        _cards = Query(
            filter: #Predicate<Card> { $0.workspace?.id == workspaceID },
            sort: [SortDescriptor(\Card.name)]
        )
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
            allowsCardAssignment: frequency == .none,
            onCreateCard: { showingAddCard = true },
            frequencyRaw: $frequencyRaw,
            interval: $interval,
            weeklyWeekday: $weeklyWeekday,
            monthlyDayOfMonth: $monthlyDayOfMonth,
            monthlyIsLastDay: $monthlyIsLastDay,
            yearlyMonth: $yearlyMonth,
            yearlyDayOfMonth: $yearlyDayOfMonth,
            endDate: $endDate
        )
        .appSheet(isPresented: $showingAddCard) {
            NavigationStack {
                AddCardView(workspace: workspace) { selectedCardID = $0 }
            }
        }
        .navigationTitle("Add Income")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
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

    private var canSave: Bool {
        guard !trimmedSource.isEmpty else { return false }
        guard let amt = parsedAmount, amt > 0 else { return false }

        if frequency != .none {
            guard let endDate else { return false }
            if Calendar.current.startOfDay(for: endDate) < Calendar.current.startOfDay(for: date) { return false }
        }

        return true
    }

    // MARK: - Save

    private func save() {
        guard let amt = parsedAmount, amt > 0 else {
            showingInvalidAmountAlert = true
            return
        }

        // One-off
        if frequency == .none {
            let income = Income(
                source: trimmedSource,
                amount: amt,
                date: Calendar.current.startOfDay(for: date),
                isPlanned: isPlanned,
                isException: false,
                workspace: workspace,
                card: cards.first { $0.id == selectedCardID }
            )
            modelContext.insert(income)
            WorkspaceProgressService.markCompleted(.income, in: workspace)
            dismiss()
            return
        }

        // Series (Option 2 requires end date)
        guard let endDate else {
            showingInvalidRepeatAlert = true
            return
        }

        let startDay = Calendar.current.startOfDay(for: date)
        let endDay = Calendar.current.startOfDay(for: endDate)
        guard endDay >= startDay else {
            showingInvalidRepeatAlert = true
            return
        }

        let series = IncomeSeries(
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

        modelContext.insert(series)

        let occurrenceDays = IncomeScheduleEngine.occurrences(for: series)
        for occDay in occurrenceDays {
            let income = Income(
                source: series.source,
                amount: series.amount,
                date: Calendar.current.startOfDay(for: occDay),
                isPlanned: series.isPlanned,
                isException: false,
                workspace: workspace,
                series: series
            )
            modelContext.insert(income)
        }

        if !occurrenceDays.isEmpty {
            WorkspaceProgressService.markCompleted(.income, in: workspace)
        }

        dismiss()
    }
}
