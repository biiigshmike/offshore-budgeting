import Foundation

enum OnboardingHistoryChoice: String {
    case unselected
    case startFresh
    case ynab
    case copilot
    case rocketMoney
    case statements

    var importSource: HistoryImportSource? {
        switch self {
        case .unselected, .startFresh: nil
        case .ynab: .ynab
        case .copilot: .copilot
        case .rocketMoney: .rocketMoney
        case .statements: .statements
        }
    }
}

enum OnboardingResetService {

    static let onboardingStepKey = "onboarding_step"
    static let didPressGetStartedKey = "onboarding_didPressGetStarted"
    static let didChooseDataSourceKey = "onboarding_didChooseDataSource"
    static let didCompleteOnboardingKey = "didCompleteOnboarding"
    static let isRepeatingKey = "onboarding_isRepeating"
    static let historyChoiceKey = "onboarding_historyChoice"

    static func repeatOnboarding(defaults: UserDefaults = .standard) {
        WorkspaceProgressHandoffStore(defaults: defaults).cancel()
        defaults.set(true, forKey: isRepeatingKey)
        defaults.set(0, forKey: onboardingStepKey)
        defaults.set(false, forKey: didPressGetStartedKey)
        defaults.set(false, forKey: didCompleteOnboardingKey)
        defaults.removeObject(forKey: historyChoiceKey)
    }
}
