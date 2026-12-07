import Foundation

struct HistoryImportReceipt: Codable {
    struct ResultSummary: Codable {
        let didSave: Bool
        let createdBudgetCount: Int
        let updatedBudgetCount: Int
        let appliedLimitCount: Int
        let createdPresetCount: Int
        let recordedPaymentCount: Int
        let upcomingBillCount: Int
        let recurringFallbacks: [String: Int]

        init(_ result: HistoryImportService.Receipt) {
            didSave = result.didSave
            createdBudgetCount = result.createdBudgetCount
            updatedBudgetCount = result.updatedBudgetCount
            appliedLimitCount = result.appliedLimitCount
            createdPresetCount = result.createdPresetCount
            recordedPaymentCount = result.recordedPaymentCount
            upcomingBillCount = result.upcomingBillCount
            recurringFallbacks = result.recurringFallbacks
        }
    }

    let importedCount: Int
    let cardCount: Int
    let categoryCount: Int
    let createdCardCount: Int
    let createdCategoryCount: Int
    let dateRange: ClosedRange<Date>?
    let skippedCounts: [HistoryImportReview.Status: Int]
    let result: ResultSummary
    let includesPlanning: Bool

    init(result: HistoryImportService.Receipt, items: [HistoryImportReview.Item], includesPlanning: Bool = false) {
        self.result = ResultSummary(result)
        self.includesPlanning = includesPlanning
        importedCount = result.importedCount
        cardCount = result.cardCount
        categoryCount = result.categoryCount
        createdCardCount = result.createdCardCount
        createdCategoryCount = result.createdCategoryCount

        let importedDates = items.compactMap { item in
            result.importedRowIDs.contains(item.id) ? item.row.date : nil
        }
        dateRange = importedDates.min().flatMap { first in importedDates.max().map { first...$0 } }

        var counts: [HistoryImportReview.Status: Int] = [:]
        for item in items where !result.importedRowIDs.contains(item.id) {
            if result.possibleDuplicateRowIDs.contains(item.id) {
                counts[.possibleDuplicate, default: 0] += 1
            } else {
                counts[item.status, default: 0] += 1
            }
        }
        skippedCounts = counts
    }
}
