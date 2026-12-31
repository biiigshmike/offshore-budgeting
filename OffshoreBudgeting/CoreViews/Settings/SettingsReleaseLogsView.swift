//
//  SettingsReleaseLogsView.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/22/26.
//

import SwiftUI

struct SettingsReleaseLogsView: View {

    @State private var isPastVersionsExpanded: Bool = false

    struct ReleaseSection: Identifiable {
        let version: String
        let build: String
        let items: [ReleaseItem]

        var id: String { "\(version)-\(build)" }
        var headerTitle: String {
            String(
                format: String(localized: "What’s New • %@ (Build %@)", defaultValue: "What’s New • %@ (Build %@)", comment: "Release log section header with app version and build number."),
                locale: Locale.current,
                version,
                localizedBuild
            )
        }

        private var localizedBuild: String {
            guard let value = Int(build) else { return build }
            return value.formatted(.number)
        }

        init(version: String, build: String, items: [ReleaseItem]) {
            self.version = version
            self.build = build
            self.items = items
        }
    }

    struct ReleaseItem: Identifiable {
        let systemImage: String
        let title: String
        let description: String
        let isBeta: Bool

        var id: String { "\(systemImage)|\(title)" }

        init(systemImage: String, title: LocalizedStringResource, description: LocalizedStringResource, isBeta: Bool = false) {
            self.systemImage = systemImage
            self.title = String(localized: title)
            self.description = String(localized: description)
            self.isBeta = isBeta
        }

        init(systemImage: String, title: LocalizedStringResource, resolvedDescription: String) {
            self.systemImage = systemImage
            self.title = String(localized: title)
            self.description = resolvedDescription
            self.isBeta = false
        }
    }

    // MARK: - App Version

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0"
    }

    static var appBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    static var currentReleaseSection: ReleaseSection? {
        let current = releaseSections.first {
            $0.version == appVersion && $0.build == appBuild
        }
        #if DEBUG
        // Exercise release notes even when the current development build has no entry yet.
        if UITestSupport.testsPendingProgressPrompts { return current ?? releaseSections.first }
        #endif
        return current
    }

    // MARK: - Sections

    static let releaseSections: [ReleaseSection] = [
        ReleaseSection(
            version: "2.5.6",
            build: "38",
            items: [
                ReleaseItem(
                    systemImage: "list.bullet.clipboard",
                    title: "Review Today",
                    description: "Use the + menu in Review Today to add income or an expense. Today’s date is selected for you."
                ),
                ReleaseItem(
                    systemImage: "globe",
                    title: "Use Offshore in Russian",
                    description: "Russian is now available across the app, widgets, and App Shortcuts."
                ),
                ReleaseItem(
                    systemImage: "person.2.fill",
                    title: "Reconciliation Balances",
                    description: "Fixed an issue where the account balance could differ from the running balance."
                )
            ]
        ),
        ReleaseSection(
            version: "2.5.5",
            build: "35",
            items: [
                ReleaseItem(
                    systemImage: "ladybug.slash",
                    title: "Budgets to Check",
                    description: "Fixes a bug that could freeze the app when opening a budget from Period Review."
                )
            ]
        ),
        ReleaseSection(
            version: "2.5.4",
            build: "30",
            items: [
                ReleaseItem(
                    systemImage: "creditcard",
                    title: "Assign Income to Cards",
                    description: "When you add or edit planned or actual income, you can choose a card. Once the income is marked Actual, it appears on the card under Income Received, separate from Total Spent."
                ),
                ReleaseItem(
                    systemImage: "wrench.adjustable",
                    title: "Small Fixes and Improvements",
                    description: "Choose how many weeks your default budgeting period covers, see your reconciliation balance separately from filtered charges, and get more room in Budget and Card details on wider screens."
                )
            ]
        ),
        ReleaseSection(
            version: "2.5.3",
            build: "29",
            items: [
                ReleaseItem(
                    systemImage: "square.grid.2x2",
                    title: "List and Gallery Views",
                    description: "Switch between List and Gallery in Budgets, Cards, Reconciliations, Categories, and Presets. Each screen remembers your choice."
                ),
                ReleaseItem(
                    systemImage: "calendar.badge.checkmark",
                    title: "Savings Period Review",
                    description: "Review how a completed period’s savings were calculated, correct the closing amount if needed, and confirm it before it updates Offshore Savings."
                ),
                ReleaseItem(
                    systemImage: "list.bullet.rectangle",
                    title: "Apply Presets to Budgets",
                    description: "When you save a preset, add it to one or more eligible budgets to generate its scheduled planned expenses."
                ),
                ReleaseItem(
                    systemImage: "widget.small",
                    title: "Top Category on the Lock Screen",
                    description: "The Category Limit widget can automatically show the category with the highest spending among those with a budget limit."
                ),
                ReleaseItem(
                    systemImage: "sparkles.2",
                    title: "Additional Improvements",
                    description: "Improved workspace setup, refined expense actions and preset schedules, clarified Home calculations, and polished widgets and the Mac Home editor."
                )
            ]
        ),
        ReleaseSection(
            version: "2.5.2",
            build: "27",
            items: [
                ReleaseItem(
                    systemImage: "chart.pie.fill",
                    title: "Recurring Budgets",
                    description: "Set up several budget periods at once. In Add Budget, use Repeat to choose how often it repeats and how many budgets to create, including the first. Tap Preview to check the dates before creating them.\n\nEach budget starts with the same cards, presets, and category goals, and you can edit it independently. To reuse an existing budget’s setup, open it for editing and tap Copy Budget Setup."
                ),
                ReleaseItem(
                    systemImage: "widget.small",
                    title: "Lock Screen Widgets",
                    description: "Small Lock Screen widgets have been added to the collection. Customize your Lock Screen with small variants of Next Planned Expense and Category Limit."
                ),
                ReleaseItem(
                    systemImage: "calendar",
                    title: "All Time in Quick Ranges",
                    description: "Choose All Time from Quick Ranges to see your full history without setting dates manually."
                ),
                ReleaseItem(
                    systemImage: "list.bullet.clipboard",
                    title: "Daily Review Improvements",
                    description: "Open Review Today from Home to see today’s activity, check which expenses are still planned, and break down spending by category or card."
                ),
                ReleaseItem(
                    systemImage: "sparkles.2",
                    title: "Additional Improvements",
                    description: "A few small refinements across Offshore."
                )
            ]
        ),
        ReleaseSection(
            version: "2.5.1",
            build: "25",
            items: [
                ReleaseItem(
                    systemImage: "list.bullet.rectangle",
                    title: "Manage Presets",
                    description: "Manage Presets has a cleaner look and a new detail view for every preset. Tap a preset to compare planned and effective costs over time, review and edit past expenses, and explore its linked budgets."
                ),
                ReleaseItem(
                    systemImage: "ladybug.slash",
                    title: "Set Aside as Savings",
                    description: "Fixed an issue where Set Aside as Savings incorrectly reduced a budget’s Actual Savings. Setting money aside now reduces only your available Offshore Savings balance."
                ),
                ReleaseItem(
                    systemImage: "sailboat.fill",
                    title: "Excursion Mode",
                    description: "Refined Excursion Mode to be more precise. Choose which places trigger nearby spending reminders and how long to wait before being reminded. Configure this to your liking in Settings > Excursion Mode > Preferences"
                ),
                ReleaseItem(
                    systemImage: "sparkles",
                    title: "Fine Polish",
                    description: "Made minor but important visual tweaks here and there to improve the Offshore experience."
                )
            ]
        ),
        ReleaseSection(
            version: "2.5",
            build: "23",
            items: [
                ReleaseItem(
                    systemImage: "figure.wave",
                    title: "A Farewell to Marina, For Now",
                    description: "Marina has been removed in this update as I refocus on what makes Offshore special: private, intentional, manual-first budgeting. While building the experience Marina deserves requires more resources and a growing community, I hope to welcome her back someday."
                ),
                ReleaseItem(
                    systemImage: "slider.horizontal.3",
                    title: "Auto-Configure Category Goals & Savings at Goal Maximums",
                    description: "Plan your spending and see what you could save! Savings at Goal Maximums estimates your savings if you spend up to your category maximums. Auto-Configure fills goals from presets and past spending, including minimums of zero, with a lookback and cushion you can customize.\n\nSee your estimate: Budget Detail > Savings Outlook\nSet goals: Create a budget > Category Goals > Auto-Configure\nCustomize: Settings > Manage Categories > Auto-Configure Goals"
                ),
                ReleaseItem(
                    systemImage: "pencil.and.list.clipboard",
                    title: "Uncategorized Expenses",
                    description: "When enabled, review uncategorized expenses when you next open the app or return it to the foreground.\n\nHow to enable: Settings > General > Behavior"
                ),
                ReleaseItem(
                    systemImage: "tag.fill",
                    title: "A Closer Look at Your Categories",
                    description: "See the full picture of your category spending! Tap any category to explore expenses across all your cards, search your history, and review totals for any date range,vall with the familiar controls you already know.\n\nTry it: Settings > Manage Categories > Tap a category"
                ),
                ReleaseItem(
                    systemImage: "square.and.arrow.down",
                    title: "Workspace Import & Export",
                    description: "Workspaces can now be saved to a file and imported later as a new copy, making it easier to back up your data, move between Local and iCloud, or recover after a reinstall."
                ),
                ReleaseItem(
                    systemImage: "star",
                    title: "Quality of Life Improvements",
                    description: "Several quality of life improvements made to make using Offshore a better experience on your iPhone, iPad, and Mac."
                )
            ]
        ),
        ReleaseSection(
            version: "2.4",
            build: "21",
            items: [
                ReleaseItem(
                    systemImage: "widget.small",
                    title: "Two New Widgets",
                    description: "Forecast Savings and Safe Spend Today widgets are now available for the Home Screen and Lock Screen on iOS, as well as the desktop on macOS."
                ),
                ReleaseItem(
                    systemImage: "sidebar.left",
                    title: "Quick Links",
                    description: "Added the ability to quickly add expenses and income from the sidebar on iPad and Mac."
                ),
                ReleaseItem(
                    systemImage: "chart.bar.xaxis",
                    title: "Spend Trends",
                    description: "The Spend Trends widget on the Home tab now supports pressing any bar in the graph to reveal expenses from that period."
                ),
                ReleaseItem(
                    systemImage: "tag.fill",
                    title: "Archive Categories",
                    description: "Similar to Presets, you can now archive categories from the Manage Categories screen."
                ),
                ReleaseItem(
                    systemImage: "cloud",
                    title: "iCloud Sync Options",
                    description: "What-if Scenarios and your Home tab arrangement can now sync across devices with iCloud enabled. To opt in, go to Settings > iCloud."
                )
            ]
        ),
        ReleaseSection(
            version: "2.3.4",
            build: "20",
            items: [
                ReleaseItem(
                    systemImage: "creditcard.fill",
                    title: "Card and Expense Improvements",
                    description: "Previous releases didn’t accurately support assigning debits, credits, income, or adjustments. This update adds historical card ledger entries and enables precise assignment of each type. You’ll see clearer segmentation of your spending without affecting your actual savings or total spent."
                ),
                ReleaseItem(
                    systemImage: "person.2.fill",
                    title: "Reconciliation Redesign",
                    description: "Reconciliations now have an instantly familiar, streamlined design. Use the search bar to find transactions, category chips for quick filters, and the sort bar to surface results faster."
                ),
                ReleaseItem(
                    systemImage: "banknote.fill",
                    title: "Offshore Savings Refinement",
                    description: "Fixes an issue where post‑dated budgets didn’t always update the Offshore Savings running total.\n\nNote: If the graph or running total doesn’t update right away, edit and save a budget that includes post‑dated entries (for example, adjust an expense), then return and undo the change. This should trigger the update and reflect accurate totals."
                ),
                ReleaseItem(
                    systemImage: "square.2.layers.3d",
                    title: "Shortcut and Widget Support",
                    description: "Offshore is now more accessible across your iOS devices with updated Tap to Pay automation, plus new Lock Screen and Control Center widget support.\n\nPreviously shared iCloud Shortcuts will remain available for now, and the app now includes more precise shortcuts for adding income by SMS or email, adding expenses by email, and Tap to Pay."
                )
            ]
        ),
        ReleaseSection(
            version: "2.3.3",
            build: "18",
            items: [
                ReleaseItem(
                    systemImage: "globe",
                    title: "Language Support",
                    description: "Offshore now supports the following languages:\n\nEnglish\nSpanish\nFrench\nGerman\nPortugese\nArabic\nChinese (Simplified)\n\nMore languages will be added in the future based on community demand."
                ),
                ReleaseItem(
                    systemImage: "calendar.badge.clock",
                    title: "Next Planned Expense",
                    description: "This update fixes an issue where toggling Hide Future Planned Expenses in Settings would render the Next Planned Expense widget empty on the Home tab."
                ),
                ReleaseItem(
                    systemImage: "person.2.fill",
                    title: "Improved Reconciliations and Savings",
                    description: "Fixed an issue where split transactions counted toward savings. Amounts split to a Reconciliation now affect only that balance and no longer impact Offshore Savings Outlook."
                ),
                ReleaseItem(
                    systemImage: "sailboat.fill",
                    title: "Excursion Mode",
                    description: "Resolved an issue where the Dynamic Island widget would not clear itself once time expired. This update also corrects a bug where Location Services did not consistently prompt for permission as expected."
                ),
                ReleaseItem(
                    systemImage: "wand.and.sparkles.inverse",
                    title: "Sparkle and Polish",
                    description: "Other quality of life improvements introduced with this update for a smoother, Offshore experience."
                )
            ]
        ),
        ReleaseSection(
            version: "2.3.2",
            build: "16",
            items: [
                ReleaseItem(
                    systemImage: "pencil.and.list.clipboard",
                    title: "Onboarding Experience",
                    description: "The onboarding process now supports setting up the entire budgeting workspace. Previously, only select features were configured during onboarding."
                ),
                ReleaseItem(
                    systemImage: "sailboat.fill",
                    title: "Excursion Mode",
                    resolvedDescription: excursionModeRefinedDescription
                ),
                ReleaseItem(
                    systemImage: "questionmark.text.page.fill",
                    title: "What If? Scenario Planner",
                    description: "The What If? planner now supports using income in scenarios, instead of only adjusting spending by category. The planner also loads with the current period’s minimum and maximum category caps from active budgets, and includes a field to enter a desired scenario value."
                ),
                ReleaseItem(
                    systemImage: "person.2.fill",
                    title: "Improvements to Reconciliations",
                    description: "Addresses an issue where offsetting an expense via a Reconciliation account would not allow the full available amount to be used."
                ),
                ReleaseItem(
                    systemImage: "banknote.fill",
                    title: "Offshore Savings",
                    description: "The Offshore Savings graph now offers two views: Running Total and Current Period."
                ),
                ReleaseItem(
                    systemImage: "hand.tap.fill",
                    title: "Swipe to Edit or Delete",
                    description: "Swipe gestures are now available for use on the budgets list while the Budgets tab is active."
                ),
                ReleaseItem(
                    systemImage: "inset.filled.capsule",
                    title: "Category Selection",
                    description: "When viewing the details for a selected budget or card, multiple categories can now be selected for filtering. Previously, only one category could be selected at a time."
                ),
                ReleaseItem(
                    systemImage: "bolt.circle.fill",
                    title: "Quick Actions",
                    description: "The Quick Actions options for Add Income to Offshore, Add Expense to Offshore, and Tap to Pay have been removed.\n\nWhile the goal was to share Tap to Pay automations through Shortcuts, reliable setup proved difficult. The Help Guide now includes step-by-step instructions to configure these automations manually on the device you want to use with Tap to Pay."
                )
            ]
        ),
        ReleaseSection(
            version: "2.3.1",
            build: "13",
            items: [
                ReleaseItem(
                    systemImage: "wand.and.sparkles.inverse",
                    title: "Quality of Life Improvements",
                    description: "2.3.1 includes quality of life improvements."
                ),
                ReleaseItem(
                    systemImage: "ladybug.slash",
                    title: "Squashed Bugs",
                    description: "Fixed a bug on Accounts where pressing the plus button did not render the Add Card or Add Reconcilation form."
                ),
                ReleaseItem(
                    systemImage: "banknote.fill",
                    title: "Enhancements to Offshore Savings",
                    description: "The in-app, workspace-scoped Offshore Savings now supports adding negative manual entries to transfer any amount of the running balance 'out' of Offshore Savings to reflect when funds are moved to your actual bank's savings account."
                ),
                ReleaseItem(
                    systemImage: "slider.horizontal.below.rectangle",
                    title: "Splitting Transactions",
                    description: "Splitting transactions now supports splitting by percentage using a slider. This makes it so that the split amount value can be calculated easily."
                )
            ]
        ),
        ReleaseSection(
            version: "2.3",
            build: "9",
            items: [
                ReleaseItem(
                    systemImage: "sailboat.fill",
                    title: "Excursion Mode",
                    description: "Heading out to explore? Activate Excursion Mode to receive gentle reminders to log expenses when you’re near relevant points of interest. All processing happens on-device and can be turned on or off anytime."
                ),
                ReleaseItem(
                    systemImage: "wallet.bifold.fill",
                    title: "Reconciliations and Savings: Now on the Accounts Tab",
                    description: "Accounts is now your place for Cards, Reconciliations, and workspace-scoped Offshore Savings! You can now split expenses and track reconciliations. When adding or editing an expense, choose to split or offset it against a Reconciliation. View the running total and full expense history in Cards > Reconciliation. At the end of your budget periods, your Offshore Savings will keep a running total. This feature is designed to help offset future expenses with any surplus savings."
                ),
                ReleaseItem(
                    systemImage: "square.2.layers.3d.top.filled",
                    title: "Quick Actions",
                    description: "Optional Quick Actions are now available through Shortcuts and Automations. You’ll see them during Onboarding and in Settings > Install Quick Actions.\n\nThese are completely optional and can help automate adding income from SMS or email notifications, as well as logging expenses from Apple Wallet taps. Offshore works perfectly without them."
                ),
                ReleaseItem(
                    systemImage: "filemenu.and.selection",
                    title: "Screen-Aware Keyboard Shortcuts",
                    description: "The iPad and Mac menu bar has been refined with screen-aware keyboard shortcuts. Shortcuts now appear only where relevant and are organized into the appropriate menu sections."
                ),
                ReleaseItem(
                    systemImage: "eye",
                    title: "Expense Display",
                    description: "In Settings > General > Expense Display, it is now possible to hide future expenses from view, as well as excluding future expenses from being calculated. To toggle this temporarily, look for the eye button on Budget Details and Card Details."
                ),
                ReleaseItem(
                    systemImage: "widget.large.badge.plus",
                    title: "Two New Home Screen Widgets",
                    description: "Next Planned Expense and Spend Trends widgets are now available for the Home Screen. The Large and XXL Spend Trends widgets also incorporate Category Spotlight elements, showing spending by category as a percentage."
                )
            ]
        ),
        ReleaseSection(
            version: "2.2.1",
            build: "8",
            items: [
                ReleaseItem(
                    systemImage: "ladybug.slash",
                    title: "Swept for Bugs",
                    description: "Cleaned around the vault and managed to squash a few bugs and improve some UI glitches in the process."
                )
            ]
        ),
        ReleaseSection(
            version: "2.2",
            build: "7",
            items: [
                ReleaseItem(
                    systemImage: "server.rack",
                    title: "Database Migration",
                    description: "Upgraded Offshore’s underlying data storage for a faster, more reliable experience. If you were part of the beta, you’ll need to delete the previous version before installing 2.2. This change sets Offshore up for smoother sailing long-term."
                ),
                ReleaseItem(
                    systemImage: "wand.and.sparkles.inverse",
                    title: "App-Wide Sparkle and Polish",
                    description: "Small but noticeable app-wide improvements. The app will still feel instantly familiar, just with a more refined and timeless look."
                )
            ]
        ),
        ReleaseSection(
            version: "2.1.1",
            build: "1",
            items: [
                ReleaseItem(
                    systemImage: "building.columns.fill",
                    title: "Behind the Vault Improvements",
                    description: "Reinforced the vault for Offshore’s future, and cleared out a few barnacles so everything runs a bit faster."
                ),
                ReleaseItem(
                    systemImage: "tray.and.arrow.down.fill",
                    title: "Improvements to Importing Expenses",
                    description: "Incoming entries now come in with cleaner names instead of long strings of bank text. You can store preferred names locally so future imports recognize them automatically with the press of a toggle."
                )
            ]
        ),
        ReleaseSection(
            version: "2.1",
            build: "4",
            items: [
                ReleaseItem(
                    systemImage: "tray.and.arrow.down.fill",
                    title: "Import Entries",
                    description: "Import entries and income (.csv only) directly into a card from its detail view. Select what you want, then attach them instantly."
                ),
                ReleaseItem(
                    systemImage: "creditcard.fill",
                    title: "Customizable Card Appearances and Effects",
                    description: "Updated the Card creation form with a new Effects feature. Find the perfect effect to pair with your Card’s theme."
                ),
                ReleaseItem(
                    systemImage: "accessibility",
                    title: "Accessibility Improvements",
                    description: "App-wide accessibility updates, including Dynamic Type support and improved contrast. The Home grid was simplified to ensure full compliance."
                )
            ]
        ),
        ReleaseSection(
            version: "2.0",
            build: "1",
            items: [
                ReleaseItem(
                    systemImage: "building.columns.fill",
                    title: "Offshore Released to the Public",
                    description: "The vault is officially ready for its first Offshore account!"
                ),
                ReleaseItem(
                    systemImage: "widget.large.badge.plus",
                    title: "Widgets In and Out of the App",
                    description: "Track the metrics you care about most. Home is your dedicated budget dashboard, pin and reorder widgets to your liking. You can also pin select metrics on your iOS/macOS Home Screen."
                ),
                ReleaseItem(
                    systemImage: "sparkles",
                    title: "Polished the Vault Inside and Out",
                    description: "From the early days of landing on this deserted island to now, the app has been refined and polished throughout. Identity and brand have been set to sustain."
                )
            ]
        ),
        ReleaseSection(
            version: "1.0",
            build: "1",
            items: [
                ReleaseItem(
                    systemImage: "sailboat.fill",
                    title: "Set Sail to Find Better Waters",
                    description: "Embarked on a journey to create a budgeting app that values privacy, simplicity, and creative solutions. Dreamed day and night of an app that helps track and plan income, log expenses and understand spending, and build better habits to increase savings."
                )
            ]
        )
    ]

    private static var excursionModeRefinedDescription: String {
        let fullyOnDevice = 1.0.formatted(.percent.precision(.fractionLength(0)))
        return String(
            format: String(
                localized: "Excursion Mode has been refined to deliver more precise notifications near relevant points of interest, while still processing everything %@ on-device.",
                defaultValue: "Excursion Mode has been refined to deliver more precise notifications near relevant points of interest, while still processing everything %@ on-device.",
                comment: "Release note describing refined Excursion Mode behavior while emphasizing fully on-device processing."
            ),
            locale: Locale.current,
            fullyOnDevice
        )
    }

    private var featuredReleaseSection: ReleaseSection? {
        Self.currentReleaseSection ?? Self.releaseSections.first
    }

    private var pastReleaseSections: [ReleaseSection] {
        guard let featuredReleaseSection else { return Self.releaseSections }
        return Self.releaseSections.filter { $0.id != featuredReleaseSection.id }
    }

    var body: some View {
        let pastReleaseSections = self.pastReleaseSections
        List {
            if let featuredReleaseSection {
                Section("Current Version") {
                    VStack(alignment: .leading, spacing: 14) {
                        ReleaseSectionHeader(section: featuredReleaseSection)

                        ForEach(featuredReleaseSection.items) { item in
                            ReleaseRow(item: item)
                        }
                    }
                }
            }

            if pastReleaseSections.isEmpty == false {
                let pastVersionRows = ForEach(pastReleaseSections) { section in
                    NavigationLink {
                        ReleaseSectionDetailView(section: section)
                    } label: {
                        ReleaseSectionSummaryRow(section: section)
                    }
                }
                Section {
                    #if targetEnvironment(macCatalyst)
                    TrailingDisclosureRow(
                        title: String(localized: "Past Versions"),
                        isExpanded: $isPastVersionsExpanded,
                        detail: pastReleaseSections.count.formatted()
                    )

                    if isPastVersionsExpanded {
                        pastVersionRows
                    }
                    #else
                    DisclosureGroup(isExpanded: $isPastVersionsExpanded) {
                        pastVersionRows
                    } label: {
                        LabeledContent("Past Versions") {
                            Text(pastReleaseSections.count, format: .number)
                                .foregroundStyle(.secondary)
                        }
                    }
                    #endif
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Release Logs")
    }
}

// MARK: - Section Header

private struct ReleaseSectionHeader: View {

    let section: SettingsReleaseLogsView.ReleaseSection

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(section.version)
                .font(.title3.weight(.semibold))

            Text(buildText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var buildText: String {
        String(
            format: String(
                localized: "Build %@",
                defaultValue: "Build %@",
                comment: "Build label for a release log summary."
            ),
            locale: Locale.current,
            localizedBuild
        )
    }

    private var localizedBuild: String {
        guard let value = Int(section.build) else { return section.build }
        return value.formatted(.number)
    }
}

// MARK: - Row

private struct ReleaseRow: View {

    let item: SettingsReleaseLogsView.ReleaseItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: item.systemImage)
                .font(.system(size: 18))
                .foregroundStyle(Color("AccentColor"))
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 4) {
                ReleaseItemTitle(item: item)

                Text(item.description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}

struct ReleaseItemTitle: View {
    let item: SettingsReleaseLogsView.ReleaseItem

    var body: some View {
        if item.isBeta {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title.fixedSize(horizontal: true, vertical: false)
                    betaBadge
                }

                VStack(alignment: .leading, spacing: 4) {
                    title
                    betaBadge
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            title
        }
    }

    private var title: some View {
        Text(item.title)
            .font(.headline)
            .foregroundStyle(.primary)
    }

    private var betaBadge: some View {
        Text("Beta")
            .textCase(.uppercase)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.accentColor.opacity(0.18), in: Capsule())
            .fixedSize()
    }
}

// MARK: - Past Version Row

private struct ReleaseSectionSummaryRow: View {

    let section: SettingsReleaseLogsView.ReleaseSection

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(section.version)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)

            Text(buildText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var buildText: String {
        let localizedBuild: String
        if let value = Int(section.build) {
            localizedBuild = value.formatted(.number)
        } else {
            localizedBuild = section.build
        }

        return String(
            format: String(
                localized: "Build %@",
                defaultValue: "Build %@",
                comment: "Build label for a release log summary."
            ),
            locale: Locale.current,
            localizedBuild
        )
    }
}

// MARK: - Detail

private struct ReleaseSectionDetailView: View {

    let section: SettingsReleaseLogsView.ReleaseSection

    var body: some View {
        List {
            Section {
                ReleaseSectionHeader(section: section)
            }

            Section("Release Notes") {
                ForEach(section.items) { item in
                    ReleaseRow(item: item)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(section.version)
    }
}

#Preview("Release Logs") {
    NavigationStack {
        SettingsReleaseLogsView()
    }
}
