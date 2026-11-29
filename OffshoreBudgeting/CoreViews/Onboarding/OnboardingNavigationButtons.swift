import SwiftUI

struct OnboardingNavigationButtons: View {
    nonisolated fileprivate static let glassButtonSize = TintedGlassNavigationButton.minimumSize

    let isFinalStep: Bool
    let onBack: () -> Void
    let onAdvance: () -> Void

    private var primaryTitle: LocalizedStringKey { isFinalStep ? "Done" : "Next" }
    private var primarySymbol: String { isFinalStep ? "checkmark" : "chevron.forward" }

    @ViewBuilder
    var body: some View {
        let buttons = HStack(spacing: 12) {
            TintedGlassNavigationButton(title: Text("Back"), tint: .gray, action: onBack)
            TintedGlassNavigationButton(title: Text(primaryTitle), tint: .accentColor, action: onAdvance)
        }
        if #available(iOS 26.0, macCatalyst 26.0, *) {
            buttons.padding(.vertical, 4)
        } else {
            buttons.padding(.vertical, 14)
        }
    }

    @available(iOS 27.1, *)
    @ToolbarContentBuilder
    fileprivate func toolbarItems() -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Back", systemImage: "chevron.backward", action: onBack)
        }
        ToolbarItem(placement: .topBarPinnedTrailing) {
            Button(primaryTitle, systemImage: primarySymbol, action: onAdvance)
        }
    }

    @available(iOS 27.1, *)
    fileprivate func sideStack() -> some View {
        VStack(spacing: OnboardingSideControls.buttonSpacing) {
            symbolButton("Back", symbol: "chevron.backward", action: onBack)
            symbolButton(primaryTitle, symbol: primarySymbol, action: onAdvance)
        }
    }

    @available(iOS 26.0, macCatalyst 26.0, *)
    private func symbolButton(
        _ title: LocalizedStringKey,
        symbol: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.headline)
                .foregroundStyle(.primary)
                .frame(width: Self.glassButtonSize, height: Self.glassButtonSize)
                .contentShape(.circle)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
    }
}

@available(iOS 27.1, *)
private struct OnboardingSideControls: ViewModifier {
    nonisolated static let buttonSpacing: CGFloat = 8
    nonisolated private static let edgePadding: CGFloat = 12

    let buttons: OnboardingNavigationButtons

    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var sideTop: CGFloat?

    private var rightEdge: HorizontalEdge {
        layoutDirection == .leftToRight ? .trailing : .leading
    }

    func body(content: Content) -> some View {
        content
            .toolbar {
                if verticalEdge != nil {
                    buttons.toolbarItems()
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if verticalEdge == nil, sideTop == nil {
                    buttons.onboardingContentPadding()
                }
            }
            .safeAreaInset(edge: rightEdge, alignment: .top, spacing: 0) {
                if verticalEdge == nil, let sideTop {
                    buttons.sideStack()
                        .padding(.horizontal, Self.edgePadding)
                        .padding(.top, sideTop)
                }
            }
            .onGeometryChange(for: CGFloat?.self) { proxy in
                Self.sideTop(in: proxy)
            } action: { top in
                sideTop = top
            }
    }

    nonisolated private static func sideTop(in proxy: GeometryProxy) -> CGFloat? {
        let divisions = proxy.reservedRegions(kind: .division, options: .includeInactive, layoutDirectionBehavior: .fixed)
        guard !divisions.isEmpty else { return nil }

        let buttonSize = OnboardingNavigationButtons.glassButtonSize
        let railWidth = buttonSize + 2 * edgePadding
        guard proxy.size.width >= railWidth else { return nil }
        let rail = CGRect(x: proxy.size.width - railWidth, y: 0, width: railWidth, height: proxy.size.height)
        let occlusions = proxy.reservedRegions(kind: .occlusion, layoutDirectionBehavior: .fixed)
        let obstructions = (divisions + occlusions)
            .filter(\.isActive)
            .map { $0.frame.insetBy(dx: -edgePadding, dy: -edgePadding) }
            .filter { $0.intersects(rail) }
            .sorted { $0.minY < $1.minY }

        let navigationHeight = 2 * buttonSize + buttonSpacing
        let bottom = rail.maxY - edgePadding
        var top = edgePadding
        for obstruction in obstructions {
            if top + navigationHeight <= obstruction.minY {
                break
            }
            top = max(top, obstruction.maxY)
        }
        return top + navigationHeight <= bottom ? top : nil
    }
}

extension View {
    @ViewBuilder
    func onboardingControls(
        _ buttons: OnboardingNavigationButtons,
        legacyMinHeight: CGFloat? = nil
    ) -> some View {
        if #available(iOS 26.0, macCatalyst 26.0, *) {
            #if os(iOS) && !targetEnvironment(macCatalyst)
            if #available(iOS 27.1, *) {
                modifier(OnboardingSideControls(buttons: buttons))
            } else {
                safeAreaInset(edge: .bottom, spacing: 0) {
                    buttons.onboardingContentPadding()
                }
            }
            #else
            safeAreaInset(edge: .bottom, spacing: 0) {
                buttons.onboardingContentPadding()
            }
            #endif
        } else {
            frame(minHeight: legacyMinHeight)
        }
    }
}
