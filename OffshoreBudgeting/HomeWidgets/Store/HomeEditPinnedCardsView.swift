//
//  HomeEditPinnedCardsView.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/24/26.
//

import SwiftUI

// A positive section margin keeps the native inset group corners. The editor
// supplies the rest of the 20-point inset outside the list.
private let embeddedEditorSectionMargin: CGFloat = 1

struct HomeEditPinnedCardsView: View {

    let cards: [Card]
    let workspaceID: UUID
    let showsTileSizePicker: Bool
    let showsTileSizeFootnote: Bool
    var isEmbedded: Bool = false

    @Binding var pinnedItems: [HomePinnedItem]

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var editMode: EditMode = .inactive

    private var isEditing: Bool { isEmbedded || editMode.isEditing }

    private var usesCustomListBackground: Bool {
        #if targetEnvironment(macCatalyst)
        isEmbedded && colorScheme == .light
        #else
        false
        #endif
    }

    private var rowBackground: Color? {
        usesCustomListBackground ? Color(white: 0.95) : nil
    }

    private var embeddedEditorPadding: CGFloat {
        #if targetEnvironment(macCatalyst)
        if #available(iOS 26.0, macCatalyst 26.0, *) {
            return 20 - embeddedEditorSectionMargin
        }
        #endif
        return 0
    }

    var body: some View {
        if isEmbedded {
            editorList
                .padding(.horizontal, embeddedEditorPadding)
        } else {
            editorList
                .navigationTitle(
                    String(
                        localized: "homeEdit.navigationTitle",
                        defaultValue: "Edit",
                        comment: "Navigation title for editing Home pinned items."
                    )
                )
                .toolbar { editorToolbar }
        }
    }

    private var editorList: some View {
        List {

            // MARK: - Pinned on Home (combined)

            Section {
                if pinnedItems.isEmpty {
                    Text(
                        String(
                            localized: "homeEdit.empty.pinned",
                            defaultValue: "Nothing is pinned yet.",
                            comment: "Empty-state message when no cards or widgets are pinned on Home."
                        )
                    )
                        .foregroundStyle(.secondary)
                        .listRowBackground(rowBackground)
                } else {
                    ForEach($pinnedItems) { $item in
                        row(item: $item)
                            .listRowBackground(rowBackground)
                            .swipeActionRowHeight(isEnabled: isEditing)
                            .moveDisabled(!isEditing)
                            .deleteDisabled(!isEditing)
                    }
                    .onMove(perform: movePinnedItems)
                    .onDelete(perform: deletePinnedItems)
                }
            } header: {
                Text(
                    String(
                        localized: "homeEdit.section.pinnedOnDashboard",
                        defaultValue: "Pinned on Dashboard",
                        comment: "Section title for items currently pinned to the Home dashboard."
                    )
                )
            } footer: {
                if showsTileSizePicker && showsTileSizeFootnote {
                    Text(
                        String(
                            localized: "homeEdit.footer.phoneTileSize",
                            defaultValue: "Size choices apply in landscape when there’s enough room. Widgets stay stacked in portrait.",
                            comment: "Footnote explaining when Home widget size choices take effect on iPhone."
                        )
                    )
                }
            }
            .homeWidgetEditorSectionMargins(isEmbedded: isEmbedded)

            // MARK: - Available Widgets

            Section(
                String(
                    localized: "homeEdit.section.availableWidgets",
                    defaultValue: "Available Panels",
                    comment: "Section title for widgets available to pin to Home."
                )
            ) {
                let pinnedWidgetSet = Set(pinnedItems.compactMap { item -> HomeWidgetID? in
                    if case .widget(let w, _) = item { return w }
                    return nil
                })

                let availableWidgets = HomeWidgetID.allCases.filter { !pinnedWidgetSet.contains($0) }

                if availableWidgets.isEmpty {
                    Text(
                        String(
                            localized: "homeEdit.empty.availableWidgets",
                            defaultValue: "All panels are pinned.",
                            comment: "Message shown when there are no additional widgets available to pin."
                        )
                    )
                        .foregroundStyle(.secondary)
                        .listRowBackground(rowBackground)
                } else {
                    ForEach(availableWidgets) { widget in
                        Button {
                            pinnedItems.append(.widget(widget, .small))
                        } label: {
                            HStack {
                                Text(widget.title)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .listRowBackground(rowBackground)
                    }
                    .disabled(!isEditing)
                }
            }
            .homeWidgetEditorSectionMargins(isEmbedded: isEmbedded)

            // MARK: - Available Cards

            Section(
                String(
                    localized: "homeEdit.section.availableCards",
                    defaultValue: "Available Cards",
                    comment: "Section title for cards available to pin to Home."
                )
            ) {
                let pinnedCardSet = Set(pinnedItems.compactMap { item -> UUID? in
                    if case .card(let id, _) = item { return id }
                    return nil
                })

                let availableCards = cards.filter { !pinnedCardSet.contains($0.id) }

                if availableCards.isEmpty {
                    Text(
                        String(
                            localized: "homeEdit.empty.availableCards",
                            defaultValue: "All cards are pinned.",
                            comment: "Message shown when there are no additional cards available to pin."
                        )
                    )
                        .foregroundStyle(.secondary)
                        .listRowBackground(rowBackground)
                } else {
                    ForEach(availableCards) { card in
                        Button {
                            pinnedItems.append(.card(card.id, .small))
                        } label: {
                            HStack {
                                Text(card.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .listRowBackground(rowBackground)
                    }
                    .disabled(!isEditing)
                }
            }
            .homeWidgetEditorSectionMargins(isEmbedded: isEmbedded)
        }
        .scrollContentBackground(usesCustomListBackground ? .hidden : .automatic)
        .environment(\.editMode, isEmbedded ? .constant(.active) : $editMode)
        .onDisappear {
            editMode = .inactive
        }
    }

    @ToolbarContentBuilder
    private var editorToolbar: some ToolbarContent {
        #if !targetEnvironment(macCatalyst)
        SheetCloseToolbarItem { dismiss() }

        #endif

        ToolbarItem(placement: .topBarTrailing) {
            if isEditing {
                Button {
                    withAnimation {
                        editMode = .inactive
                    }
                } label: {
                    Label(
                        String(
                            localized: "common.done",
                            defaultValue: "Done",
                            comment: "Generic action label to finish editing."
                        ),
                        systemImage: "checkmark"
                    )
                }
                .labelStyle(.iconOnly)
                .glassProminentButtonStyleCompat()
                .tint(.accentColor)
                .id("finishEditing")
            } else {
                Button {
                    withAnimation {
                        editMode = .active
                    }
                } label: {
                    Text(
                        String(
                            localized: "common.edit",
                            defaultValue: "Edit",
                            comment: "Generic action label to start editing."
                        )
                    )
                    .foregroundStyle(.primary)
                }
                .tint(.primary)
                .id("startEditing")
            }
        }
    }

    // MARK: - Row UI

    @ViewBuilder
    private func row(item: Binding<HomePinnedItem>) -> some View {
        let sizeBinding = Binding<HomeTileSize>(
            get: { item.wrappedValue.tileSize },
            set: { item.wrappedValue = item.wrappedValue.withTileSize($0) }
        )

        HStack(spacing: 10) {
            itemTitle(item.wrappedValue)
                .frame(maxWidth: .infinity, alignment: .leading)

            if showsTileSizePicker {
                tileSizePicker(selection: sizeBinding)
            }
        }
    }

    private func itemTitle(_ item: HomePinnedItem) -> some View {
        Text(title(for: item))
            .foregroundStyle(Color("AccentColor"))
    }

    private func tileSizePicker(selection: Binding<HomeTileSize>) -> some View {
        Picker(
            String(
                localized: "homeEdit.picker.size",
                defaultValue: "Size",
                comment: "Label for the home tile size picker."
            ),
            selection: selection
        ) {
            ForEach(HomeTileSize.allCases, id: \.self) { size in
                Text(size.title).tag(size)
            }
        }
        .pickerStyle(.segmented)
        .frame(width: 160)
        .disabled(!isEditing)
    }

    // MARK: - Helpers

    private func title(for item: HomePinnedItem) -> String {
        switch item {
        case .widget(let widget, _):
            return widget.title
        case .card(let id, _):
            return cards.first(where: { $0.id == id })?.name
                ?? String(
                    localized: "homeEdit.missingCard",
                    defaultValue: "Missing Card",
                    comment: "Fallback title when a pinned card can no longer be found."
                )
        }
    }

    private func movePinnedItems(from source: IndexSet, to destination: Int) {
        pinnedItems.move(fromOffsets: source, toOffset: destination)
    }

    private func deletePinnedItems(at offsets: IndexSet) {
        pinnedItems.remove(atOffsets: offsets)
    }
}

private extension View {
    @ViewBuilder
    func homeWidgetEditorSectionMargins(isEmbedded: Bool) -> some View {
        #if targetEnvironment(macCatalyst)
        if #available(iOS 26.0, macCatalyst 26.0, *), isEmbedded {
            self.listSectionMargins(.horizontal, embeddedEditorSectionMargin)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
