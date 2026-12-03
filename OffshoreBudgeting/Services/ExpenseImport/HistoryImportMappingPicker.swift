import SwiftUI

struct HistoryImportMappingPicker: View {
    enum Field {
        case account(String)
        case category(HistoryImportReview.SourceCategory)

        var title: String {
            switch self {
            case .account(let name): name
            case .category(let category): category.title
            }
        }
    }

    let review: HistoryImportReview
    let field: Field

    var body: some View {
        Picker(field.title, selection: selection) {
            Text(isAccount ? "Choose a card" : "Choose a category")
                .tag(nil as HistoryImportReview.Mapping?)
            ForEach(isAccount ? review.snapshot.cards : review.snapshot.categories) { destination in
                Text(destination.name).tag(Optional(HistoryImportReview.Mapping.existing(destination.id)))
            }
            if canCreate {
                Text(isAccount ? "Create Card" : "Create Category")
                    .tag(Optional(HistoryImportReview.Mapping.create))
            }
            Text(isAccount ? "Skip Account" : "Uncategorized")
                .tag(Optional(HistoryImportReview.Mapping.skip))
        }
        .pickerStyle(.menu)
    }

    private var isAccount: Bool {
        if case .account = field { return true }
        return false
    }

    private var canCreate: Bool {
        if case .category(let category) = field { return review.canCreateCategory(category) }
        return true
    }

    private var selection: Binding<HistoryImportReview.Mapping?> {
        Binding {
            switch field {
            case .account(let name): review.accountMappings[name]
            case .category(let category): review.categoryMappings[category]
            }
        } set: { mapping in
            switch field {
            case .account(let name): review.setAccountMapping(mapping, for: name)
            case .category(let category): review.setCategoryMapping(mapping, for: category)
            }
        }
    }
}
