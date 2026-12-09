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
    case pending
    case excludedAtSource

    var allowsImport: Bool {
        switch self {
        case .ready, .needsClassification: true
        case .invalid, .transfer, .openingBalance, .splitParent, .unsupportedSplit, .pending, .excludedAtSource: false
        }
    }
}

nonisolated enum HistoryImportValidationIssue: Equatable, Sendable {
    case malformedRecord
    case missingAccount
    case invalidDate
    case invalidAmount
    case missingMerchant
    case invalidSourceStatus
    case invalidExclusionMarker

    var message: String {
        switch self {
        case .malformedRecord: String(localized: "The fields in this row could not be read.")
        case .missingAccount: String(localized: "The source account is missing.")
        case .invalidDate: String(localized: "The transaction date is missing or invalid.")
        case .invalidAmount: String(localized: "The transaction amount is invalid or zero.")
        case .missingMerchant: String(localized: "The transaction name is missing.")
        case .invalidSourceStatus: String(localized: "The transaction status must be Posted or Pending.")
        case .invalidExclusionMarker: String(localized: "The excluded value must be True or False.")
        }
    }
}

nonisolated struct HistoryImportRow: Identifiable, Equatable, Sendable {
    struct Statement: Equatable, Sendable {
        let fileID: Int
        let fileName: String
        let sourceLine: Int
        let canApplyPurchaseSign: Bool
        let isAdjustment: Bool
    }

    let id: Int
    let account: String
    let date: Date?
    var amount: Decimal?
    let merchant: String
    let category: String
    let notes: String
    let tags: String
    var disposition: HistoryImportDisposition
    let dateText: String
    let amountText: String
    let validationIssue: HistoryImportValidationIssue?
    var categoryGroup: String = ""
    var clearingStatus: String = ""
    var isCategoryMappable: Bool = true
    var isSplitComponent: Bool = false
    var accountMask: String = ""
    var accountInstitution: String = ""
    var sourceAccountID: Int? = nil
    var recurringAssociation: String = ""
    var sourceStatus: String = ""
    var preservesSourceNote = false
    var statement: Statement? = nil

    var accountTitle: String {
        guard !account.isEmpty else { return "" }
        return [account, accountInstitution, accountMask].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var hasHistoryNote: Bool { preservesSourceNote && !notes.isEmpty && notes != merchant }

    var historyText: String {
        hasHistoryNote ? "\(merchant)\n\n\(notes)" : merchant
    }
}
