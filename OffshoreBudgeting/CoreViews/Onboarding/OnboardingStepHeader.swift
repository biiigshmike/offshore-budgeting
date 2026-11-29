import SwiftUI

struct OnboardingStepHeader: View {
    let title: String
    let subtitle: String
    let addTitle: LocalizedStringKey?
    let onAdd: (() -> Void)?

    init(title: String, subtitle: String, addTitle: LocalizedStringKey? = nil, onAdd: (() -> Void)? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.addTitle = addTitle
        self.onAdd = onAdd
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)

                if let addTitle, let onAdd {
                    Spacer()
                    Button(action: onAdd) {
                        Label(addTitle, systemImage: "plus")
                            .labelStyle(.iconOnly)
                            .font(.headline)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("onboarding.toolbarAdd")
                }
            }
            descriptionText
        }
    }

    var descriptionText: some View {
        Text(subtitle)
            .foregroundStyle(.secondary)
    }

    var subtitleRow: some View {
        descriptionText
            .fixedSize(horizontal: false, vertical: true)
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 10, trailing: 8))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

extension EnvironmentValues {
    @Entry var onboardingHorizontalContentInset: CGFloat? = nil
}

extension View {
    func onboardingContentPadding() -> some View {
        modifier(OnboardingContentPadding())
    }

    func onboardingNavigationTitle(_ header: OnboardingStepHeader) -> some View {
        onboardingNavigationTitle(header.title, addTitle: header.addTitle, onAdd: header.onAdd)
    }

    @ViewBuilder
    func onboardingNavigationTitle(
        _ title: String,
        addTitle: LocalizedStringKey? = nil,
        onAdd: (() -> Void)? = nil
    ) -> some View {
        if #available(iOS 26.0, macCatalyst 26.0, *) {
            modifier(OnboardingNavigationTitle(title: title))
                .toolbar {
                    if let addTitle, let onAdd {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(addTitle, systemImage: "plus", action: onAdd)
                                .labelStyle(.iconOnly)
                                .accessibilityIdentifier("onboarding.toolbarAdd")
                        }
                    }
                }
        } else {
            self
        }
    }
}

private struct OnboardingContentPadding: ViewModifier {
    @Environment(\.onboardingHorizontalContentInset) private var inset

    func body(content: Content) -> some View {
        content.padding(.horizontal, inset ?? 0)
    }
}

@available(iOS 26.0, macCatalyst 26.0, *)
private struct OnboardingNavigationTitle: ViewModifier {
    let title: String
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.onboardingHorizontalContentInset) private var horizontalContentInset

    private var usesCompactTitle: Bool {
        verticalSizeClass == .compact
    }

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        content
            .contentMargins(.top, 0, for: .scrollContent)
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
        #else
        content
            .contentMargins(.horizontal, horizontalContentInset, for: .scrollContent)
            .contentMargins(.top, 0, for: .scrollContent)
            .navigationTitle(title)
            .toolbarTitleDisplayMode(usesCompactTitle ? .inline : .inlineLarge)
        #endif
    }
}
