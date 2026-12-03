import Foundation

struct HistoryImportReceipt {
    let importedCount: Int
    let cardCount: Int
    let categoryCount: Int
    let createdCardCount: Int
    let createdCategoryCount: Int
    let dateRange: ClosedRange<Date>?
    let skippedCounts: [HistoryImportReview.Status: Int]
    let result: HistoryImportService.Receipt
    let includesPlanning: Bool

    init(result: HistoryImportService.Receipt, items: [HistoryImportReview.Item], includesPlanning: Bool = false) {
        self.result = result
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
            if result.duplicateRowIDs.contains(item.id) {
                counts[.duplicate, default: 0] += 1
            } else if result.possibleDuplicateRowIDs.contains(item.id) {
                counts[.possibleDuplicate, default: 0] += 1
            } else {
                counts[item.status, default: 0] += 1
            }
        }
        skippedCounts = counts
    }
}
