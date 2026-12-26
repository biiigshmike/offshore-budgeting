//
//  CardsView.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/20/26.
//

import SwiftUI
import SwiftData

struct CardsView: View {

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var modelContext
    @Environment(\.appCommandHub) private var commandHub

    @AppStorage("general_confirmBeforeDeleting") private var confirmBeforeDeleting: Bool = true
    @AppStorage("view.cards.mode") private var viewMode: CollectionViewMode = .gallery
    @AppStorage("sort.cards.mode") private var cardsSortModeRaw: String = CardsSortMode.az.rawValue
    @AppStorage(AppShortcutNavigationStore.pendingActionKey) private var pendingShortcutActionRaw: String = ""
    @AppStorage(AppShortcutNavigationStore.pendingImportClipboardTextKey) private var pendingImportClipboardText: String = ""
    @AppStorage(AppShortcutNavigationStore.pendingImportCardIDKey) private var pendingImportCardID: String = ""
    @AppStorage(AppShortcutNavigationStore.pendingExpenseDescriptionKey) private var pendingExpenseDescription: String = ""

    @State private var excursionSuggestion: ExcursionSuggestion?

    @State private var showingAddExpenseSheet: Bool = false
    @State private var showingImportExpensesSheet: Bool = false
    @State private var showingAddCard: Bool = false
    @State private var editingCard: Card? = nil
    @State private var shortcutImportCard: Card? = nil
    @State private var shortcutImportClipboardText: String? = nil
    @State private var shortcutExpenseDescription: String? = nil

    @State private var showingCardDeleteConfirm: Bool = false
    @State private var pendingCardDelete: (() -> Void)? = nil
    @State private var lastHandledCommandSequence: Int? = nil

    let workspace: Workspace

    @Query private var cards: [Card]

    init(workspace: Workspace) {
        self.workspace = workspace
        let workspaceID = workspace.id

        _cards = Query(
            filter: #Predicate<Card> { $0.workspace?.id == workspaceID },
            sort: [SortDescriptor(\Card.name, order: .forward)]
        )
    }

    // MARK: - Layout

    private var columns: [GridItem] {
        dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.adaptive(minimum: 260), spacing: 16)]
    }

    // MARK: - Sorting

    private var cardsSortMode: CardsSortMode {
        CardsSortMode(rawValue: cardsSortModeRaw) ?? .az
    }

    private func setCardsSortMode(_ mode: CardsSortMode) {
        cardsSortModeRaw = mode.rawValue
    }

    private var sortedCards: [Card] {
        switch cardsSortMode {
        case .az:
            return cards.sorted { lhs, rhs in
                lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        case .za:
            return cards.sorted { lhs, rhs in
                lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedDescending
            }
        }
    }

    var body: some View {
        Group {
            if cards.isEmpty {
                if viewMode == .gallery {
                    CollectionGallery {
                        emptyState
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                } else {
                    List {
                        emptyState
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            } else if viewMode == .list {
                List(sortedCards) { card in
                    NavigationLink {
                        CardDetailView(workspace: workspace, card: card)
                    } label: {
                        CardMenuLabel(card: card)
                            .labelStyle(CardListLabelStyle())
                    }
                    .rowActions(allowsFullLeadingSwipe: false, allowsFullTrailingSwipe: false) {
                        editCardButton(card)
                    } trailing: {
                        deleteCardButton(card)
                    }
                }
            } else {
                galleryContent
            }
        }
        .blocksAutomaticExpenseReview(while: showingCardDeleteConfirm)
        .alert("Delete Card?", isPresented: $showingCardDeleteConfirm) {
            Button("Delete", role: .destructive) {
                pendingCardDelete?()
                pendingCardDelete = nil
            }
            Button("Cancel", role: .cancel) {
                pendingCardDelete = nil
            }
        } message: {
            Text("This deletes the card and all of its expenses. Linked income stays in this workspace without a card.")
        }
        .appSheet(isPresented: $showingAddCard) {
            NavigationStack {
                AddCardView(workspace: workspace)
            }
        }
        .appSheet(item: $excursionSuggestion) { suggestion in
            ExcursionExpenseView(suggestion: suggestion)
        }
        .appSheet(isPresented: $showingAddExpenseSheet) {
            NavigationStack {
                AddExpenseView(
                    workspace: workspace,
                    prefilledDescription: shortcutExpenseDescription
                )
            }
            .onDisappear {
                shortcutExpenseDescription = nil
            }
        }
        .appSheet(isPresented: $showingImportExpensesSheet, onDismiss: {
            shortcutImportCard = nil
            shortcutImportClipboardText = nil
        }) {
            NavigationStack {
                if let shortcutImportCard {
                    ExpenseCSVImportFlowView(
                        workspace: workspace,
                        card: shortcutImportCard,
                        initialClipboardText: shortcutImportClipboardText
                    )
                } else {
                    ContentUnavailableView(
                        "Card Unavailable",
                        systemImage: "creditcard",
                        description: Text("The selected card for this shortcut import could not be found.")
                    )
                }
            }
        }
        .appSheet(item: $editingCard) { card in
            NavigationStack {
                EditCardView(workspace: workspace, card: card)
            }
        }
        .onAppear {
            consumePendingShortcutActionIfNeeded()
        }
        .onChange(of: workspace.id) { _, _ in
            consumePendingShortcutActionIfNeeded()
        }
        .onChange(of: pendingShortcutActionRaw) { _, _ in
            consumePendingShortcutActionIfNeeded()
        }
        .onReceive(commandHub.$sequence) { sequence in
            if lastHandledCommandSequence == nil {
                lastHandledCommandSequence = sequence
                return
            }

            guard sequence != lastHandledCommandSequence else { return }
            lastHandledCommandSequence = sequence
            guard commandHub.surface == .cards else { return }
            handleCommand(commandHub.latestCommandID)
        }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "No Cards Yet",
            systemImage: "creditcard",
            description: Text("Create a card to start tracking expenses.")
        )
    }

    private var galleryContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(sortedCards) { card in
                        NavigationLink {
                            CardDetailView(workspace: workspace, card: card)
                        } label: {
                            CardVisualView(
                                title: card.name,
                                theme: CardThemeOption(rawValue: card.theme) ?? .ruby,
                                effect: CardEffectOption(rawValue: card.effect) ?? .plastic
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            cardActions(card)
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private func cardActions(_ card: Card) -> some View {
        editCardButton(card)
        deleteCardButton(card)
    }

    private func editCardButton(_ card: Card) -> some View {
        Button("Edit", systemImage: "pencil") {
            editingCard = card
        }
        .tint(Color("AccentColor"))
    }

    private func deleteCardButton(_ card: Card) -> some View {
        Button("Delete", systemImage: "trash", role: .destructive) {
            if confirmBeforeDeleting {
                pendingCardDelete = { delete(card) }
                showingCardDeleteConfirm = true
            } else {
                delete(card)
            }
        }
        .tint(Color("OffshoreDepth"))
    }

    // MARK: - Delete

    private func delete(_ card: Card) {
        let cardID = card.id
        let workspaceID = workspace.id

        HomePinnedItemsStore(workspaceID: workspaceID).removePinnedCard(id: cardID)
        HomePinnedCardsStore(workspaceID: workspaceID).removePinnedCardID(cardID)

        // I prefer being explicit here even though SwiftData delete rules are set to cascade.
        // This keeps behavior predictable if those rules ever change.
        if let planned = card.plannedExpenses {
            for expense in planned {
                PlannedExpenseDeletionService.delete(expense, modelContext: modelContext)
            }
        }

        if let variable = card.variableExpenses {
            for expense in variable {
                VariableExpenseDeletionService.delete(expense, modelContext: modelContext)
            }
        }

        if let links = card.budgetLinks {
            for link in links {
                modelContext.delete(link)
            }
        }

        CardDeletionService.deletePreservingIncome(card, modelContext: modelContext)
        try? modelContext.save()
    }

    private func consumePendingShortcutActionIfNeeded() {
        let pending = pendingShortcutActionRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pending.isEmpty else { return }

        if pending == AppShortcutNavigationStore.PendingAction.openQuickAddExpenseFromShoppingMode.rawValue,
           let encoded = UserDefaults.standard.string(forKey: AppShortcutNavigationStore.pendingExcursionSuggestionKey) {
            // A workspace switch can notify the outgoing view before it is replaced.
            guard UserDefaults.standard.string(forKey: "selectedWorkspaceID") == workspace.id.uuidString else { return }
            excursionSuggestion = ExcursionSuggestion.decode(encoded)
            UserDefaults.standard.removeObject(forKey: AppShortcutNavigationStore.pendingExcursionSuggestionKey)
        } else if pending == AppShortcutNavigationStore.PendingAction.openQuickAddExpense.rawValue
            || pending == AppShortcutNavigationStore.PendingAction.openQuickAddExpenseFromShoppingMode.rawValue {
            let prefill = pendingExpenseDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            shortcutExpenseDescription = prefill.isEmpty ? nil : prefill
            showingAddExpenseSheet = true
        } else if pending == AppShortcutNavigationStore.PendingAction.openCardImportReview.rawValue {
            let cardID = pendingImportCardID.trimmingCharacters(in: .whitespacesAndNewlines)
            shortcutImportCard = cards.first { $0.id.uuidString == cardID }

            let clipboard = pendingImportClipboardText.trimmingCharacters(in: .whitespacesAndNewlines)
            shortcutImportClipboardText = clipboard.isEmpty ? nil : clipboard
            showingImportExpensesSheet = shortcutImportCard != nil
        }

        pendingShortcutActionRaw = ""
        pendingImportClipboardText = ""
        pendingImportCardID = ""
        pendingExpenseDescription = ""
    }

    private func handleCommand(_ commandID: String) {
        if commandID == AppCommandID.Cards.newCard {
            showingAddCard = true
            return
        }

        switch commandID {
        case AppCommandID.Cards.sortAZ:
            setCardsSortMode(.az)
        case AppCommandID.Cards.sortZA:
            setCardsSortMode(.za)
        default:
            break
        }
    }
}

private enum CardsSortMode: String {
    case az
    case za
}

#Preview("Cards") {
    let container = PreviewSeed.makeContainer()
    let context = container.mainContext

    _ = PreviewSeed.seedBasicData(in: context)

    let workspace = (try? context.fetch(FetchDescriptor<Workspace>()).first)

    return NavigationStack {
        if let workspace {
            CardsView(workspace: workspace)
        } else {
            ContentUnavailableView(
                "Missing Preview Data",
                systemImage: "creditcard",
                description: Text("PreviewSeed did not create a Workspace.")
            )
        }
    }
    .modelContainer(container)
}
