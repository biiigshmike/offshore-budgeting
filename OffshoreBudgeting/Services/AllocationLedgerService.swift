import Foundation

// MARK: - AllocationLedgerService

@MainActor
enum AllocationLedgerService {

    // MARK: - LedgerRow

    enum LedgerRowType: String {
        case charge = "Charge"
        case settlement = "Settlement"
    }

    struct LedgerRow: Identifiable {
        let id: String
        let type: LedgerRowType
        let date: Date
        let title: String
        let subtitle: String?
        let amount: Double
        let runningBalance: Double
        let settlementID: UUID?
        let allocationID: UUID?
        let linkedExpenseID: UUID?
        let isLinkedSettlement: Bool
    }

    struct PeriodSummary {
        var openingBalance: Double = 0
        var charges: Double = 0
        var settlements: Double = 0

        var closingBalance: Double { openingBalance + charges + settlements }
    }

    // MARK: - Balance

    static func balance(for account: AllocationAccount) -> Double {
        let chargeTotal = (account.expenseAllocations ?? []).reduce(0) { partial, allocation in
            partial + max(0, allocation.allocatedAmount)
        }

        let settlementTotal = (account.settlements ?? []).reduce(0) { partial, settlement in
            partial + settlement.amount
        }

        return chargeTotal + settlementTotal
    }

    static func chargeActivity(in rows: [LedgerRow]) -> Double {
        rows
            .filter { $0.type == .charge }
            .reduce(0) { partial, row in
                partial + max(0, row.amount)
            }
    }

    static func periodSummary(in rows: [LedgerRow], during dates: Range<Date>) -> PeriodSummary {
        var summary = PeriodSummary()

        for row in rows where row.date < dates.upperBound {
            if row.date < dates.lowerBound {
                summary.openingBalance += row.amount
            } else {
                switch row.type {
                case .charge: summary.charges += row.amount
                case .settlement: summary.settlements += row.amount
                }
            }
        }

        return summary
    }

    static func chargeActivity(
        for account: AllocationAccount,
        startDate: Date,
        endDate: Date
    ) -> Double {
        let endOfDay = normalizedEnd(endDate)
        let filteredRows = rows(for: account).filter { row in
            row.date >= startDate && row.date <= endOfDay
        }
        return chargeActivity(in: filteredRows)
    }

    // MARK: - Ledger

    static func rows(for account: AllocationAccount) -> [LedgerRow] {
        var baseRows: [LedgerRow] = []

        for allocation in account.expenseAllocations ?? [] {
            if let expense = allocation.expense {
                let cardName = expense.card?.name ?? "No Card"
                let categoryName = expense.category?.name ?? "Uncategorized"

                baseRows.append(
                    LedgerRow(
                        id: "charge-\(allocation.id.uuidString)",
                        type: .charge,
                        date: expense.transactionDate,
                        title: expense.descriptionText,
                        subtitle: "\(cardName) • \(categoryName)",
                        amount: allocation.allocatedAmount,
                        runningBalance: 0,
                        settlementID: nil,
                        allocationID: allocation.id,
                        linkedExpenseID: expense.id,
                        isLinkedSettlement: false
                    )
                )
            } else if let plannedExpense = allocation.plannedExpense {
                let cardName = plannedExpense.card?.name ?? "No Card"
                let categoryName = plannedExpense.category?.name ?? "Uncategorized"

                baseRows.append(
                    LedgerRow(
                        id: "charge-\(allocation.id.uuidString)",
                        type: .charge,
                        date: plannedExpense.expenseDate,
                        title: plannedExpense.title,
                        subtitle: "\(cardName) • \(categoryName)",
                        amount: allocation.allocatedAmount,
                        runningBalance: 0,
                        settlementID: nil,
                        allocationID: allocation.id,
                        linkedExpenseID: plannedExpense.id,
                        isLinkedSettlement: false
                    )
                )
            }
        }

        for settlement in account.settlements ?? [] {
            let note = settlement.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let subtitle: String?
            if let expense = settlement.expense {
                let cardName = expense.card?.name ?? "No Card"
                let categoryName = expense.category?.name ?? "Uncategorized"
                subtitle = "\(cardName) • \(categoryName)"
            } else if let plannedExpense = settlement.plannedExpense {
                let cardName = plannedExpense.card?.name ?? "No Card"
                let categoryName = plannedExpense.category?.name ?? "Uncategorized"
                subtitle = "\(cardName) • \(categoryName)"
            } else {
                subtitle = nil
            }

            baseRows.append(
                LedgerRow(
                    id: "settlement-\(settlement.id.uuidString)",
                    type: .settlement,
                    date: settlement.date,
                    title: note.isEmpty ? "Settlement" : note,
                    subtitle: subtitle,
                    amount: settlement.amount,
                    runningBalance: 0,
                    settlementID: settlement.id,
                    allocationID: nil,
                    linkedExpenseID: settlement.expense?.id ?? settlement.plannedExpense?.id,
                    isLinkedSettlement: settlement.expense != nil || settlement.plannedExpense != nil
                )
            )
        }

        let chronologicalRows = baseRows.sorted(by: ascendingCompare)
        var runningBalance = 0.0

        let rowsWithRunningBalance = chronologicalRows.map { row in
            runningBalance += row.amount

            return LedgerRow(
                id: row.id,
                type: row.type,
                date: row.date,
                title: row.title,
                subtitle: row.subtitle,
                amount: row.amount,
                runningBalance: runningBalance,
                settlementID: row.settlementID,
                allocationID: row.allocationID,
                linkedExpenseID: row.linkedExpenseID,
                isLinkedSettlement: row.isLinkedSettlement
            )
        }

        return rowsWithRunningBalance.sorted(by: descendingCompare)
    }

    // MARK: - Entry

    static func cappedAllocationAmount(_ value: Double, expenseAmount: Double) -> Double {
        max(0, min(value, max(0, expenseAmount)))
    }

    private static func ascendingCompare(_ lhs: LedgerRow, _ rhs: LedgerRow) -> Bool {
        if lhs.date != rhs.date {
            return lhs.date < rhs.date
        }

        return lhs.id < rhs.id
    }

    private static func descendingCompare(_ lhs: LedgerRow, _ rhs: LedgerRow) -> Bool {
        if lhs.date != rhs.date {
            return lhs.date > rhs.date
        }

        return lhs.id > rhs.id
    }

    private static func normalizedEnd(_ date: Date) -> Date {
        let start = Calendar.current.startOfDay(for: date)
        return Calendar.current.date(byAdding: DateComponents(day: 1, second: -1), to: start) ?? date
    }
}
