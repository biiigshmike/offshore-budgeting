import SwiftUI

struct StatementHistoryCardPicker: View {
    let review: HistoryImportReview
    let account: String

    @State private var cardName = ""
    @State private var isNamingCard = false

    var body: some View {
        LabeledContent(review.accountTitle(for: account)) {
            Menu(selectionTitle) {
                ForEach(review.snapshot.cards) { card in
                    Button(card.name) { review.setAccountMapping(.existing(card.id), for: account) }
                }
                ForEach(review.proposedCardNames, id: \.self) { name in
                    Button(name) { review.setAccountMapping(.namedCard(name), for: account) }
                }
                Button("Create Card") {
                    cardName = ""
                    isNamingCard = true
                }
                Button("Skip Account") { review.setAccountMapping(.skip, for: account) }
            }
        }
        .alert("Create Card", isPresented: $isNamingCard) {
            TextField("Name", text: $cardName)
            Button("Cancel", role: .cancel) { }
            Button("Done") {
                if let mapping = review.mappingForCardName(cardName) {
                    review.setAccountMapping(mapping, for: account)
                }
            }
            .disabled(review.mappingForCardName(cardName) == nil)
        }
    }

    private var selectionTitle: String {
        switch review.accountMappings[account] {
        case .existing(let id):
            review.snapshot.cards.first { $0.id == id }?.name ?? String(localized: "Choose a card")
        case .namedCard(let name):
            name
        case .create:
            String(localized: "Create Card")
        case .skip:
            String(localized: "Skip Account")
        case nil:
            String(localized: "Choose a card")
        }
    }
}
