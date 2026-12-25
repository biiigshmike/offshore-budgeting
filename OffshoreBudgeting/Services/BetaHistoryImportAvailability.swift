import StoreKit
import SwiftUI

extension EnvironmentValues {
    @Entry var allowsBetaHistoryImports = false
}

enum BetaHistoryImportAvailability {
    private static var isProductionPreview: Bool {
        ProcessInfo.processInfo.environment["OFFSHORE_PREVIEW_PRODUCTION_IMPORTS"] == "1"
    }

    static var isEnabledForTesting: Bool {
        #if OFFSHORE_SCREENSHOTS
        return true
        #elseif DEBUG
        return ProcessInfo.processInfo.arguments.contains("-uiTesting")
        #else
        return false
        #endif
    }

    static func hasVerifiedSandboxTransaction() async -> Bool {
        guard !isProductionPreview,
              case .verified(let transaction) = try? await AppTransaction.shared else {
            return false
        }
        return transaction.environment == .sandbox
    }
}
