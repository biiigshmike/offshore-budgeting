import SwiftUI

struct TrailingDisclosureRow: View {
    let title: String
    @Binding var isExpanded: Bool
    var detail: String? = nil

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: 10) {
                Text(title)
                    .foregroundStyle(.primary)

                Spacer(minLength: 0)

                if let detail {
                    Text(detail)
                        .foregroundStyle(.secondary)
                }

                Image(systemName: isExpanded ? "chevron.down" : "chevron.forward")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .animation(.easeInOut(duration: 0.18), value: isExpanded)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
    }
}
