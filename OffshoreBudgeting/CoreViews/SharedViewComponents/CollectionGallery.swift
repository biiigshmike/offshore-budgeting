import SwiftUI

struct CollectionGallery<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        List {
            content
        }
    }
}
