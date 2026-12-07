import SwiftUI

struct HistoryImportMappingPicker: View {
    enum Field {
        case account(String)
        case category(HistoryImportReview.SourceCategory)
        case rowCategory(HistoryImportRow)
    }

    private enum Selection: Hashable {
        case mapping(HistoryImportReview.Mapping?)
        case named(String)
        case createNamed
    }

    let review: HistoryImportReview
    let field: Field
    @State private var showingNamePrompt = false
    @State private var draftName = ""

    var body: some View {
        Picker(title, selection: selection) {
            Text(placeholder).tag(Selection.mapping(nil))
            ForEach(isAccount ? review.snapshot.cards : review.snapshot.categories) { destination in
                Text(destination.name).tag(Selection.mapping(.existing(destination.id)))
            }
            ForEach(draftNames, id: \.self) { name in
                Text(name).tag(Selection.named(name))
            }
            if canCreate {
                Text(createTitle)
                    .tag(usesNamedCreation ? Selection.createNamed : .mapping(.create))
            }
            if !isRowCategory {
                Text(isAccount ? "Skip Account" : "Uncategorized")
                    .tag(Selection.mapping(.skip))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier(accessibilityID)
        .alert(createTitle, isPresented: $showingNamePrompt) {
            TextField("Name", text: $draftName)
            Button(createTitle) { setName(draftName) }
                .disabled(!isValidNewName)
            Button("Cancel", role: .cancel) {}
        }
    }

    private var accessibilityID: String {
        switch field {
        case .account(let key): "\(review.source.accessibilityID("account")).\(key)"
        case .category(let category): "\(review.source.accessibilityID("category")).\(category.title)"
        case .rowCategory(let row): "\(review.source.accessibilityID("rowCategory")).\(row.id)"
        }
    }

    private var isAccount: Bool {
        if case .account = field { return true }
        return false
    }

    private var isRowCategory: Bool {
        if case .rowCategory = field { return true }
        return false
    }

    private var usesNamedCreation: Bool {
        isRowCategory || (isAccount && review.source == .statements)
    }

    private var placeholder: LocalizedStringKey {
        if isRowCategory { return "Uncategorized" }
        return isAccount ? "Choose a card" : "Choose a category"
    }

    private var createTitle: LocalizedStringKey {
        isAccount ? "Create Card" : "Create Category"
    }

    private var canCreate: Bool {
        switch field {
        case .account(let key): review.canCreateCard(key)
        case .category(let category): review.canCreateCategory(category)
        case .rowCategory: true
        }
    }

    private var title: String {
        switch field {
        case .account(let key): review.accountTitle(for: key)
        case .category(let category): category.title
        case .rowCategory: String(localized: "Category")
        }
    }

    private var draftNames: [String] {
        switch field {
        case .account where usesNamedCreation: review.newCardNames
        case .rowCategory: review.newRowCategoryNames
        default: []
        }
    }

    private var isValidNewName: Bool {
        switch field {
        case .account: review.isValidNewCardName(draftName)
        case .rowCategory: review.isValidNewRowCategoryName(draftName)
        case .category: false
        }
    }

    private var selection: Binding<Selection> {
        Binding {
            switch field {
            case .account(let account):
                if let name = review.newCardName(for: account) { return .named(name) }
                return .mapping(review.accountMappings[account])
            case .category(let category):
                return .mapping(review.categoryMappings[category])
            case .rowCategory(let row):
                if let name = review.newRowCategoryName(for: row) { return .named(name) }
                let mapping = review.rowCategoryMapping(for: row)
                return .mapping(mapping == .skip ? nil : mapping)
            }
        } set: { value in
            switch value {
            case .createNamed:
                draftName = ""
                showingNamePrompt = true
            case .named(let name):
                setName(name)
            case .mapping(let mapping):
                switch field {
                case .account(let account): review.setAccountMapping(mapping, for: account)
                case .category(let category): review.setCategoryMapping(mapping, for: category)
                case .rowCategory(let row): review.setRowCategoryMapping(mapping, for: row)
                }
            }
        }
    }

    private func setName(_ name: String) {
        switch field {
        case .account(let account): review.setNewCardName(name, for: account)
        case .rowCategory(let row): review.setNewRowCategoryName(name, for: row)
        case .category: break
        }
    }
}
