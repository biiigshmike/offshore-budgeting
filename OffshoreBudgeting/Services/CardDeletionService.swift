import SwiftData

@MainActor
enum CardDeletionService {
    static func deletePreservingIncome(_ card: Card, modelContext: ModelContext) {
        for income in card.incomes ?? [] {
            income.card = nil
        }
        modelContext.delete(card)
    }
}
