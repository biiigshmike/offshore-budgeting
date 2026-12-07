import SwiftUI

struct FormCreationRow: View {
    let title: LocalizedStringKey
    let actionTitle: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
                Label(actionTitle, systemImage: systemImage)
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .tint(.primary)
    }
}
