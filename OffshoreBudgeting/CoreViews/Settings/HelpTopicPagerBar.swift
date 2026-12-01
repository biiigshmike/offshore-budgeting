import SwiftUI

struct HelpTopicPagerBar: View {
    struct Target {
        let topicTitle: String
        let sectionTitle: String?
    }

    let previous: Target?
    let next: Target?
    let onBack: () -> Void
    let onNext: () -> Void
    let onReturnToHelp: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var verticalPadding: CGFloat {
        if #available(iOS 26.0, macCatalyst 26.0, *) {
            4
        } else {
            14
        }
    }

    var body: some View {
        let back = String(localized: "common.back", defaultValue: "Back", comment: "Back action label.")
        let nextAction = String(localized: "common.next", defaultValue: "Next", comment: "Next action label.")
        let start = String(localized: "help.startOfSection", defaultValue: "Start of Section")
        let end = String(localized: "help.endOfSection", defaultValue: "End of Section")
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))

        layout {
            TintedGlassNavigationButton(
                title: title(for: back, target: previous), tint: .gray, action: onBack
            )
            .accessibilityLabel(announcement(for: back, target: previous, boundary: start))
            .accessibilityIdentifier("helpPagerBack")
            .disabled(previous == nil)

            if let onReturnToHelp {
                TintedGlassNavigationButton(
                    title: Text(String(localized: "help.pager.returnToHelp", defaultValue: "Return to Help", comment: "Final pager button that returns to the Help contents.")),
                    tint: .accentColor,
                    action: onReturnToHelp
                )
                .accessibilityIdentifier("helpPagerReturnToHelp")
            } else {
                TintedGlassNavigationButton(
                    title: title(for: nextAction, target: next), tint: .accentColor, action: onNext
                )
                .accessibilityLabel(announcement(for: nextAction, target: next, boundary: end))
                .accessibilityIdentifier("helpPagerNext")
                .disabled(next == nil)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, verticalPadding)
    }

    private func title(for action: String, target: Target?) -> Text {
        guard let section = target?.sectionTitle else { return Text(action) }
        return Text(String(localized: "help.pager.sectionAction", defaultValue: "\(action) · \(section)", comment: "Help pager button to another section. Arguments are the action and section name."))
    }

    private func announcement(for action: String, target: Target?, boundary: String) -> Text {
        let topic = target?.topicTitle ?? boundary
        if let section = target?.sectionTitle {
            return Text(String(localized: "help.pager.sectionTopicAnnouncement", defaultValue: "\(action), \(section), \(topic)", comment: "VoiceOver label for a Help pager button. Arguments are the action, section name, and topic title."))
        }
        return Text(String(localized: "help.pager.topicAnnouncement", defaultValue: "\(action), \(topic)", comment: "VoiceOver label for a Help pager button. Arguments are the action and the topic title or the pager boundary."))
    }
}
