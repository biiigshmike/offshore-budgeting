import Foundation
import UniformTypeIdentifiers

nonisolated enum HistoryImportSource: String, CaseIterable, Codable, Sendable {
    case ynab
    case copilot
    case rocketMoney

    var isTransactionOnly: Bool { self != .ynab }

    var displayName: String {
        switch self {
        case .ynab: String(localized: "YNAB")
        case .copilot: String(localized: "Copilot Money")
        case .rocketMoney: String(localized: "Rocket Money")
        }
    }

    var allowedContentTypes: [UTType] {
        switch self {
        case .copilot, .rocketMoney: [.commaSeparatedText]
        case .ynab: [.zip, .commaSeparatedText, .tabSeparatedText]
        }
    }

    var exportHelpTitle: String {
        switch self {
        case .ynab: String(localized: "How to export from YNAB")
        case .copilot: String(localized: "How to export from Copilot Money")
        case .rocketMoney: String(localized: "How to export from Rocket Money")
        }
    }

    var exportHelpURL: URL {
        switch self {
        case .ynab:
            URL(string: "https://support.ynab.com/en_us/how-to-export-plan-data-Sy_CouWA9")!
        case .copilot:
            URL(string: "https://help.copilot.money/en/articles/5944414-exporting-your-transaction-data")!
        case .rocketMoney:
            URL(string: "https://help.rocketmoney.com/en/articles/10296106-exporting-transactions")!
        }
    }

    var fileInstructions: String {
        switch self {
        case .ynab:
            String(localized: "For transactions and budget setup, choose the YNAB ZIP or both the Plan and Register files. For transactions only, choose the Register.")
        case .copilot, .rocketMoney:
            String(localized: "Choose the transactions CSV exported from \(displayName).")
        }
    }

    func fileButtonTitle(isReplacing: Bool) -> String {
        switch (self, isReplacing) {
        case (.ynab, false): String(localized: "Choose YNAB Export")
        case (.ynab, true): String(localized: "Replace Export")
        case (_, false): String(localized: "Choose CSV")
        case (_, true): String(localized: "Replace CSV")
        }
    }

    var exportInstructions: String {
        switch self {
        case .ynab:
            String(localized: "In YNAB on the web, open your plan menu and choose Export Plan.")
        case .copilot:
            String(localized: "On iPhone, open Settings in Copilot Money, scroll to Account, and tap Export your transactions. Share the CSV to Files, then choose it here. On iPad, Mac, or the web, you can also export from the Transactions tab.")
        case .rocketMoney:
            String(localized: "In Rocket Money, open Transactions and choose Export on the web or CSV Download in the mobile app. If you get a download link by email, save the CSV somewhere this device can access, then return here.")
        }
    }

    func accessibilityID(_ element: String) -> String {
        "\(rawValue)Import.\(element)"
    }
}
