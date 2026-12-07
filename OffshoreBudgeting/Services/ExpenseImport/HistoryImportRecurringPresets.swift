import Foundation

@MainActor
enum HistoryImportRecurringPresets {
    enum BillingDay: Hashable {
        case day(Int)
        case lastDay
    }

    struct Suggestion: Identifiable {
        struct ID: Hashable {
            let payee: String
            let card: HistoryImportService.Target
            let category: HistoryImportService.Target?
            let amount: Decimal
            let billingDay: BillingDay
        }

        let id: ID
        let title: String
        let card: HistoryImportService.Target
        let category: HistoryImportService.Target?
        let purchases: [Purchase]

        var amount: Decimal { id.amount }
        var billingDay: BillingDay { id.billingDay }
        var rowIDs: Set<Int> { Set(purchases.map(\.id)) }
        var dates: [Date] { purchases.map(\.date) }
        var payeeNames: Set<String> { Set(purchases.map(\.payee)).union([title]) }

        func matchesPayee(_ name: String) -> Bool {
            let key = payeeKey(name)
            return key == id.payee || purchases.contains { payeeKey($0.payee) == key }
        }
    }

    struct Purchase: Identifiable {
        let id: Int
        let date: Date
        let payee: String
        var hasHistoryNote = false
    }

    struct PresetDetails: Identifiable {
        let id: UUID
        let title: String
        let plannedAmount: Double
        let frequency: RecurrenceFrequency
        let interval: Int
        let monthlyDayOfMonth: Int
        let monthlyIsLastDay: Bool
        let cardID: UUID?
        let categoryID: UUID?
        let isArchived: Bool

        init(preset: Preset) {
            id = preset.id
            title = preset.title
            plannedAmount = preset.plannedAmount
            frequency = preset.frequency
            interval = preset.interval
            monthlyDayOfMonth = preset.monthlyDayOfMonth
            monthlyIsLastDay = preset.monthlyIsLastDay
            cardID = preset.defaultCard?.id
            categoryID = preset.defaultCategory?.id
            isArchived = preset.isArchived
        }
    }

    enum PresetMatch: Equatable {
        case create
        case reuse(UUID)
        case conflict
    }

    static func suggestions(
        from entries: [HistoryImportService.Entry],
        calendar: Calendar = .current
    ) -> [Suggestion] {
        let candidates = entries.compactMap { Candidate(entry: $0, calendar: calendar) }
        let byTerms = Dictionary(grouping: candidates, by: \.terms)
        var suggestions: [Suggestion] = []

        for group in byTerms.values {
            let monthEnd = consecutiveCharges(in: group.filter(\.isMonthEnd))
            if let suggestion = summarize(monthEnd, billingDay: .lastDay) {
                suggestions.append(suggestion)
            }

            let monthEndIDs = Set(monthEnd.map(\.purchase.id))
            let remaining = group.filter { !monthEndIDs.contains($0.purchase.id) }
            let byDay = Dictionary(grouping: remaining, by: \.dayOfMonth)
            for (day, entries) in byDay {
                if let suggestion = summarize(consecutiveCharges(in: entries), billingDay: .day(day)) {
                    suggestions.append(suggestion)
                }
            }
        }
        let suggestionsByID = Dictionary(grouping: suggestions, by: \.id)
        return suggestionsByID.values.compactMap { $0.count == 1 ? $0.first : nil }.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            if order != .orderedSame { return order == .orderedAscending }
            return ($0.purchases.first?.id ?? 0) < ($1.purchases.first?.id ?? 0)
        }
    }

    static func presetMatch(
        for suggestion: Suggestion,
        presets: [PresetDetails],
        cardID: UUID?,
        categoryID: UUID?
    ) -> PresetMatch {
        let sameName = presets.filter { suggestion.matchesPayee($0.title) }
        guard !sameName.isEmpty else { return .create }
        guard sameName.count == 1, let preset = sameName.first, !preset.isArchived,
              let cardID, preset.cardID == cardID,
              suggestion.category == nil || categoryID != nil,
              preset.categoryID == categoryID,
              preset.frequency == .monthly, preset.interval == 1,
              matches(amount: preset.plannedAmount, expected: suggestion.amount),
              billingDay(of: preset) == suggestion.billingDay
        else { return .conflict }
        return .reuse(preset.id)
    }

    static func payeeKey(_ value: String) -> String {
        let normalized = MerchantNormalizer.normalizeKey(value)
        return normalized.isEmpty ? HistoryImportService.normalizedName(value) : normalized
    }

    static func matches(amount: Double, expected: Decimal) -> Bool {
        amount.isFinite && Decimal(string: String(amount), locale: Locale(identifier: "en_US_POSIX")) == expected
    }

    private static func billingDay(of preset: PresetDetails) -> BillingDay {
        preset.monthlyIsLastDay || preset.monthlyDayOfMonth == 31
            ? .lastDay
            : .day(preset.monthlyDayOfMonth)
    }

    private enum SeriesIdentity: Hashable {
        case payee(String)
        case association(String)
    }

    private struct Terms: Hashable {
        let series: SeriesIdentity
        let card: HistoryImportService.Target
        let category: HistoryImportService.Target?
        let amount: Decimal
    }

    private struct Candidate {
        let terms: Terms
        let purchase: Purchase
        let title: String
        let originalCard: HistoryImportService.Target
        let originalCategory: HistoryImportService.Target?
        let month: Int
        let dayOfMonth: Int
        let isMonthEnd: Bool

        init?(entry: HistoryImportService.Entry, calendar: Calendar) {
            let row = entry.row
            guard entry.kind == .purchase, row.disposition == .ready(.purchase),
                  !HistoryImportService.normalizedName(row.notes).hasPrefix("split ("),
                  let date = row.date, let amount = row.amount, amount < 0
            else { return nil }

            let components = calendar.dateComponents([.year, .month, .day], from: date)
            let payee = row.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = payeeKey(payee)
            guard !key.isEmpty, let year = components.year, let calendarMonth = components.month,
                  let day = components.day else { return nil }
            let association = row.recurringAssociation.trimmingCharacters(in: .whitespacesAndNewlines)
            let series: SeriesIdentity = association.isEmpty
                ? .payee(key)
                : .association(HistoryImportService.normalizedName(association))
            terms = Terms(
                series: series,
                card: Self.normalizedTarget(entry.card),
                category: entry.category.map(Self.normalizedTarget),
                amount: -amount
            )
            purchase = Purchase(id: row.id, date: calendar.startOfDay(for: date), payee: payee, hasHistoryNote: row.hasHistoryNote)
            title = association.isEmpty ? payee : association
            originalCard = entry.card
            originalCategory = entry.category
            month = year * 12 + calendarMonth
            dayOfMonth = day
            isMonthEnd = calendar.range(of: .day, in: .month, for: date)?.last == day
        }

        private static func normalizedTarget(_ target: HistoryImportService.Target) -> HistoryImportService.Target {
            guard case .create(let name) = target else { return target }
            return .create(HistoryImportService.normalizedName(name))
        }
    }

    private static func consecutiveCharges(in candidates: [Candidate]) -> [Candidate] {
        let byMonth = Dictionary(grouping: candidates, by: \.month)
        var result: [Candidate] = []
        var streak: [Candidate] = []

        for month in byMonth.keys.sorted() {
            guard let candidates = byMonth[month], candidates.count == 1, let candidate = candidates.first else {
                if streak.count >= 3 { result.append(contentsOf: streak) }
                streak.removeAll()
                continue
            }
            if let previous = streak.last, month != previous.month + 1 {
                if streak.count >= 3 { result.append(contentsOf: streak) }
                streak.removeAll()
            }
            streak.append(candidate)
        }
        if streak.count >= 3 { result.append(contentsOf: streak) }
        return result
    }

    private static func summarize(_ entries: [Candidate], billingDay: BillingDay) -> Suggestion? {
        guard let latest = entries.last else { return nil }
        return Suggestion(
            id: .init(
                payee: payeeKey(latest.title),
                card: latest.terms.card,
                category: latest.terms.category,
                amount: latest.terms.amount,
                billingDay: billingDay
            ),
            title: latest.title,
            card: latest.originalCard,
            category: latest.originalCategory,
            purchases: entries.map(\.purchase)
        )
    }
}
