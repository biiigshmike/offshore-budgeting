import SwiftUI

struct CollectionGallerySection<Content: View>: View {
    var title: Text? = nil
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var columns: [GridItem] {
        dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible(), alignment: .topLeading)]
            : [GridItem(.adaptive(minimum: 150), spacing: 12, alignment: .topLeading)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                title
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 20)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                content
            }
        }
    }
}
