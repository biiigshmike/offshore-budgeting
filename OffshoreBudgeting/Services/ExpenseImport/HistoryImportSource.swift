import Foundation
import UniformTypeIdentifiers

nonisolated enum HistoryImportSource: String, CaseIterable, Codable, Sendable {
    case ynab
    case copilot
    case rocketMoney
    case statements

    static let providerSources: [Self] = [.ynab, .copilot, .rocketMoney]

    var isTransactionOnly: Bool { self != .ynab }

    var displayName: String {
        switch self {
        case .ynab: String(localized: "YNAB")
        case .copilot: String(localized: "Copilot Money")
        case .rocketMoney: String(localized: "Rocket Money")
        case .statements: String(localized: "CSV or PDF")
        }
    }

    var navigationTitle: String {
        switch self {
        case .ynab: String(localized: "Import from YNAB")
        case .copilot: String(localized: "Import from Copilot Money")
        case .rocketMoney: String(localized: "Import from Rocket Money")
        case .statements: String(localized: "Import Statements")
        }
    }

    var allowedContentTypes: [UTType] {
        switch self {
        case .copilot, .rocketMoney: [.commaSeparatedText]
        case .ynab: [.zip, .commaSeparatedText, .tabSeparatedText]
        case .statements: [.commaSeparatedText, .pdf]
        }
    }

    var exportHelpTitle: String? {
        switch self {
        case .ynab: String(localized: "How to export from YNAB")
        case .copilot: String(localized: "How to export from Copilot Money")
        case .rocketMoney: String(localized: "How to export from Rocket Money")
        case .statements: nil
        }
    }

    var exportHelpURL: URL? {
        switch self {
        case .statements: nil
        case .ynab:
            URL(string: "https://support.ynab.com/en_us/how-to-export-plan-data-Sy_CouWA9")!
        case .copilot:
            URL(string: "https://help.copilot.money/en/articles/5944414-exporting-your-transaction-data")!
        case .rocketMoney:
            URL(string: "https://help.rocketmoney.com/en/articles/10296106-exporting-transactions")!
        }
    }

    var exportInstructions: String {
        switch self {
        case .statements:
            String(localized: "Choose CSVs or PDF statements with selectable text. You can combine files from multiple months.")
        case .ynab:
            String(localized: "In YNAB on the web, open your plan menu and choose Export Plan. Choose the ZIP or its Plan and Register files. To bring over transactions on their own, choose the Register.")
        case .copilot:
            String(localized: "On iPhone, open Settings in Copilot Money, scroll to Account, and tap Export your transactions. Share the CSV to Files, then choose it here. On iPad, Mac, or the web, you can also export from the Transactions tab.")
        case .rocketMoney:
            String(localized: "In Rocket Money, open Transactions and choose Export on the web or CSV Download in the mobile app. Open the download link from your email on a computer, then choose the CSV here.")
        }
    }

    func accessibilityID(_ element: String) -> String {
        "\(rawValue)Import.\(element)"
    }
}
