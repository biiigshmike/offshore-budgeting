import Foundation
import UniformTypeIdentifiers

nonisolated enum HistoryImportSource: String, CaseIterable, Sendable {
    case monarch
    case ynab

    var displayName: String {
        switch self {
        case .monarch: String(localized: "Monarch Money")
        case .ynab: String(localized: "YNAB")
        }
    }

    var navigationTitle: String {
        switch self {
        case .monarch: String(localized: "Import from Monarch Money")
        case .ynab: String(localized: "Import from YNAB")
        }
    }

    var allowedContentTypes: [UTType] {
        switch self {
        case .monarch: [.commaSeparatedText]
        case .ynab: [.zip, .commaSeparatedText, .tabSeparatedText]
        }
    }

    var exportHelpTitle: String {
        switch self {
        case .monarch: String(localized: "How to export from Monarch")
        case .ynab: String(localized: "How to export from YNAB")
        }
    }

    var exportHelpURL: URL {
        switch self {
        case .monarch:
            URL(string: "https://help.monarch.com/hc/en-us/articles/15526600975764-Downloading-Transaction-or-Account-History")!
        case .ynab:
            URL(string: "https://support.ynab.com/en_us/how-to-export-plan-data-Sy_CouWA9")!
        }
    }

    var exportInstructions: String {
        switch self {
        case .monarch:
            String(localized: "In Monarch on the web, open Settings, then Data, and download transactions as a CSV.")
        case .ynab:
            String(localized: "In YNAB on the web, open your plan menu and choose Export Plan. Choose the ZIP or its Plan and Register files. To bring over transactions on their own, choose the Register.")
        }
    }

    func accessibilityID(_ element: String) -> String {
        "\(rawValue)Import.\(element)"
    }
}
