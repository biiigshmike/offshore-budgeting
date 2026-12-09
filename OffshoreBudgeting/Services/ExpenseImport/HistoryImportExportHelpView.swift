import SwiftUI

struct HistoryImportExportHelpView: View {
    let source: HistoryImportSource

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                exportSteps

                Section("In Offshore") {
                    if source == .ynab {
                        Text(source.fileInstructions)
                    } else {
                        Text("Save the CSV where this device can access it, then choose it in Offshore.")
                    }
                }

                if let url = source.exportHelpURL {
                    Section {
                        Link("Official export guide", destination: url)
                    }
                }
            }
            .navigationTitle("Export Help")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SheetCloseToolbarItem { dismiss() }
            }
        }
    }

    @ViewBuilder
    private var exportSteps: some View {
        switch source {
        case .ynab:
            Section("On the web") {
                Text("Open YNAB in a browser and select your plan name at the top of the sidebar.")
                Text("Choose Export Plan.")
            }
        case .copilot:
            Section("On iPhone") {
                Text("In Copilot Money, open Settings and scroll to Account.")
                Text("Tap Export your transactions.")
                Text("Tap the share button and save the CSV to Files.")
            }

            Section("On iPad, Mac, or the web") {
                Text("Open Transactions, apply any filters you want, and export the CSV.")
            }
        case .rocketMoney:
            Section("In the Rocket Money app") {
                Text("Open Transactions and tap the menu in the top-right corner.")
                Text("Choose CSV Download, set any filters, and tap Export.")
            }

            Section("On the web") {
                Text("Open Transactions and select Export.")
                Text("Set any filters and select Export again.")
            }

            Section("Download your CSV") {
                Text("On a computer, open the email from Rocket Money and select Download File.")
            }
        case .statements:
            EmptyView()
        }
    }
}
