import SwiftUI

/// A native menu with artwork and an optional unassigned selection.
struct EntityMenuPicker<Item: Identifiable, ItemLabel: View>: View where Item.ID == UUID {
    let title: LocalizedStringKey
    let items: [Item]
    @Binding var selection: UUID?
    private let showsTitle: Bool
    private let allowsEmptySelection: Bool
    private let itemLabel: (Item?) -> ItemLabel

    init(
        title: LocalizedStringKey,
        items: [Item],
        selection: Binding<UUID?>,
        allowsEmptySelection: Bool = true,
        showsTitle: Bool = true,
        @ViewBuilder label: @escaping (Item?) -> ItemLabel
    ) {
        self.title = title
        self.showsTitle = showsTitle
        self.items = items
        _selection = selection
        self.allowsEmptySelection = allowsEmptySelection
        itemLabel = label
    }

    private var selectedItem: Item? {
        items.first { $0.id == selection }
    }

    var body: some View {
        #if targetEnvironment(macCatalyst)
        // Catalyst flattens native menu labels to the menu's text and artwork.
        if showsTitle {
            LabeledContent(title) {
                selectionMenu
            }
        } else {
            selectionMenu
        }
        #else
        selectionMenu
        #endif
    }

    private var selectionMenu: some View {
        Menu {
            Picker(selection: $selection) {
                if allowsEmptySelection {
                    itemLabel(nil).tag(nil as UUID?)
                }
                ForEach(items) { item in
                    itemLabel(item).tag(Optional(item.id))
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.inline)
        } label: {
            #if targetEnvironment(macCatalyst)
            itemLabel(selectedItem)
                .labelStyle(.titleAndIcon)
            #else
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    if showsTitle {
                        Text(title)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                    }
                    selectedLabel
                    if !showsTitle {
                        Spacer(minLength: 0)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    if showsTitle {
                        Text(title)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    selectedLabel
                        .frame(maxWidth: .infinity, alignment: showsTitle ? .trailing : .leading)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            #endif
        }
        .buttonStyle(.borderless)
        .tint(.primary)
        #if targetEnvironment(macCatalyst)
        .menuIndicator(.visible)
        #else
        .menuIndicator(.hidden)
        #endif
    }

    private var selectedLabel: some View {
        HStack(spacing: 8) {
            itemLabel(selectedItem)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .foregroundStyle(.secondary)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

}
