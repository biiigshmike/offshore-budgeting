//
//  AddCategoryView.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/21/26.
//

import SwiftUI
import SwiftData

struct AddCategoryView: View {

    let workspace: Workspace
    var onCreated: ((Category) -> Void)?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var color: Color = CategoryFormView.color(fromHex: "#3B82F6")

    @State private var saveErrorMessage = ""
    @State private var showingSaveError = false

    private var trimmedName: String {
        CategoryFormView.trimmedName(name)
    }

    private var canSave: Bool {
        CategoryFormView.canSave(name: name)
    }

    var body: some View {
        CategoryFormView(name: $name, color: $color)
            .navigationTitle("Add Category")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                        .tint(.accentColor)
                        .glassProminentButtonStyleCompat()
                }
            }
            .onAppear {
                guard DebugScreenshotFormDefaults.isEnabled else { return }
                if CategoryFormView.trimmedName(name).isEmpty {
                    name = DebugScreenshotFormDefaults.categoryName
                }
            }
            .blocksAutomaticExpenseReview(while: showingSaveError)
            .alert("Couldn't Save", isPresented: $showingSaveError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(saveErrorMessage)
            }
    }

    private func save() {
        let hex = CategoryFormView.hexString(from: color)

        let category = Category(
            name: trimmedName,
            hexColor: hex,
            workspace: workspace
        )

        modelContext.insert(category)
        do {
            try WorkspaceProgressService.saveCompleting([.category], in: workspace) {
                try modelContext.save()
            }
        } catch {
            modelContext.delete(category)
            saveErrorMessage = error.localizedDescription
            showingSaveError = true
            return
        }
        onCreated?(category)
        dismiss()
    }
}

#Preview("Add Category") {
    let container = PreviewSeed.makeContainer()
    PreviewHost(container: container) { ws in
        NavigationStack {
            AddCategoryView(workspace: ws)
        }
    }
}
