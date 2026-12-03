import Foundation

nonisolated enum HistoryImportKind: String, CaseIterable, Hashable, Sendable {
    case purchase
    case refund
    case income
}

nonisolated enum HistoryImportDisposition: Equatable, Sendable {
    case ready(HistoryImportKind)
    case needsClassification
    case invalid
    case transfer
    case openingBalance
    case splitParent
    case unsupportedSplit

    var allowsImport: Bool {
        switch self {
        case .ready, .needsClassification: true
        case .invalid, .transfer, .openingBalance, .splitParent, .unsupportedSplit: false
        }
    }
}

nonisolated enum HistoryImportValidationIssue: Equatable, Sendable {
    case malformedRecord
    case missingAccount
    case invalidDate
    case invalidAmount
    case missingMerchant

    var message: String {
        switch self {
        case .malformedRecord: String(localized: "The fields in this row could not be read.")
        case .missingAccount: String(localized: "The source account is missing.")
        case .invalidDate: String(localized: "The transaction date is missing or invalid.")
        case .invalidAmount: String(localized: "The transaction amount is invalid or zero.")
        case .missingMerchant: String(localized: "The merchant and original description are both missing.")
        }
    }
}

nonisolated struct HistoryImportRow: Identifiable, Equatable, Sendable {
    let id: Int
    let account: String
    let date: Date?
    let amount: Decimal?
    let merchant: String
    let category: String
    let originalDescription: String
    let notes: String
    let tags: String
    let sourceID: String?
    var disposition: HistoryImportDisposition
    let dateText: String
    let amountText: String
    let validationIssue: HistoryImportValidationIssue?
    var categoryGroup: String = ""
    var clearingStatus: String = ""
    var isCategoryMappable: Bool = true
    var isSplitComponent: Bool = false
}
