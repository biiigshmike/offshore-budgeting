import SwiftUI

struct MonarchImportMappingPicker: View {
    let review: MonarchImportReview
    let name: String
    let isAccount: Bool

    var body: some View {
        Picker(name, selection: selection) {
            Text(isAccount ? "Choose a card" : "Choose a category")
                .tag(nil as MonarchImportReview.Mapping?)
            ForEach(isAccount ? review.snapshot.cards : review.snapshot.categories) { destination in
                Text(destination.name).tag(Optional(MonarchImportReview.Mapping.existing(destination.id)))
            }
            if isAccount || !review.snapshot.archivedCategoryNames.contains(MonarchImportService.normalizedName(name)) {
                Text(isAccount ? "Create Card" : "Create Category")
                    .tag(Optional(MonarchImportReview.Mapping.create))
            }
            Text(isAccount ? "Skip Account" : "Uncategorized")
                .tag(Optional(MonarchImportReview.Mapping.skip))
        }
        .pickerStyle(.menu)
    }

    private var selection: Binding<MonarchImportReview.Mapping?> {
        Binding {
            isAccount ? review.accountMappings[name] : review.categoryMappings[name]
        } set: { mapping in
            if isAccount {
                review.setAccountMapping(mapping, for: name)
            } else {
                review.setCategoryMapping(mapping, for: name)
            }
        }
    }
}
