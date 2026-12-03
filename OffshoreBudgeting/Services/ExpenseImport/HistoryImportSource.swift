import Foundation
import UniformTypeIdentifiers

nonisolated enum HistoryImportSource: String, CaseIterable, Sendable {
    case monarch
    case ynab
    case copilot

    var displayName: String {
        switch self {
        case .monarch: String(localized: "Monarch Money")
        case .ynab: String(localized: "YNAB")
        case .copilot: String(localized: "Copilot Money")
        }
    }

    var navigationTitle: String {
        switch self {
        case .monarch: String(localized: "Import from Monarch Money")
        case .ynab: String(localized: "Import from YNAB")
        case .copilot: String(localized: "Import from Copilot Money")
        }
    }

    var allowedContentTypes: [UTType] {
        switch self {
        case .monarch, .copilot: [.commaSeparatedText]
        case .ynab: [.zip, .commaSeparatedText, .tabSeparatedText]
        }
    }

    var exportHelpTitle: String {
        switch self {
        case .monarch: String(localized: "How to export from Monarch")
        case .ynab: String(localized: "How to export from YNAB")
        case .copilot: String(localized: "How to export from Copilot Money")
        }
    }

    var exportHelpURL: URL {
        switch self {
        case .monarch:
            URL(string: "https://help.monarch.com/hc/en-us/articles/15526600975764-Downloading-Transaction-or-Account-History")!
        case .ynab:
            URL(string: "https://support.ynab.com/en_us/how-to-export-plan-data-Sy_CouWA9")!
        case .copilot:
            URL(string: "https://help.copilot.money/en/articles/5944414-exporting-your-transaction-data")!
        }
    }

    var exportInstructions: String {
        switch self {
        case .monarch:
            String(localized: "In Monarch on the web, open Settings, then Data, and download transactions as a CSV.")
        case .ynab:
            String(localized: "In YNAB on the web, open your plan menu and choose Export Plan. Choose the ZIP or its Plan and Register files. To bring over transactions on their own, choose the Register.")
        case .copilot:
            String(localized: "On iPhone, open Settings in Copilot Money, scroll to Account, and tap Export your transactions. Share the CSV to Files, then choose it here. On iPad, Mac, or the web, you can also export from the Transactions tab.")
        }
    }

    func accessibilityID(_ element: String) -> String {
        "\(rawValue)Import.\(element)"
    }
}
