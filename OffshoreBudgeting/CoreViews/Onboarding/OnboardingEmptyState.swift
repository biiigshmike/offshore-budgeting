import SwiftUI

struct OnboardingEmptyState: View {
    let title: LocalizedStringKey
    let systemImage: String
    let description: LocalizedStringKey
    let addTitle: LocalizedStringKey
    let onAdd: () -> Void

    var body: some View {
        // A List row on iPad can stretch buttons in ContentUnavailableView's actions.
        VStack(spacing: 0) {
            ContentUnavailableView(title, systemImage: systemImage, description: Text(description))

            Button(action: onAdd) {
                HStack {
                    Image(systemName: "plus")
                        .accessibilityHidden(true)
                    Text(addTitle)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("onboarding.emptyStateAdd")
        }
        .frame(maxWidth: .infinity)
    }
}
