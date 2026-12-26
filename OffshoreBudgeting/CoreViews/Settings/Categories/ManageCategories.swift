//
//  ManageCategoriesView.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/20/26.
//

import SwiftUI
import SwiftData

struct ManageCategoriesView: View {

    let workspace: Workspace

    @Environment(\.modelContext) private var modelContext
    @Environment(\.appCommandHub) private var commandHub

    @AppStorage("general_confirmBeforeDeleting") private var confirmBeforeDeleting: Bool = true
    @AppStorage("sort.categories.mode") private var sortModeRaw: String = CategorySortMode.az.rawValue

    @AppStorage("view.categories.mode") private var viewMode: CollectionViewMode = .list

    @Query private var categories: [Category]

    private enum SheetRoute: Identifiable {
        case add
        case edit(Category)

        var id: String {
            switch self {
            case .add:
                return "add"
            case .edit(let category):
                return "edit-\(category.id.uuidString)"
            }
        }
    }

    @State private var selectedGalleryCategory: Category?
    @State private var sheetRoute: SheetRoute? = nil
    @State private var showingCategoryDeleteConfirm: Bool = false
    @State private var pendingCategoryDelete: (() -> Void)? = nil

    init(workspace: Workspace) {
        self.workspace = workspace
        let workspaceID = workspace.id

        _categories = Query(
            filter: #Predicate<Category> { $0.workspace?.id == workspaceID },
            sort: [SortDescriptor(\Category.name, order: .forward)]
        )
    }

    var body: some View {
        Group {
            if viewMode == .list {
                listContent
            } else {
                galleryContent
            }
        }
        .navigationDestination(item: $selectedGalleryCategory) { category in
            CategoryDetailView(workspace: workspace, category: category).equatable()
        }
        .postBoardingTip(
            key: "tip.categories.v1",
            title: "Categories Management",
            items: [
                PostBoardingTipItem(
                    systemImage: "tag",
                    title: "Categories",
                    detail: String(
                        localized: "categories.tip.rowActions",
                        defaultValue: "Tap a category to explore expenses across cards and dates. Press and hold a row for all actions, or swipe to reveal them.",
                        comment: "Categories tip explaining tap navigation and row actions."
                    )
                )
            ]
        )
        .navigationTitle("Categories")
        .toolbar {
            if #available(iOS 26.0, macCatalyst 26.0, *) {
                ToolbarItemGroup(placement: .primaryAction) {
                    CollectionViewMenu(selection: $viewMode)
                    sortToolbarButton
                }

                ToolbarSpacer(.flexible, placement: .primaryAction)

                ToolbarItemGroup(placement: .primaryAction) {
                    addToolbarButton
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    addToolbarButton
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    CollectionViewMenu(selection: $viewMode)
                    sortToolbarButton
                }
            }
        }
        .appSheet(item: $sheetRoute) { route in
            switch route {
            case .add:
                NavigationStack {
                    AddCategoryView(workspace: workspace)
                }
            case .edit(let category):
                NavigationStack {
                    EditCategoryView(workspace: workspace, category: category)
                }
            }
        }
        .blocksAutomaticExpenseReview(while: showingCategoryDeleteConfirm)
        .alert("Delete?", isPresented: $showingCategoryDeleteConfirm) {
            Button("Delete", role: .destructive) {
                pendingCategoryDelete?()
                pendingCategoryDelete = nil
            }
            Button("Cancel", role: .cancel) {
                pendingCategoryDelete = nil
            }
        }
        .onAppear {
            commandHub.activate(.categories)
        }
        .onDisappear {
            commandHub.deactivate(.categories)
        }
        .onReceive(commandHub.$sequence) { _ in
            guard commandHub.surface == .categories else { return }
            handleCommand(commandHub.latestCommandID)
        }
    }

    private func autoConfigureGoalsRow(inGallery: Bool = false) -> some View {
        NavigationLink {
            CategoryGoalAutoConfigurationSettingsView(workspace: workspace)
        } label: {
            if inGallery {
                HStack {
                    Label {
                        Text("Auto-Configure Goals")
                            .foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.title3)
                            .foregroundStyle(.tint)
                            .frame(minWidth: 32, alignment: .leading)
                    }
                    .labelStyle(.titleAndIcon)
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 20)
                .frame(minHeight: 52)
                .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                .contentShape(Capsule())
            } else {
                Label("Auto-Configure Goals", systemImage: "slider.horizontal.3")
            }
        }
        .accessibilityIdentifier("categories.autoConfigureGoals")
    }

    private var galleryContent: some View {
        CollectionGallery {
            autoConfigureGoalsRow(inGallery: true)
                .buttonStyle(.plain)
            if categories.isEmpty {
                ContentUnavailableView(
                    "No Categories Yet",
                    systemImage: "tag",
                    description: Text("Create categories to organize expenses and presets.")
                )
                .frame(maxWidth: .infinity, alignment: .center)
            } else {
                if !activeCategories.isEmpty {
                    CollectionGallerySection {
                        ForEach(activeCategories) { category in
                            categoryTile(category)
                        }
                    }
                }
                if !archivedCategories.isEmpty {
                    CollectionGallerySection(title: Text("Archived")) {
                        ForEach(archivedCategories) { category in
                            categoryTile(category)
                        }
                    }
                }
            }
        }
    }

    private func categoryTile(_ category: Category) -> some View {
        Button {
            selectedGalleryCategory = category
        } label: {
            CollectionGalleryTile {
                CategoryGalleryContent(category: category)
            }
            .contextMenu {
                Button("Edit", systemImage: "pencil") {
                    sheetRoute = .edit(category)
                }
                if category.isArchived {
                    Button("Unarchive", systemImage: "arrow.uturn.backward") {
                        unarchive(category)
                    }
                } else {
                    Button("Archive", systemImage: "archivebox") {
                        archive(category)
                    }
                }
                Button("Delete", systemImage: "trash", role: .destructive) {
                    deleteCategoryWithOptionalConfirm(category)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("categories.row.\(category.id.uuidString)")
    }

    private var listContent: some View {
        List {
            Section {
                autoConfigureGoalsRow()
            }
            if activeCategories.isEmpty && archivedCategories.isEmpty {
                ContentUnavailableView(
                    "No Categories Yet",
                    systemImage: "tag",
                    description: Text("Create categories to organize expenses and presets.")
                )
                .frame(maxWidth: .infinity, alignment: .center)
            } else {
                if activeCategories.isEmpty == false {
                    Section {
                        CategoryListRows(
                            categories: activeCategories,
                            onEdit: { category in
                                sheetRoute = .edit(category)
                            },
                            onArchive: { category in
                                archive(category)
                            },
                            onDelete: { category in
                                deleteCategoryWithOptionalConfirm(category)
                            },
                            destination: { category in
                                CategoryDetailView(workspace: workspace, category: category)
                                    .equatable()
                            }
                        )
                    }
                }

                if archivedCategories.isEmpty == false {
                    Section("Archived") {
                        CategoryListRows(
                            categories: archivedCategories,
                            onEdit: { category in
                                sheetRoute = .edit(category)
                            },
                            onUnarchive: { category in
                                unarchive(category)
                            },
                            onDelete: { category in
                                deleteCategoryWithOptionalConfirm(category)
                            },
                            destination: { category in
                                CategoryDetailView(workspace: workspace, category: category)
                                    .equatable()
                            }
                        )
                    }
                }
            }
        }
    }

    private var sortMode: CategorySortMode {
        CategorySortMode(rawValue: sortModeRaw) ?? .az
    }

    private func setSortMode(_ mode: CategorySortMode) {
        sortModeRaw = mode.rawValue
    }

    private var activeCategories: [Category] {
        sortedCategories(categories.filter { $0.isArchived == false })
    }

    private var archivedCategories: [Category] {
        sortedCategories(categories.filter { $0.isArchived })
    }

    private func sortedCategories(_ source: [Category]) -> [Category] {
        switch sortMode {
        case .az:
            return source.sorted { lhs, rhs in
                lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        case .za:
            return source.sorted { lhs, rhs in
                lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedDescending
            }
        }
    }

    @ViewBuilder
    private var addToolbarButton: some View {
        Button {
            sheetRoute = .add
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel("Add Category")
    }

    @ViewBuilder
    private var sortToolbarButton: some View {
        Menu {
            sortMenuButton(title: "A–Z", mode: .az)
            sortMenuButton(title: "Z–A", mode: .za)
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .accessibilityLabel("Sort")
    }

    private func sortMenuButton(title: String, mode: CategorySortMode) -> some View {
        Button {
            setSortMode(mode)
        } label: {
            HStack {
                Text(title)
                if sortMode == mode {
                    Spacer()
                    Image(systemName: "checkmark")
                }
            }
        }
    }

    private func handleCommand(_ commandID: String) {
        switch commandID {
        case AppCommandID.Categories.sortAZ:
            setSortMode(.az)
        case AppCommandID.Categories.sortZA:
            setSortMode(.za)
        default:
            break
        }
    }

    private func delete(_ category: Category) {
        modelContext.delete(category)
    }

    private func deleteCategoryWithOptionalConfirm(_ category: Category) {
        if confirmBeforeDeleting {
            pendingCategoryDelete = {
                delete(category)
            }
            showingCategoryDeleteConfirm = true
        } else {
            delete(category)
        }
    }

    private func archive(_ category: Category) {
        category.isArchived = true
        category.archivedAt = Date()
    }

    private func unarchive(_ category: Category) {
        category.isArchived = false
        category.archivedAt = nil
    }
}

private enum CategorySortMode: String {
    case az
    case za
}

#Preview("Manage Categories") {
    let container = PreviewSeed.makeContainer()
    PreviewHost(container: container) { ws in
        NavigationStack {
            ManageCategoriesView(workspace: ws)
        }
    }
}
