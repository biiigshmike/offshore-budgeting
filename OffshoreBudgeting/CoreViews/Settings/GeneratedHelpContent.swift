//
//  GeneratedHelpContent.swift
//  OffshoreBudgeting
//
//  In-app help content source for Offshore.
//  Maintained directly in this file.
//

import Foundation
#if canImport(UIKit)
import UIKit
#endif

enum GeneratedHelpAudience {
    case phone
    case nonPhone

    static var current: GeneratedHelpAudience {
        #if targetEnvironment(macCatalyst)
        return .nonPhone
        #elseif canImport(UIKit)
        return UIDevice.current.userInterfaceIdiom == .phone ? .phone : .nonPhone
        #else
        return .nonPhone
        #endif
    }
}

enum GeneratedHelpDestinationGroup: String {
    case gettingStarted
    case coreScreens
}

enum GeneratedHelpIconStyle: String {
    case gray
    case blue
    case purple
    case red
    case green
    case orange
}

struct GeneratedHelpSectionMediaItem: Identifiable, Hashable {
    let id: String
    let assetName: String
    let displayTitle: String?
    let bodyText: String
    let fullscreenCaptionText: String?

    init(
        id: String,
        assetName: String,
        displayTitle: LocalizedStringResource?,
        bodyText: LocalizedStringResource,
        fullscreenCaptionText: LocalizedStringResource?
    ) {
        self.id = id
        self.assetName = assetName
        self.displayTitle = displayTitle.map(String.init(localized:))
        self.bodyText = String(localized: bodyText)
        self.fullscreenCaptionText = fullscreenCaptionText.map(String.init(localized:))
    }

    init(
        id: String,
        assetName: String,
        resolvedDisplayTitle: String?,
        resolvedBodyText: String,
        resolvedFullscreenCaptionText: String?
    ) {
        self.id = id
        self.assetName = assetName
        self.displayTitle = resolvedDisplayTitle
        self.bodyText = resolvedBodyText
        self.fullscreenCaptionText = resolvedFullscreenCaptionText
    }
}

struct GeneratedHelpSectionLinkItem: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String?
    let systemImageName: String
    let url: URL
    let accessoryText: String?

    init(
        id: String,
        title: String,
        subtitle: String? = nil,
        systemImageName: String,
        url: URL,
        accessoryText: String? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.systemImageName = systemImageName
        self.url = url
        self.accessoryText = accessoryText
    }
}

struct GeneratedHelpSection: Identifiable, Hashable {
    let id: String
    let header: String?
    let bodyText: String
    let mediaItems: [GeneratedHelpSectionMediaItem]
    let linkItems: [GeneratedHelpSectionLinkItem]

    init(
        id: String,
        header: LocalizedStringResource?,
        bodyText: LocalizedStringResource,
        mediaItems: [GeneratedHelpSectionMediaItem],
        linkItems: [GeneratedHelpSectionLinkItem] = []
    ) {
        self.id = id
        self.header = header.map(String.init(localized:))
        self.bodyText = String(localized: bodyText)
        self.mediaItems = mediaItems
        self.linkItems = linkItems
    }

    init(
        id: String,
        resolvedHeader: String?,
        resolvedBodyText: String,
        mediaItems: [GeneratedHelpSectionMediaItem] = [],
        linkItems: [GeneratedHelpSectionLinkItem] = []
    ) {
        self.id = id
        self.header = resolvedHeader
        self.bodyText = resolvedBodyText
        self.mediaItems = mediaItems
        self.linkItems = linkItems
    }
}

struct GeneratedHelpLeafTopic: Identifiable, Hashable {
    let id: String
    let destinationID: String
    let title: String
    let sections: [GeneratedHelpSection]

    init(id: String, destinationID: String, title: LocalizedStringResource, sections: [GeneratedHelpSection]) {
        self.id = id
        self.destinationID = destinationID
        self.title = String(localized: title)
        self.sections = sections
    }

    init(id: String, destinationID: String, resolvedTitle: String, sections: [GeneratedHelpSection]) {
        self.id = id
        self.destinationID = destinationID
        self.title = resolvedTitle
        self.sections = sections
    }

    var searchableText: String {
        faqSearchText
    }

    var faqSearchText: String {
        var parts: [String] = [title]

        for section in sections {
            if let header = section.header {
                parts.append(header)
            }

            parts.append(section.bodyText)
            parts.append(contentsOf: section.linkItems.map(\.title))
            parts.append(contentsOf: section.linkItems.compactMap(\.subtitle))
            parts.append(contentsOf: section.linkItems.compactMap(\.accessoryText))
            parts.append(contentsOf: section.mediaItems.compactMap(\.displayTitle))
            parts.append(contentsOf: section.mediaItems.map(\.bodyText))
            parts.append(contentsOf: section.mediaItems.compactMap(\.fullscreenCaptionText))
        }

        return parts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    func mediaItems(for section: GeneratedHelpSection) -> [GeneratedHelpSectionMediaItem] {
        section.mediaItems
    }

    func linkItems(for section: GeneratedHelpSection) -> [GeneratedHelpSectionLinkItem] {
        section.linkItems
    }
}

struct GeneratedHelpDestination: Identifiable, Hashable {
    let id: String
    let title: String
    let group: GeneratedHelpDestinationGroup
    let iconSystemName: String
    let iconStyle: GeneratedHelpIconStyle
    let leafTopicIDs: [String]

    init(
        id: String,
        title: LocalizedStringResource,
        group: GeneratedHelpDestinationGroup,
        iconSystemName: String,
        iconStyle: GeneratedHelpIconStyle,
        leafTopicIDs: [String]
    ) {
        self.id = id
        self.title = String(localized: title)
        self.group = group
        self.iconSystemName = iconSystemName
        self.iconStyle = iconStyle
        self.leafTopicIDs = leafTopicIDs
    }
}

enum GeneratedHelpContent {
    static let bookTitle: String = String(localized: "Offshore Help", defaultValue: "Offshore Help", comment: "Title for the in-app help book.")
    static let bookIdentifier: String = "com.mb.offshore.help"

    // MARK: - Destinations

    static let destinations: [GeneratedHelpDestination] = [
        GeneratedHelpDestination(
            id: "introduction",
            title: "Introduction",
            group: .gettingStarted,
            iconSystemName: "exclamationmark.bubble",
            iconStyle: .blue,
            leafTopicIDs: [
                "introduction-building-blocks",
                "introduction-planned-expenses",
                "introduction-variable-expenses",
                "introduction-planned-income",
                "introduction-actual-income",
                "introduction-budgets",
                "introduction-calculations",
                "introduction-import",
                "introduction-quick-actions",
                "introduction-excursion-mode"
            ]
        ),
        GeneratedHelpDestination(
            id: "home",
            title: "Home",
            group: .coreScreens,
            iconSystemName: "house.fill",
            iconStyle: .purple,
            leafTopicIDs: [
                "home-overview",
                "home-system-widgets",
                "home-review-today",
                "home-customization",
                "home-widgets"
            ]
        ),
        GeneratedHelpDestination(
            id: "budgets",
            title: "Budgets",
            group: .coreScreens,
            iconSystemName: "chart.pie.fill",
            iconStyle: .blue,
            leafTopicIDs: [
                "budgets-overview",
                "budgets-budget-details",
                "budgets-category-goals",
                "budgets-calculations"
            ]
        ),
        GeneratedHelpDestination(
            id: "income",
            title: "Income",
            group: .coreScreens,
            iconSystemName: "calendar",
            iconStyle: .red,
            leafTopicIDs: [
                "income-overview",
                "income-planned-vs-actual",
                "income-calculations"
            ]
        ),
        GeneratedHelpDestination(
            id: "accounts",
            title: "Accounts",
            group: .coreScreens,
            iconSystemName: "wallet.bifold.fill",
            iconStyle: .green,
            leafTopicIDs: [
                "accounts-overview",
                "accounts-card-details",
                "accounts-transaction-types",
                "accounts-calculations",
                "accounts-reconciliations",
                "accounts-savings-account"
            ]
        ),
        GeneratedHelpDestination(
            id: "settings",
            title: "Settings",
            group: .coreScreens,
            iconSystemName: "gear",
            iconStyle: .gray,
            leafTopicIDs: [
                "settings-overview",
                "settings-general",
                "settings-privacy",
                "settings-notifications",
                "settings-icloud",
                "settings-quick-actions",
                "settings-categories",
                "settings-presets",
                "settings-workspaces"
            ]
        )
    ]

    // MARK: - Leaf Topics

    static let allLeafTopics: [GeneratedHelpLeafTopic] = [
        // MARK: Introduction

        GeneratedHelpLeafTopic(
            id: "introduction-building-blocks",
            destinationID: "introduction",
            title: "The Building Blocks",
            sections: [
                textSection(
                    id: "introduction-building-blocks-1",
                    header: "Budget Your Way",
                    body: "A workspace keeps one group of finances together, like Personal or Work. A budget covers dates you choose. Pick which cards it includes, add the bills you expect, and record purchases as they happen."
                ),
                textSection(
                    id: "introduction-building-blocks-2",
                    header: "Where To Find Everything",
                    body: "Open Home for a summary. Use Budgets to plan your spending, Income to record money coming in, and Accounts to review cards, shared expenses, and Offshore Savings. Use Settings to manage categories, presets, and your preferences."
                ),
                textSection(
                    id: "introduction-building-blocks-3",
                    header: "Basic Workflow",
                    body: "Start with a budget for the next week, payday, or month. Choose the cards and bills to include. As you go, enter purchases and paychecks. Add a category like Groceries if you want to see that spending together."
                ),
                textSection(
                    id: "introduction-building-blocks-4",
                    header: "Verify Your Setup",
                    body: "Open the budget you just set up. Check its dates, cards, and planned bills. On Home, check the selected dates before comparing totals."
                ),
                textSection(
                    id: "introduction-building-blocks-5",
                    header: "Start With a Few Labels",
                    body: "Use names you can recognize later. For example, name a workspace Personal and use a category called Groceries for trips to the supermarket."
                ),
                textSection(
                    id: "introduction-sidebar-quick-links",
                    header: "Quick Links on iPad and Mac",
                    body: "Choose Add Expense or Add Income under Quick Links in the sidebar. This opens the entry form from wherever you are in Offshore."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "introduction-planned-expenses",
            destinationID: "introduction",
            title: "Planned Expenses",
            sections: [
                textSection(
                    id: "introduction-planned-expenses-1",
                    header: "What Planned Expenses Mean",
                    body: "A planned expense is a bill you expect to pay, like rent or electricity. It gives your budget an amount to work with before the bill is paid."
                ),
                textSection(
                    id: "introduction-planned-expenses-2",
                    header: "Schedule a Planned Bill",
                    body: "In Settings › Manage Presets, make a preset for the bill with an amount, card, and schedule. Add that preset in Add Budget or Budget Details › Manage Presets. If the budget includes the bill’s date and card, Offshore adds the bill to Planned Expenses."
                ),
                textSection(
                    id: "introduction-planned-expenses-3",
                    header: "Recording a Paid Bill",
                    body: "In Budget Details or Card Details, open the bill. Enter what you paid in Actual Amount (optional), then choose Save. If you paid the expected amount, choose As Planned from the bill’s actions.\n\nOffshore uses the $80 estimate until you enter what you paid. If you enter $72, the bill counts as $72. Use the original bill so the payment only counts once."
                ),
                textSection(
                    id: "introduction-planned-expenses-4",
                    header: "Check Your Bills",
                    body: "Open Planned Expenses in your budget and check that each bill appears on the right date. Check that its preset and card are included if a bill is missing."
                ),
                textSection(
                    id: "introduction-planned-expenses-5",
                    header: "When a Bill Changes",
                    body: "Edit the preset if you expect the bill to cost more or less in future budgets. Before removing a preset from an existing budget, see Delete a Budget or Change Its Links in Help › Budgets › Budget Details."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "introduction-variable-expenses",
            destinationID: "introduction",
            title: "Variable Expenses",
            sections: [
                textSection(
                    id: "introduction-variable-expenses-1",
                    header: "What Variable Expenses Mean",
                    body: "A variable expense records something that happened on a card. In Add Expense, choose Debit for a purchase, Credit for a refund, or Adjustment to add a positive correction to your card history."
                ),
                textSection(
                    id: "introduction-variable-expenses-2",
                    header: "Where To Record Them",
                    body: "In Budget Details or Card Details, choose Add Expense. Enter a description and amount, then check the card and date. Pick a category if you want to group the expense with others like it."
                ),
                textSection(
                    id: "introduction-variable-expenses-3",
                    header: "Use a Clear Description",
                    body: "A name like Corner Market can help you find the purchase later. Add it while you still remember the amount and the card you used."
                ),
                textSection(
                    id: "introduction-variable-expenses-4",
                    header: "Check Where It Appears",
                    body: "One purchase can appear in several budgets if each budget includes its card and date. You only need to enter the purchase once."
                ),
                textSection(
                    id: "introduction-variable-expenses-5",
                    header: "Keep Categories Simple",
                    body: "Use a category like Groceries to group similar purchases. You can leave Category blank and come back to it later."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "introduction-planned-income",
            destinationID: "introduction",
            title: "Planned Income",
            sections: [
                textSection(
                    id: "introduction-planned-income-1",
                    header: "What Planned Income Means",
                    body: "Planned income is money you expect to get. Add a paycheck on its expected date so Offshore can include it in your savings estimates."
                ),
                textSection(
                    id: "introduction-planned-income-2",
                    header: "Where To Enter It",
                    body: "In Income, choose + › Add Income. Set Type to Planned, then enter the source, amount, and expected date. For a regular paycheck, see Set Up or Edit Recurring Income in Help › Income › Planned vs Actual."
                ),
                textSection(
                    id: "introduction-planned-income-3",
                    header: "Update Your Plan",
                    body: "If you expect a different amount or payday, edit the planned entry. Add an Actual entry when you receive the money so you can compare it with your plan."
                ),
                textSection(
                    id: "introduction-planned-income-4",
                    header: "Check Your Planned Total",
                    body: "If planned income on Home looks off, check the dates you selected and look for missing or repeated entries in Income."
                ),
                textSection(
                    id: "introduction-planned-income-5",
                    header: "An Example",
                    body: "If you expect $500 on Friday, enter $500 as Planned. If you receive $480, enter $480 as Actual to see both amounts."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "introduction-actual-income",
            destinationID: "introduction",
            title: "Actual Income",
            sections: [
                textSection(
                    id: "introduction-actual-income-1",
                    header: "What Actual Income Means",
                    body: "Actual income is money you received, like a paycheck that reached your account. Offshore uses it to show what came in during the dates you select."
                ),
                textSection(
                    id: "introduction-actual-income-2",
                    header: "Where To Record It",
                    body: "In Income, choose + › Add Income. Under Type, select Actual. Enter the source, amount, and date you received it, then choose Save."
                ),
                textSection(
                    id: "introduction-actual-income-3",
                    header: "Use the Date You Received It",
                    body: "If a paycheck was expected Friday but arrived Monday, use Monday for the Actual entry. That way, the money appears in the period when you received it."
                ),
                textSection(
                    id: "introduction-actual-income-4",
                    header: "Verify Totals",
                    body: "Check the saved income on its date. If your total looks too high, look for a repeated entry or a date in the wrong period."
                ),
                textSection(
                    id: "introduction-actual-income-5",
                    header: "Name the Source",
                    body: "Use a name you’ll recognize, like Paycheck or Babysitting. Separate entries help you see where each payment came from."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "introduction-budgets",
            destinationID: "introduction",
            title: "Budgets",
            sections: [
                textSection(
                    id: "introduction-budgets-1",
                    header: "What A Budget Is",
                    body: "A budget shows what came in and what you spent between two dates. Choose which cards it includes, and add presets for bills you expect."
                ),
                textSection(
                    id: "introduction-budgets-2",
                    header: "Where To Create It",
                    body: "Open Budgets and choose +. You can make a budget for a week, a month, or dates that fit a payday."
                ),
                textSection(
                    id: "introduction-budgets-3",
                    header: "Keep Your Budget Up to Date",
                    body: "Enter new purchases and paychecks as they happen. When you pay a planned bill, open it and record what you paid."
                ),
                textSection(
                    id: "introduction-budgets-4",
                    header: "Check Your Budget Totals",
                    body: "Check the budget’s dates and linked cards if a purchase is missing. Check the dates selected on Home before comparing its totals with a budget."
                ),
                textSection(
                    id: "introduction-budgets-5",
                    header: "Budget Pitfalls",
                    body: "When you change an existing budget’s dates, cards, or presets, check which generated planned expenses may be removed. For the effects of each action, see Delete a Budget or Change Its Links in Help › Budgets › Budget Details. Overlapping budgets can show the same variable expense when they both include its card and date."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "introduction-calculations",
            destinationID: "introduction",
            title: "Calculations",
            sections: [
                textSection(
                    id: "introduction-calculations-1",
                    header: "How Calculations Work",
                    body: "Offshore adds up the entries that fit the dates and filters on a screen. Change the dates or choose a different card, and you can see a different total."
                ),
                textSection(
                    id: "introduction-calculations-2",
                    header: "Where Calculations Appear",
                    body: "Look for labels such as Planned Income and Actual Income. Planned income is what you expect. Actual income is what you received."
                ),
                textSection(
                    id: "introduction-calculations-3",
                    header: "Read a Total",
                    body: "Open How is this calculated? where it appears to see what went into a number."
                ),
                textSection(
                    id: "introduction-calculations-4",
                    header: "Verify A Number",
                    body: "Start with dates, then check which entries were counted. Look for a missing or repeated entry and check whether you saved it as planned or actual."
                ),
                textSection(
                    id: "introduction-calculations-5",
                    header: "Compare the Same Dates",
                    body: "A total for this week can differ from a total for this month. Check the date range and card or category filters on each screen before comparing totals."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "introduction-import",
            destinationID: "introduction",
            title: "Import",
            sections: [
                textSection(
                    id: "introduction-import-1",
                    header: "What Import Is For",
                    body: "Import reads a file or picture and makes a list of expenses or income for you to check. You choose which entries to save."
                ),
                mediaSection(
                    id: "introduction-import-2",
                    header: "Import a Statement or Income Records",
                    body: "1. For card transactions, open Accounts › Cards, select the card, then choose + › Import Expenses. For income, open Income and choose + › Import Income.\n2. Choose Source, then choose Import from Files for a CSV, PDF, or image, or Import from Photos for an image.\n3. On iPhone or iPad, tap a selection circle to check one row, or drag across several circles. On Mac, click a circle to toggle that row independently.\n4. Use Select All to check eligible rows. Possible duplicates stay unchecked unless you select them yourself. Use Deselect All to clear your selection.\n5. Check Selected for Import, then choose Import to save those rows. Import Income saves income as Actual and skips expenses, credits, and adjustments.",
                    media: [
                        mediaItem(
                            id: "introduction-import-2-expenses",
                            assetName: "Help/CoreScreens/Accounts/Card Details/import-expenses",
                            bodyText: "Choose which expense rows to include, then use the pencil to make changes.",
                            fullscreenCaptionText: "Review checked rows before importing expenses."
                        ),
                        mediaItem(
                            id: "introduction-import-2-income",
                            assetName: "Help/CoreScreens/Income/Overview/import-income",
                            bodyText: "Check the income rows to import and review any skipped rows.",
                            fullscreenCaptionText: "Review selected income and skipped rows."
                        )
                    ]
                ),
                mediaSection(
                    id: "introduction-import-3",
                    header: "Review Duplicates and Missing Import Data",
                    body: "Review Possible Matches, Possible Duplicates, and Needs More Data. Leave entries you already saved unchecked. Choose the pencil to open Edit Transaction. Correct the amount or other missing details, choose a category when required, and check the date so the entry appears in the right budget period. Look under Source Data to compare with the original entry.\n\nTurn on Save for Future Imports to remember the merchant or income source name and, for expenses, the category in this workspace. Choose Done to return to the review. Choose Import when you’re ready to save.",
                    media: [
                        mediaItem(
                            id: "introduction-import-3-editor",
                            assetName: "Help/Introduction/Import/edit-transaction",
                            bodyText: "Use Edit Transaction to correct the entry before importing it.",
                            fullscreenCaptionText: "Choose a category and review Save for Future Imports."
                        )
                    ]
                ),
                textSection(
                    id: "introduction-import-4",
                    header: "Verify The Result",
                    body: "After importing, open a few entries and check their dates, amounts, and categories. Check that the number of added entries matches what you selected."
                ),
                textSection(
                    id: "introduction-import-5",
                    header: "Before Importing the Same File Again",
                    body: "Check Possible Duplicates and leave anything you already saved unselected. Check each category so the expenses show up in the right place."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "introduction-quick-actions",
            destinationID: "introduction",
            title: "Quick Actions",
            sections: quickActionsGuideSections(prefix: "introduction-quick-actions", isSettingsVariant: false)
        ),
        GeneratedHelpLeafTopic(
            id: "introduction-excursion-mode",
            destinationID: "introduction",
            title: "Excursion Mode",
            sections: [
                textSection(
                    id: "introduction-excursion-mode-1",
                    header: "What Excursion Mode Is",
                    body: "Excursion Mode helps you remember to log spending while you’re out. For example, start it before a shopping trip to get a reminder near places you choose."
                ),
                textSection(
                    id: "introduction-excursion-mode-2",
                    header: "Start or Stop Excursion Mode",
                    body: "On a supported device, open Settings › Excursion Mode. Choose Duration, then Start Excursion Mode. To end a session early, return here and choose Stop Excursion Mode. On supported devices, use the Offshore control or Shortcut to get to Excursion Mode."
                ),
                textSection(
                    id: "introduction-excursion-mode-3",
                    header: "Configure Nearby Spending Reminders",
                    body: "In Settings › Excursion Mode, open Preferences. Choose which Categories can trigger reminders, whether to include uncategorized places, and how long to wait under Remind After. These preferences apply to this device across workspaces.\n\nFor background reminders, allow location while using the app first, then choose Change to Always Allow when prompted. Allow Once supports reminders while Offshore is open."
                ),
                textSection(
                    id: "introduction-excursion-mode-4",
                    header: "Review Expenses After an Excursion",
                    body: "Open Review Today from Home to check what was recorded during the day. Review dates, cards, and categories on any expense you want to correct."
                ),
                textSection(
                    id: "introduction-excursion-mode-5",
                    header: "If Excursion Reminders Are Missing",
                    body: "Check that the session is still active and review Offshore’s location and notification permissions in Settings. Also check the selected place categories and Remind After delay in Excursion Mode preferences. Excursion Mode is unavailable on Mac."
                )
            ]
        ),

        // MARK: Home

        GeneratedHelpLeafTopic(
            id: "home-review-today",
            destinationID: "home",
            title: "Review Today",
            sections: [
                mediaSection(
                    id: "home-review-today-activity",
                    header: "Review Today’s Spending and Planned Bills",
                    body: "On Home, open Review Today (the clipboard icon). Today’s Activity shows what you recorded for today. Still Planned shows today’s bills without a recorded payment.\n\nIn Spending Breakdown, choose By Category or By Card. Open a card to see its expenses. Open Period Review to check completed savings periods. A count shows how many are waiting for review.",
                    media: [
                        mediaItem(
                            id: "home-review-today-activity-image-1",
                            assetName: "Help/CoreScreens/Home/Review Today/overview",
                            bodyText: "See the expenses recorded today and open Period Review.",
                            fullscreenCaptionText: "See the expenses recorded today and open Period Review."
                        )
                    ]
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "home-system-widgets",
            destinationID: "home",
            title: "Device Widgets and Controls",
            sections: [
                mediaSection(
                    id: "home-system-widgets-desktop",
                    header: "Home Screen and Mac Desktop Widgets",
                    body: "On iPhone or iPad, press and hold an empty spot on your Home Screen, then choose Edit › Add Widget. On Mac, Control-click the desktop background and choose Edit Widgets.\n\nSearch for Offshore to see the widgets and sizes available on your device. Choose one such as Income, Card, Spend Trends, Next Planned Expense, Safe Spend Today, or Forecast Savings.",
                    media: availableMedia(
                        on: [.phone, .pad],
                        item: mediaItem(
                            id: "home-system-widgets-desktop-image-1",
                            assetName: "Help/Introduction/Device Widgets and Controls/widget-gallery",
                            bodyText: "Search for Offshore in your device’s widget gallery.",
                            fullscreenCaptionText: "Search for Offshore in your device’s widget gallery."
                        )
                    )
                ),
                textSection(
                    id: "home-system-widgets-gallery",
                    header: "Lock Screen Widgets",
                    body: "On supported Lock Screens, search for Offshore in the widget gallery. The Lock Screen collection includes Next Planned Expense, Safe Spend Today, Forecast Savings, Category Limit, and Next Income. Category Limit can be configured to show the top-spending category among those with a budget limit."
                ),
                textSection(
                    id: "home-system-widgets-controls",
                    header: "Controls and Excursion Live Activity",
                    body: "On supported iPhone and iPad setups, search for Offshore in the controls gallery to add Add Expense, Add Income, Review Today, or Excursion Mode. Excursion Mode can also display a Live Activity on supported devices. See Help › Introduction › Excursion Mode for setup and location permissions."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "home-overview",
            destinationID: "home",
            title: "Overview",
            sections: [
                mediaSection(
                    id: "home-overview-1",
                    header: "Home Overview",
                    body: "Home shows your income, spending, and savings for the dates you choose. Open a panel for details. For example, open Spend Trends to see which expenses made one week cost more than another.",
                    media: [
                        mediaItem(
                            id: "home-overview-1-image-1",
                            assetName: "Help/CoreScreens/Home/Overview/overview",
                            bodyText: "Check the dates at the top of Home before comparing totals.",
                            fullscreenCaptionText: "Home shows the panels and cards you pinned."
                        )
                    ]
                ),
                textSection(
                    id: "home-overview-quick-date-ranges",
                    header: "Change Dates or See All Time",
                    body: "Open Quick Date Ranges (the calendar icon) on Home and choose a range. Choose All Time to show the full date span of your workspace records. To pick your own start and end dates, open Date Range (the calendar with a clock)."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "home-customization",
            destinationID: "home",
            title: "Customization",
            sections: [
                mediaSection(
                    id: "home-customization-edit-home",
                    header: "Customize Home",
                    body: "On iPhone or iPad, choose Edit on Home to open the editor, then choose Edit again. Pick items under Available Panels or Available Cards to pin them. Drag items under Pinned on Dashboard to reorder them. Choose Done to finish editing, then close the editor.\n\nOn Mac, Edit opens the editor beside Home. You can pin and reorder items right away. Choose Done to close the panel. On iPhone, tile sizes apply in landscape when there’s room. In portrait, tiles stack in one column.",
                    media: [
                        mediaItem(
                            id: "home-customization-edit-home-1",
                            assetName: "Help/CoreScreens/Home/Customization/edit-home-1",
                            bodyText: "Choose Edit on Home to open the dashboard editor.",
                            fullscreenCaptionText: "Open the Home editor."
                        ),
                        mediaItem(
                            id: "home-customization-edit-home-2",
                            assetName: "Help/CoreScreens/Home/Customization/edit-home-2",
                            bodyText: "Drag items in Pinned on Dashboard. On iPhone and iPad, choose Edit in the editor first.",
                            fullscreenCaptionText: "Drag pinned items into your preferred order."
                        ),
                        mediaItem(
                            id: "home-customization-edit-home-3",
                            assetName: "Help/CoreScreens/Home/Customization/edit-home-3",
                            bodyText: "Choose Done, then check the new order on Home.",
                            fullscreenCaptionText: "Finish editing with Done."
                        )
                    ]
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "home-widgets",
            destinationID: "home",
            title: "Home Dashboard Widgets",
            sections: [
                textSection(
                    id: "home-widgets-category-goals",
                    header: "Category Goals",
                    body: "Category Goals compares spending on your selected Home dates with limits from the budget named under the title. The mark on each bar shows its maximum. A bar can pass that mark if you spend more. Each category has its own scale. A category without a maximum has no limit.\n\nChoose a category to change its goals. The editor shows spending for that budget’s dates and cards, so its total can differ from Home. Use the page controls to see more categories."
                ),
                mediaSection(
                    id: "home-widgets-overview",
                    header: "Choose Widgets for Your Dashboard",
                    body: "Use the Home editor to pin the panels you want. Choose a panel to see what it shows and where you can find more details.",
                    media: [
                        mediaItem(
                            id: "home-widgets-income",
                            assetName: "Help/CoreScreens/Home/Widgets/income",
                            displayTitle: "Income",
                            bodyText: "Compare the money you expected with the money you received during the selected dates.",
                            fullscreenCaptionText: "See planned income and actual income side by side."
                        ),
                        mediaItem(
                            id: "home-widgets-savings-outlook",
                            assetName: "Help/CoreScreens/Home/Widgets/savings-outlook",
                            displayTitle: "Savings Outlook",
                            bodyText: "Savings Outlook estimates how much you could save during the selected dates. Open it to see the amounts behind the estimate.",
                            fullscreenCaptionText: "Open Savings Outlook to see how Offshore estimates your savings."
                        ),
                        mediaItem(
                            id: "home-widgets-spend-trends",
                            assetName: "Help/CoreScreens/Home/Widgets/spend-trends",
                            displayTitle: "Spend Trends",
                            bodyText: "See when you spent the most. Open Spend Trends to see which expenses made up that amount.",
                            fullscreenCaptionText: "Open the chart to see the expenses behind a bar."
                        ),
                        mediaItem(
                            id: "home-widgets-category-spotlight",
                            assetName: "Help/CoreScreens/Home/Widgets/category-spotlight",
                            displayTitle: "Category Spotlight",
                            bodyText: "See which categories you spent the most on during the selected dates. Open Category Spotlight for more detail.",
                            fullscreenCaptionText: "See your highest spending categories."
                        ),
                        mediaItem(
                            id: "home-widgets-what-if",
                            assetName: "Help/CoreScreens/Home/Widgets/what-if",
                            displayTitle: "What If",
                            bodyText: "Try a change, such as adding a $50 dinner, and see what it would do to your savings estimate. Your real income and expenses stay the same.",
                            fullscreenCaptionText: "Try a change to see how it affects your savings estimate."
                        )
                    ]
                ),
                textSection(
                    id: "home-widgets-next-planned",
                    header: "Next Planned Expense on Home",
                    body: "Pin Next Planned Expense from the Home editor to see the upcoming planned bill in Home’s selected range. If nothing qualifies, the tile says No planned expenses coming up in this range."
                ),
                textSection(
                    id: "home-widgets-what-if-scenarios",
                    header: "Save, Pin, or Export a What If Scenario",
                    body: "Open What If? on Home. Use the scenario menu to create, duplicate, or rename a scenario. Choose Pin to Home to show it on your dashboard, or Unpin from Home to remove it from the dashboard. Use Export to share the scenario as CSV, PDF, or text. Simulated adjustments stay in the scenario."
                ),
                mediaSection(
                    id: "home-widgets-spend-trends-breakdown",
                    header: "See the Expenses Behind Spend Trends",
                    body: "Open Spend Trends on Home. Choose a card to see spending by category for that card. Choose it again to show all cards. Select a chart bar to see the expenses in that period, then select it again to close the list.\n\nThese totals reflect your share after splits, refunds, and payments from savings. Adjustments do not count. Choose How is this calculated? for the breakdown.",
                    media: [
                        mediaItem(
                            id: "home-widgets-spend-trends-breakdown-image-1",
                            assetName: "Help/CoreScreens/Home/Widgets/spend-trends-detail",
                            bodyText: "Select a bar to see the expenses for those dates.",
                            fullscreenCaptionText: "Select a bar to see the expenses for those dates."
                        )
                    ]
                )
            ]
        ),

        // MARK: Budgets

        GeneratedHelpLeafTopic(
            id: "budgets-overview",
            destinationID: "budgets",
            title: "Overview",
            sections: [
                mediaSection(
                    id: "budgets-overview-overview",
                    header: "Budgets Overview",
                    body: "Open Budgets to see what’s active, coming up, or already past. Open a budget to review what you expected to earn and spend during its dates.",
                    media: [
                        mediaItem(
                            id: "budgets-overview-overview-image-1",
                            assetName: "Help/CoreScreens/Budgets/Overview/overview",
                            bodyText: "Open a budget to see its dates, expenses, and totals.",
                            fullscreenCaptionText: "Choose a budget to open its details."
                        )
                    ]
                ),
                mediaSection(
                    id: "budgets-overview-create-budget",
                    header: "Create a Budget",
                    body: "1. Open Budgets and choose + (Add Budget).\n2. Enter a Name or keep the suggested one. Pick a Start Date and End Date. Both dates count.\n3. Choose the Cards to include. If the list is empty, choose Add Card. Include a card to add expenses from Budget Details.\n4. Pick the Presets for bills you expect. If the list is empty, choose Add Preset. Offshore adds planned bills on their scheduled dates when the dates and cards fit this budget.\n5. Choose Save.",
                    media: [
                        mediaItem(
                            id: "budgets-overview-create-budget-1",
                            assetName: "Help/CoreScreens/Budgets/Overview/create-budget-1",
                            bodyText: "Choose the budget dates and review the suggested name, or enter your own.",
                            fullscreenCaptionText: "Set the name, start date, and end date."
                        ),
                        mediaItem(
                            id: "budgets-overview-create-budget-2",
                            assetName: "Help/CoreScreens/Budgets/Overview/create-budget-2",
                            bodyText: "Choose the cards and recurring bills to include.",
                            fullscreenCaptionText: "Review the selected cards and presets before saving."
                        )
                    ]
                ),
                mediaSection(
                    id: "budgets-overview-repeat",
                    header: "Create Recurring Budgets",
                    body: "In Add Budget, open Repeat. Choose how often the budget repeats and set the Number of budgets, including the first. Choose Preview to check the dates. Each new budget starts with the same cards, presets, and goals. You can edit them one at a time.",
                    media: [
                        mediaItem(
                            id: "budgets-overview-repeat-image-1",
                            assetName: "Help/CoreScreens/Budgets/Overview/repeat-preview",
                            bodyText: "Check the start and end dates for each budget before creating them.",
                            fullscreenCaptionText: "Check the start and end dates for each budget before creating them."
                        )
                    ]
                ),
                textSection(
                    id: "budgets-overview-list-gallery",
                    header: "Switch Between List and Gallery",
                    body: "Use the view menu in the toolbar to choose List or Gallery. Offshore remembers your choice separately on each screen. You can also switch views in Cards, Reconciliations, Manage Categories, and Manage Presets."
                ),
                textSection(
                    id: "budgets-overview-copy-setup",
                    header: "Copy Budget Setup",
                    body: "Open a saved budget for editing and choose Copy Budget Setup. Use it to make new budgets with the same cards, presets, and goals. Save or discard any changes to the original budget before copying."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "budgets-budget-details",
            destinationID: "budgets",
            title: "Budget Details",
            sections: [
                mediaSection(
                    id: "budgets-details-add-expense",
                    header: "Add Expense",
                    body: "Choose Add Expense for a new transaction. For a bill already listed in Planned Expenses, open that bill and record what you paid.\n\nChoose Debit for a purchase, Credit for a refund, or Adjustment to add a positive correction to the card. Choose Split when someone owes you part of the purchase, Offset to lower a reconciliation balance, or Pay From Savings to cover part of the cost with money left over from earlier periods. Use one of these actions per expense.",
                    media: [
                        mediaItem(
                            id: "budgets-details-add-expense-1",
                            assetName: "Help/CoreScreens/Budgets/Budget Details/add-expense-1",
                            bodyText: "Choose Debit for a purchase, Credit for a refund, or Adjustment for a correction.",
                            fullscreenCaptionText: "Choose Debit, Credit, or Adjustment in the Add Expense form."
                        ),
                        mediaItem(
                            id: "budgets-details-add-expense-2",
                            assetName: "Help/CoreScreens/Budgets/Budget Details/add-expense-2",
                            bodyText: "Enter a description and amount, then choose the date and card. Category is optional.",
                            fullscreenCaptionText: "Check the details before saving the expense."
                        )
                    ]
                ),
                mediaSection(
                    id: "budgets-details-filter-expenses",
                    header: "Filter Expenses",
                    body: "Use Categories, the expense type picker, or Search to narrow the list. Use Sort to change the order. These tools look for expenses within this budget’s dates and cards.",
                    media: [
                        mediaItem(
                            id: "budgets-details-filter-expenses-1",
                            assetName: "Help/CoreScreens/Budgets/Budget Details/filter-expenses",
                            bodyText: "Choose a category or expense type, or search by name, card, date, or amount.",
                            fullscreenCaptionText: "Filter or search for expenses in this budget."
                        )
                    ]
                ),
                mediaSection(
                    id: "budgets-details-spending-limits",
                    header: "Category Goals",
                    body: "In Budget Actions (…) › Category Goals, set a minimum you want to reach or a maximum you want to stay within. You can use either amount or both. You can still record an expense after reaching a goal.",
                    media: [
                        mediaItem(
                            id: "budgets-details-spending-limits-1",
                            assetName: "Help/CoreScreens/Budgets/Budget Details/spending-limits",
                            bodyText: "Open Category Goals from Budget Actions to set a minimum or maximum.",
                            fullscreenCaptionText: "Choose a goal for the category, then save."
                        )
                    ]
                ),
                textSection(
                    id: "budgets-details-delete-budget",
                    header: "Delete a Budget or Change Its Links",
                    body: "Deleting a budget can also delete planned bills it added. Saving changes to the budget’s dates, cards, or presets can remove those bills, even if you recorded a payment.\n\nOpen Budget Actions › Delete Budget. If Offshore offers Keep All Expenses, choose it to delete just the budget. Delete Budget-Planned Expenses deletes bills the budget added that have no recorded payment. If any of its bills have recorded payments, use Review Recorded Expenses to choose which of those bills to delete.\n\nTurning off a preset in Manage Presets removes the bills it added to this budget. When removing a linked card in Manage Cards, choose Keep All Expenses if offered to keep its expense history."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "budgets-category-goals",
            destinationID: "budgets",
            title: "Category Goals",
            sections: [
                textSection(
                    id: "budgets-category-goals-savings",
                    header: "Savings at Goal Maximums",
                    body: "Savings at Goal Maximums estimates what you could save if you spend up to every category maximum. For example, if your groceries goal is $200 and you’ve spent $150, the estimate sets aside $50 more. It also counts money already spent above a goal.\n\nThe estimate uses planned income and this budget’s full dates and cards. It includes refunds, splits, and payments from savings in the same way as other budget totals. Future-expense settings still apply. A category with no maximum has no extra money set aside. This estimate appears when you set at least one maximum, even $0. Manual savings adjustments are excluded."
                ),
                textSection(
                    id: "budgets-category-goals-editing",
                    header: "Set Minimum and Maximum Goals",
                    body: "In Budget Details, choose Budget Actions (…) › Category Goals. Set a minimum as an amount to reach or a maximum as an amount to stay within. For example, you can give Groceries a $100 maximum in one week and a $400 maximum in a monthly budget. Leave either amount blank if you don’t need it."
                ),
                textSection(
                    id: "budgets-category-goals-creation",
                    header: "Goals During Budget Creation",
                    body: "Open Category Goals while creating a budget. Set only the goals you want. Save the budget to keep the goals and the cards and presets you selected."
                ),
                textSection(
                    id: "budgets-category-goals-auto-configure",
                    header: "Auto-Configure Goals",
                    body: "Turn on Auto-Configure in the budget’s Category Goals. Offshore can suggest minimums from your recurring bills or past spending and maximums from average spending in similar past budgets. Open a category to see the budgets behind its suggestion. You can edit each amount. When you turn Auto-Configure off, Offshore puts back the amounts it changed and keeps your edits.\n\nIn Settings › Manage Categories › Auto-Configure Goals, choose how many past budgets to check and how much Extra Cushion to add. The defaults are 3 past budgets and no extra cushion. Suggestions use completed budgets of similar length and skip overlapping dates. With no past spending to use, Offshore leaves the maximum blank. Defaults are included in workspace backups and sync with the workspace in iCloud."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "budgets-calculations",
            destinationID: "budgets",
            title: "Calculations",
            sections: [
                mediaSection(
                    id: "budgets-calculations-overview",
                    header: "Calculations Overview",
                    body: "Open Expense Display from the eye button. Hide Future settings control which expenses appear in the list. Exclude from Totals settings control which expenses count in the math. There are separate settings for planned and variable expenses. Set your defaults in Settings › General › Expense Display.",
                    media: [
                        mediaItem(
                            id: "budgets-calculations-overview-image-1",
                            assetName: "Help/CoreScreens/Budgets/Calculations/overview",
                            bodyText: "Open Expense Display to check the list and calculation controls for each expense type.",
                            fullscreenCaptionText: "Check both the Hide and Exclude from Totals settings."
                        )
                    ]
                ),
                mediaSection(
                    id: "budgets-calculations-details",
                    header: "How Is This Calculated?",
                    body: "In the budget’s Overview, choose How is this calculated? to see what added up to a total. Check the dates, cards, and Expense Display settings if a total looks off. A refund, a split, a payment from savings, or a newly recorded bill payment can change what counts.",
                    media: [
                        mediaItem(
                            id: "budgets-calculations-details-image-1",
                            assetName: "Help/CoreScreens/Budgets/Calculations/calculations",
                            bodyText: "See which amounts Offshore used for the budget’s totals.",
                            fullscreenCaptionText: "Open How is this calculated? to see the breakdown."
                        )
                    ]
                )
            ]
        ),

        // MARK: Income

        GeneratedHelpLeafTopic(
            id: "income-overview",
            destinationID: "income",
            title: "Overview",
            sections: [
                mediaSection(
                    id: "income-overview-1",
                    header: "Income Overview",
                    body: "Choose a date on the Income calendar to see the money you expected and the money you received that day. Check the weekly totals to see how much came in over the week.",
                    media: [
                        mediaItem(
                            id: "income-overview-1-image-1",
                            assetName: "Help/CoreScreens/Income/Overview/overview",
                            bodyText: "Pick a day on the calendar to see its Planned and Actual Income.",
                            fullscreenCaptionText: "Select a day to see its income."
                        )
                    ]
                ),
                mediaSection(
                    id: "income-overview-import-income",
                    header: "Import Income",
                    body: "In Income, choose + › Import Income and choose a source. Check the income rows you want to save and use the pencil to make corrections. Review Selected for Import and any skipped rows before choosing Import. Imported income is saved as Actual. For the full walkthrough, see Help › Introduction › Import.",
                    media: [
                        mediaItem(
                            id: "income-overview-import-income-image-1",
                            assetName: "Help/CoreScreens/Income/Overview/import-income",
                            bodyText: "Check the income rows to import and review any skipped rows.",
                            fullscreenCaptionText: "Review selected income and skipped rows."
                        )
                    ]
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "income-planned-vs-actual",
            destinationID: "income",
            title: "Planned vs Actual",
            sections: [
                mediaSection(
                    id: "income-planned-vs-actual-1",
                    header: "Planned vs Actual Income",
                    body: "Planned income is what you expect to get, and actual income is what you received. For example, you might plan on $1,000 for payday and receive $980. Record them as two entries to compare your plan with what happened.",
                    media: [
                        mediaItem(
                            id: "income-planned-vs-actual-1-image-1",
                            assetName: "Help/CoreScreens/Income/Planned vs Actual/planned-vs-actual",
                            bodyText: "Choose a schedule under Repeat to add a regular paycheck.",
                            fullscreenCaptionText: "Set the pay schedule and an end date."
                        )
                    ]
                ),
                textSection(
                    id: "income-add-planned-or-actual",
                    header: "Add Planned or Actual Income",
                    body: "1. In Income, choose a day, then choose + › Add Income.\n2. Set Type to Planned for money you expect or keep Actual for money you received.\n3. Enter Source, Amount, and Date. Choose a card if you want to link the income to it.\n4. Choose Save."
                ),
                textSection(
                    id: "income-assign-card",
                    header: "Assign Income to a Card",
                    body: "In Add Income or Edit Income, use Card to choose a card in the current workspace. Choose None to clear the assignment. A planned entry keeps its card when you change its Type to Actual.\n\nFor repeating income, open the individual entry after creating the series, choose its card, and save with Just This Income."
                ),
                textSection(
                    id: "income-repeat",
                    header: "Set Up or Edit Recurring Income",
                    body: "To add a regular paycheck, choose a schedule in Repeat, set an End Date, and choose Save.\n\nTo change one payment, choose Just This Income. To change that payment and later ones, choose This and Future. To change the whole schedule while keeping any payments you edited individually, choose All in Series."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "income-calculations",
            destinationID: "income",
            title: "Calculations",
            sections: [
                textSection(
                    id: "income-calculations-1",
                    header: "Income Calculation Notes",
                    body: "Offshore uses planned income for estimates and actual income for received totals. If a number looks off, check the dates, check each entry’s Type, and look for repeated entries."
                )
            ]
        ),

        // MARK: Accounts

        GeneratedHelpLeafTopic(
            id: "accounts-overview",
            destinationID: "accounts",
            title: "Overview",
            sections: [
                mediaSection(
                    id: "accounts-overview-1",
                    header: "Accounts Overview",
                    body: "Open Accounts to see Cards, Reconciliations, and Offshore Savings. Cards shows what you spent, Reconciliations shows what you and others owe, and Offshore Savings shows money left from past budgeting periods. On iPad and Mac, you can open each one directly from the sidebar.",
                    media: [
                        mediaItem(
                            id: "accounts-overview-1-image-1",
                            assetName: "Help/CoreScreens/Accounts/Overview/overview",
                            bodyText: "Choose Cards, Reconciliations, or Offshore Savings from Accounts.",
                            fullscreenCaptionText: "Choose a section in Accounts."
                        )
                    ]
                ),
                textSection(
                    id: "accounts-overview-add-card",
                    header: "Add a Card",
                    body: "Open Accounts › Cards, then choose + (Add Card). Enter a name such as Credit Card, Checking, or Cash and choose Save. You can choose a Theme and Effect to tell your cards apart. In Cards, use View to switch between List and Gallery. Your choice is saved for Cards."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "accounts-card-details",
            destinationID: "accounts",
            title: "Card Details",
            sections: [
                mediaSection(
                    id: "accounts-card-details-overview",
                    header: "Card Detail Overview",
                    body: "Open Accounts › Cards, then choose a card to see its expenses and totals. Check the selected dates before comparing the list with your statement. Use Quick Date Ranges › All Time to see the full history. Linked income, when available, is listed separately from spending.",
                    media: [
                        mediaItem(
                            id: "accounts-card-details-overview-image-1",
                            assetName: "Help/CoreScreens/Accounts/Card Details/overview",
                            bodyText: "Use the date range and expense type to choose which expenses you see on this card.",
                            fullscreenCaptionText: "Review expenses for the selected card."
                        )
                    ]
                ),
                textSection(
                    id: "accounts-card-details-income-received",
                    header: "Income Received",
                    body: "Income Received shows actual income assigned to this card within the selected date range. It stays separate from Total Spent. Choose a deposit to open Edit Income."
                ),
                mediaSection(
                    id: "accounts-card-details-add-expense",
                    header: "Add Expense",
                    body: "1. Open Accounts › Cards and choose the card you used.\n2. Choose + › Add Expense. Enter a description, the amount, and the date. Choose a category if you like.\n3. Choose Save. For a bill you already planned, open that bill and enter what you paid.",
                    media: [
                        mediaItem(
                            id: "accounts-card-details-add-expense-image-1",
                            assetName: "Help/CoreScreens/Accounts/Card Details/add-expense",
                            bodyText: "Check the amount, date, and card before saving.",
                            fullscreenCaptionText: "Enter the expense on the card you used."
                        )
                    ]
                ),
                mediaSection(
                    id: "accounts-card-details-filter-expenses",
                    header: "Filter Expenses",
                    body: "Choose a date range and use Categories or the expense type picker to narrow the list. Search for words in the name or category, or search by date. Clear your search and select all categories to broaden the list again.",
                    media: [
                        mediaItem(
                            id: "accounts-card-details-filter-expenses-image-1",
                            assetName: "Help/CoreScreens/Accounts/Card Details/filter-expenses",
                            bodyText: "Choose a category or expense type to show only the expenses you need.",
                            fullscreenCaptionText: "Filter this card’s expense list."
                        )
                    ]
                ),
                mediaSection(
                    id: "accounts-card-details-import-expenses",
                    header: "Import Expenses",
                    body: "Open a card and choose + › Import Expenses. Use Choose Source to select a file or photo. Verify the card and check the rows you want to import. Use the pencil to edit a transaction, then choose Done. Check Selected for Import before choosing Import. For the full walkthrough, see Help › Introduction › Import.",
                    media: [
                        mediaItem(
                            id: "accounts-card-details-import-expenses-image-1",
                            assetName: "Help/CoreScreens/Accounts/Card Details/import-expenses",
                            bodyText: "Choose which expense rows to include, then use the pencil to make changes.",
                            fullscreenCaptionText: "Review checked rows before importing expenses."
                        )
                    ]
                ),
                textSection(
                    id: "accounts-card-details-delete",
                    header: "Delete a Card",
                    body: "To delete a card, open Card Actions › Delete Card. This deletes its planned and variable expenses and removes the card from budgets. Its income stays in the workspace with the card assignment cleared.\n\nTo remove the card from one budget, open that budget’s Manage Cards screen and review the choices for its existing expenses."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "accounts-transaction-types",
            destinationID: "accounts",
            title: "Purchases, Refunds, and Adjustments",
            sections: [
                textSection(
                    id: "accounts-transaction-types-debit",
                    header: "Debit: Purchases and Charges",
                    body: "Choose Debit for a purchase on any card, including a credit card. A $40 purchase adds $40 to card history and to Total Spent. Splitting the purchase or using Pay From Savings can reduce how much of it counts in your budget."
                ),
                textSection(
                    id: "accounts-transaction-types-credit",
                    header: "Record a Refund or Credit",
                    body: "1. Open Accounts › Cards and choose the card that received the refund.\n2. Choose + › Add Expense and set Transaction Type to Credit.\n3. Enter a description, the amount as a positive number, and the date of the refund. Choose Save.\n\nAfter a $40 purchase and a $10 refund, the net amount in card history is $30. Total Spent still shows the $40 purchase. If the refund arrives in a later budget period, it can reduce spending for a budget that includes the refund’s date and card."
                ),
                textSection(
                    id: "accounts-transaction-types-adjustment",
                    header: "Adjustment: Positive Ledger Corrections",
                    body: "Choose Adjustment to add a correction to card history without counting it as a purchase. A $5 adjustment adds $5 to the card’s net activity and leaves spending and savings calculations as they were. For a refund, choose Credit."
                ),
                textSection(
                    id: "accounts-transaction-types-totals",
                    header: "Why Totals Can Differ",
                    body: "Total Spent counts purchases in Variable, planned bills in Planned, or both in the combined view. A bill uses the estimate until you enter what you paid. Card history also keeps credits and adjustments.\n\nFor budget calculations, credits reduce spending. Splits and Pay From Savings can reduce the share that counts, and adjustments count as $0. Check the dates, filters, and future expense settings when comparing totals."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "accounts-calculations",
            destinationID: "accounts",
            title: "Calculations",
            sections: [
                mediaSection(
                    id: "accounts-calculations-1",
                    header: "Check a Card Total",
                    body: "In Card Details, choose How is this calculated? to see what goes into Total Spent. If the number looks off, check the dates, categories, and selected expense type. A $40 purchase counts as $40 in Total Spent even if you record a refund on the card.",
                    media: [
                        mediaItem(
                            id: "accounts-calculations-1-image-1",
                            assetName: "Help/CoreScreens/Accounts/Calculations/calculations",
                            bodyText: "The calculation shows which expenses count toward this card’s Total Spent.",
                            fullscreenCaptionText: "See what goes into Total Spent."
                        )
                    ]
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "accounts-reconciliations",
            destinationID: "accounts",
            title: "Reconciliations",
            sections: [
                textSection(
                    id: "accounts-reconciliations-actions",
                    header: "Split and Offset",
                    body: "Use Split when another person owes you part of an expense. If you paid $100 and split off $40, your card history still shows $100, the reconciliation balance goes up by $40, and $60 counts toward your budget.\n\nUse Offset to subtract an amount from the shared balance. A $40 offset lowers that balance by $40 and leaves the expense’s budget amount as it was.\n\nUse Pay From Savings to cover a purchase with money left from past periods. An expense can use either a reconciliation action or Pay From Savings. Credits still count as refunds, and adjustments still count as $0 in the budget."
                ),
                mediaSection(
                    id: "accounts-reconciliations-overview",
                    header: "Reconciliations Overview",
                    body: "Use Reconciliations to keep track of who owes what. For example, create one for a roommate, then record their share of a bill and any money they pay you back. Choose List or Gallery from View. Reconciliations remembers your choice separately from Cards.",
                    media: [
                        mediaItem(
                            id: "accounts-reconciliations-overview-image-1",
                            assetName: "Help/CoreScreens/Accounts/Reconciliations/overview",
                            bodyText: "Choose a reconciliation to see shared charges and repayments.",
                            fullscreenCaptionText: "Open a shared balance in Reconciliations."
                        )
                    ]
                ),
                mediaSection(
                    id: "accounts-reconciliations-detail-view",
                    header: "Why Reconciliation Totals Differ",
                    body: "Account Balance shows what is owed after all charges and settlements, across all dates. A positive number means they owe you. A negative number means you owe them.\n\nActivity adds up charges that match the dates, categories, and search you chose. Settlements can appear in the list, while the Activity total counts charges only.\n\nChoose How is this calculated? › Selected Dates to see the Opening Balance before the first day and the Closing Balance after the last day. Closing Balance includes all charges and settlements during those dates. The smaller amount under an entry is the balance right after that entry.",
                    media: [
                        mediaItem(
                            id: "accounts-reconciliations-detail-view-image-1",
                            assetName: "Help/CoreScreens/Accounts/Reconciliations/detail-view",
                            bodyText: "Check the account balance at the top and the balance after each entry in the list.",
                            fullscreenCaptionText: "Review the balance and activity for one reconciliation."
                        )
                    ]
                ),
                mediaSection(
                    id: "accounts-reconciliations-add-settlement",
                    header: "Add a Settlement",
                    body: "Open the reconciliation and choose Add Settlement. Enter a positive Amount. Under Direction, They Owe Me adds to the balance and I Owe Them subtracts from it. If someone owes you $60 and pays back $20, choose I Owe Them to subtract $20. The remaining balance is $40.",
                    media: [
                        mediaItem(
                            id: "accounts-reconciliations-add-settlement-1",
                            assetName: "Help/CoreScreens/Accounts/Reconciliations/add-settlement-1",
                            bodyText: "Under Direction, choose whether the amount adds to or subtracts from the balance.",
                            fullscreenCaptionText: "They Owe Me adds to the balance. I Owe Them subtracts from it."
                        ),
                        mediaItem(
                            id: "accounts-reconciliations-add-settlement-2",
                            assetName: "Help/CoreScreens/Accounts/Reconciliations/add-settlement-2",
                            bodyText: "Enter the amount, check the direction, and save. The new balance appears in the activity list.",
                            fullscreenCaptionText: "Check the amount and direction before saving."
                        )
                    ]
                ),
                textSection(
                    id: "accounts-reconciliations-archive",
                    header: "Archive a Reconciliation",
                    body: "To hide a reconciliation from new splits and offsets, open Accounts › Reconciliations and choose Archive from its actions. Its past charges and settlements stay in history. Delete is available for accounts with no charges or settlements."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "accounts-savings-account",
            destinationID: "accounts",
            title: "Offshore Savings",
            sections: [
                textSection(
                    id: "accounts-savings-account-calculations",
                    header: "Outlook Versus Available Balance",
                    body: "Projected Savings starts with planned income and subtracts planned bills at their estimated amounts, after splits. Max Savings starts with planned income and subtracts the part of those bills that counts in the budget, using what you paid when recorded. Both focus on planned bills.\n\nActual Savings starts with income you received in the selected dates. It subtracts the part of planned bills and other expenses that counts in the budget, then includes manual savings adjustments. An unpaid planned bill still counts at its estimate.\n\nRunning Total in Offshore Savings shows the amount available across all dates. Choose How is this calculated? to see what goes into the number on your screen."
                ),
                mediaSection(
                    id: "accounts-savings-account-overview",
                    header: "Money Available for Future Expenses",
                    body: "Offshore Savings tracks money available from completed default budgeting periods. Running Total covers all dates. Current Period shows activity for the dates you selected.\n\nOffshore uses Default Budgeting Period to decide when to close a period. Ending a custom budget does not add another entry.\n\nUse Pay From Savings to cover part of an expense or Set Aside as Savings to record money you’ve put away. Both reduce what’s available to spend. Offshore records the change. Your bank moves the money.",
                    media: [
                        mediaItem(
                            id: "accounts-savings-account-overview-image-1",
                            assetName: "Help/CoreScreens/Accounts/Savings Account/overview",
                            bodyText: "Running Total shows the amount available across all dates. Current Period shows entries for the dates you chose.",
                            fullscreenCaptionText: "See what is available in Offshore Savings."
                        )
                    ]
                ),
                mediaSection(
                    id: "accounts-savings-account-period-review",
                    header: "Review Before Posting",
                    body: "Open Period Review in Offshore Savings to check a completed period before its closing amount goes into Savings. You can also get there from Review Today. You’ll see the budgets that overlap those dates, income, expenses, and how the closing amount would change what is available.\n\n1. Open an income or expense to fix its details. Swipe, or press and hold, to see more actions. A planned bill uses the estimate until you enter what you paid.\n2. To change the closing amount, turn on Use a Different Amount. You can enter zero or a negative amount and add an optional note.\n3. Turn on Update Savings and choose Save. This posts the closing amount and keeps your transactions and existing manual adjustments.\n\nIf entries change later, the period appears under Needs Review. The posted amount stays in Savings until you confirm again. Use Posted History to check an older period.\n\nReview Before Posting Savings starts on and is saved with your workspace in Settings › General. Turning it off posts future closes automatically. Pending periods still need review, and closes you corrected keep the amount you entered.",
                    media: [
                        mediaItem(
                            id: "accounts-savings-account-period-review-image-1",
                            assetName: "Help/CoreScreens/Accounts/Savings Account/period-review",
                            bodyText: "See how much Offshore calculated for a completed period.",
                            fullscreenCaptionText: "See how much Offshore calculated for a completed period."
                        )
                    ]
                ),
                textSection(
                    id: "accounts-savings-account-set-aside",
                    header: "Set Aside as Savings",
                    body: "To record money you’ve put away, open Accounts › Offshore Savings, add a savings entry, enter the amount, and turn on Set Aside as Savings. Offshore records what you moved so that money is no longer available for expenses.\n\nIf you have $500 available and use $40 toward a $100 purchase, $460 remains. The purchase counts as $60 in the budget and $100 in card history. Set aside another $200 and $260 remains. Setting money aside changes Running Total and leaves Actual Savings as it was."
                )
            ]
        ),

        // MARK: Settings

        GeneratedHelpLeafTopic(
            id: "settings-overview",
            destinationID: "settings",
            title: "Overview",
            sections: [
                mediaSection(
                    id: "settings-overview-1",
                    header: "Settings Overview",
                    body: "Open Settings to change how Offshore works. Use General for the default budget dates and expense display, Privacy for permissions and app lock, Notifications for reminders, and iCloud for syncing.\n\nUse Manage Categories and Manage Presets to organize the selected workspace. Use the workspace menu to switch workspaces or open Manage Workspaces.",
                    media: [
                        mediaItem(
                            id: "settings-overview-1-image-1",
                            assetName: "Help/CoreScreens/Settings/Overview/overview",
                            bodyText: "Choose the section for the setting you want to change.",
                            fullscreenCaptionText: "Open Settings to change your preferences."
                        )
                    ]
                ),
                textSection(
                    id: "settings-overview-list-gallery",
                    header: "Switch Between List and Gallery",
                    body: "Open the View menu and choose List for rows or Gallery for tiles. This works in Budgets, Cards, Reconciliations, Categories, and Presets. Offshore remembers your choice for each screen."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "settings-general",
            destinationID: "settings",
            title: "General",
            sections: [
                mediaSection(
                    id: "settings-general-1",
                    header: "General",
                    body: "In Settings › General, choose what shows in expense lists, what counts in totals, and which dates Offshore uses by default. Open Maintenance to repeat setup or reset tips.",
                    media: [
                        mediaItem(
                            id: "settings-general-1-image-1",
                            assetName: "Help/CoreScreens/Settings/General/overview",
                            bodyText: "Open Expense Display to choose how future expenses appear and whether they count in totals.",
                            fullscreenCaptionText: "Find Expense Display and Default Budgeting Period in General."
                        )
                    ]
                ),
                textSection(
                    id: "settings-general-expense-display",
                    header: "Expense Display and Future Expense Totals",
                    body: "In Settings › General › Expense Display, use the Hide Future switches to control whether expenses dated after today appear in lists. The separate Exclude from Totals switches affect totals and savings calculations. Planned and variable expenses each have their own pair of switches."
                ),
                textSection(
                    id: "settings-general-maintenance",
                    header: "Reset Tips, Repeat Onboarding, or Erase Content",
                    body: "Open Settings › General › Maintenance. Choose Reset Tips & Hints to let tips appear again, or Repeat Onboarding to go through setup and keep your data.\n\nReset & Erase Content deletes the data stored on this device. Export any workspace you want to keep first. If iCloud is on, switch to On Device and relaunch Offshore to find the erase option."
                ),
                textSection(
                    id: "settings-general-uncategorized-review",
                    header: "Review Uncategorized Expenses on App Open",
                    body: "In Settings › General › Behavior, enable Review Uncategorized Expenses on App Open. Offshore offers to review uncategorized expenses in the selected workspace when you open or return to the app. Assign categories as needed, or choose Skip to defer the review."
                ),
                textSection(
                    id: "settings-general-default-budgeting-period",
                    header: "Choose a Default Budgeting Period",
                    body: "Open Settings › General. Under Budgets, choose Default Budgeting Period. If you choose Weekly, set how many weeks to group together, from 1 to 52. For example, choose Every 2 weeks for a two-week period.\n\nThis sets the starting dates for Home, account views, widgets, and new budgets. It also sets when savings periods end. You can still choose different dates for any budget."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "settings-privacy",
            destinationID: "settings",
            title: "Privacy",
            sections: [
                mediaSection(
                    id: "settings-privacy-1",
                    header: "Privacy",
                    body: "Use Settings › Privacy to see which permissions Offshore has. On iPhone and iPad, use Open App Settings to manage system permissions. On Mac, the system photo picker can select an image without full library access. Use Open Photos Settings when it appears for denied or restricted access. The core budgeting features work offline.",
                    media: [
                        mediaItem(
                            id: "settings-privacy-1-image-1",
                            assetName: "Help/CoreScreens/Settings/Privacy/overview",
                            bodyText: "Review Offshore’s permission status and use the available settings action for your device.",
                            fullscreenCaptionText: "Review privacy permissions and app lock in Settings."
                        )
                    ]
                ),
                textSection(
                    id: "settings-privacy-app-lock",
                    header: "Lock Offshore with Face ID or Touch ID",
                    body: "Open Settings › Privacy. Under Security, turn on Use Face ID or Use Touch ID when it is available on your device. Use your device settings to set up biometrics first if needed."
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "settings-notifications",
            destinationID: "settings",
            title: "Notifications",
            sections: [
                mediaSection(
                    id: "settings-notifications-1",
                    header: "Set Up Scheduled Reminders",
                    body: "Open Settings › Notifications and choose at least one reminder. Set the shared Time, then turn on Send Scheduled Reminders. If notifications are blocked, use Open Settings to allow them for Offshore. Excursion Mode reminders are controlled separately.",
                    media: [
                        mediaItem(
                            id: "settings-notifications-1-image-1",
                            assetName: "Help/CoreScreens/Settings/Notifications/overview",
                            bodyText: "Choose a time and turn on the scheduled reminders you want. Excursion Mode has its own reminder settings.",
                            fullscreenCaptionText: "Set the shared reminder time and choose individual reminders."
                        )
                    ]
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "settings-icloud",
            destinationID: "settings",
            title: "iCloud",
            sections: [
                mediaSection(
                    id: "settings-icloud-1",
                    header: "Switch Between iCloud and On Device",
                    body: "In Settings › iCloud, use Use iCloud to Sync Data, then quit and relaunch Offshore. iCloud and On Device use separate data stores. Switching to iCloud opens your iCloud data and leaves the on-device data available when you switch back. To move a workspace between the two stores, export it first, switch and relaunch, then import the archive.\n\nThe status shows whether syncing is enabled and whether iCloud is available. To confirm a particular change has arrived, check the record on the other device. Once iCloud is active, Sync Options separately controls Home Layout and What-if Scenarios.",
                    media: [
                        mediaItem(
                            id: "settings-icloud-1-image-1",
                            assetName: "Help/CoreScreens/Settings/iCloud/overview",
                            bodyText: "Use this screen to check the active storage mode and change the optional Home Layout and What-if Scenarios sync settings.",
                            fullscreenCaptionText: "Relaunch Offshore after changing the data source."
                        )
                    ]
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "settings-quick-actions",
            destinationID: "settings",
            title: "Quick Actions",
            sections: quickActionsGuideSections(prefix: "settings-quick-actions", isSettingsVariant: true)
        ),
        GeneratedHelpLeafTopic(
            id: "settings-categories",
            destinationID: "settings",
            title: "Categories",
            sections: [
                mediaSection(
                    id: "settings-categories-overview",
                    header: "Categories Overview",
                    body: "Categories group similar expenses. For example, assign a supermarket purchase to Groceries to see it alongside other grocery expenses. Categories belong to the workspace you are using.",
                    media: [
                        mediaItem(
                            id: "settings-categories-overview-image-1",
                            assetName: "Help/CoreScreens/Settings/Categories/overview",
                            bodyText: "Open a category to see its expenses, or use View to switch between List and Gallery.",
                            fullscreenCaptionText: "Open Manage Categories to see the categories in this workspace."
                        )
                    ]
                ),
                mediaSection(
                    id: "settings-categories-add-category",
                    header: "Add Category",
                    body: "In Settings › Manage Categories, choose + (Add Category). Enter a name, choose a color, and save. You can now choose that category when you add or edit an expense.",
                    media: [
                        mediaItem(
                            id: "settings-categories-add-category-image-1",
                            assetName: "Help/CoreScreens/Settings/Categories/add-category",
                            bodyText: "Give the category a name and color you will recognize.",
                            fullscreenCaptionText: "Name your category and pick a color."
                        )
                    ]
                ),
                textSection(
                    id: "settings-categories-archive",
                    header: "Archive or Unarchive a Category",
                    body: "In Settings › Manage Categories, use a category’s actions and choose Archive. Existing expenses keep their category. To use the category again, open the Archived section and choose Unarchive."
                ),
                mediaSection(
                    id: "settings-categories-detail",
                    header: "See Spending in a Category",
                    body: "In Settings › Manage Categories, open a category. Change the dates, search for an expense, or choose Planned, Variable, or the combined view. Open an expense to edit it.\n\nTotal Spent counts planned expenses and purchases in the selected view. If you buy $40 of groceries and get a $10 refund, the refund stays in the list and the purchase still contributes $40 to Total Spent. Choose How is this calculated? to see the breakdown.",
                    media: [
                        mediaItem(
                            id: "settings-categories-detail-image-1",
                            assetName: "Help/CoreScreens/Settings/Categories/detail-view",
                            bodyText: "See spending for this category across your cards.",
                            fullscreenCaptionText: "See spending for this category across your cards."
                        )
                    ]
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "settings-presets",
            destinationID: "settings",
            title: "Presets",
            sections: [
                mediaSection(
                    id: "settings-presets-overview",
                    header: "Presets Overview",
                    body: "A preset is a schedule you can reuse for a bill, such as rent or a subscription. Add a preset to a budget to create planned expenses for the dates that fall inside it. The budget must include the preset’s card.",
                    media: [
                        mediaItem(
                            id: "settings-presets-overview-image-1",
                            assetName: "Help/CoreScreens/Settings/Presets/overview",
                            bodyText: "Open a preset to see its schedule, planned expenses, and linked budgets.",
                            fullscreenCaptionText: "Open Manage Presets to see your recurring bill templates."
                        )
                    ]
                ),
                mediaSection(
                    id: "settings-presets-add-preset",
                    header: "Add Preset",
                    body: "Open Settings › Manage Presets and choose + (Add Preset). Pick a Card, enter the name and planned amount, and set the Schedule. Category is optional. After saving, select eligible budgets in Preset Saved and choose Add to Budget or Add to Budgets. Choose Not Now to apply the preset later. If no budget is eligible, choose Done. An eligible budget links the default card and includes a scheduled occurrence.",
                    media: [
                        mediaItem(
                            id: "settings-presets-add-preset-1",
                            assetName: "Help/CoreScreens/Settings/Presets/add-preset-1",
                            bodyText: "Choose the default card, add a name and amount, and optionally pick a category.",
                            fullscreenCaptionText: "Choose the card and enter the preset details."
                        ),
                        mediaItem(
                            id: "settings-presets-add-preset-2",
                            assetName: "Help/CoreScreens/Settings/Presets/add-preset-2",
                            bodyText: "Review Schedule and save. Apply the preset to eligible budgets now or attach it to a budget later.",
                            fullscreenCaptionText: "Set the schedule before saving the preset."
                        )
                    ]
                ),
                textSection(
                    id: "settings-presets-apply-or-archive",
                    header: "Apply or Archive a Preset",
                    body: "Apply a preset when you save it or from a budget’s Manage Presets screen. Offshore generates planned expenses for occurrences inside that budget’s dates when its default card is linked. Archive a preset in Manage Presets to keep it out of new selections while retaining generated history. Unlinking it from a budget has a separate effect: it removes that budget’s generated rows for the preset, including any with recorded actual amounts."
                ),
                mediaSection(
                    id: "settings-presets-detail",
                    header: "See a Preset’s Bill History",
                    body: "In Settings › Manage Presets, open a preset. Use Planned vs. Effective to compare the amounts you planned with the amounts you recorded. After a bill date passes, Offshore uses its planned amount until you record what you paid. An unpaid entry dated today or later stays pending until you record it or the date passes.\n\nOpen a bill in Occurrence History to edit it. Expand Linked Budgets to see the budgets that use this preset.",
                    media: [
                        mediaItem(
                            id: "settings-presets-detail-image-1",
                            assetName: "Help/CoreScreens/Settings/Presets/detail-view",
                            bodyText: "Compare the estimated amounts with what each bill counts for.",
                            fullscreenCaptionText: "Compare the estimated amounts with what each bill counts for."
                        )
                    ]
                )
            ]
        ),
        GeneratedHelpLeafTopic(
            id: "settings-workspaces",
            destinationID: "settings",
            title: "Workspaces",
            sections: [
                mediaSection(
                    id: "settings-workspaces-1",
                    header: "Workspaces",
                    body: "Use workspaces to keep budgets separate, such as Personal and Work. Each workspace has its own cards, budgets, income, expenses, categories, and presets.\n\nUse the workspace menu to switch. Check the workspace name before adding or changing an entry.",
                    media: [
                        mediaItem(
                            id: "settings-workspaces-1-image-1",
                            assetName: "Help/CoreScreens/Settings/Workspaces/overview",
                            bodyText: "Choose Manage Workspaces from the workspace menu to see, add, or import workspaces.",
                            fullscreenCaptionText: "Use the workspace menu to switch between separate budgets."
                        )
                    ]
                ),
                textSection(
                    id: "settings-workspaces-transfer",
                    header: "Back Up or Import a Workspace",
                    body: "1. Open the workspace menu and choose Manage Workspaces. Select the workspace you want to back up.\n2. Choose Export Workspace, select the sections to include, and save the archive file.\n3. To restore or move it, open Manage Workspaces and choose + › Import Workspace. Pick the file, review Included Data and the record counts, then choose Import.\n\nThe archive opens as a new workspace with its own name. Your existing workspace stays available. For a transfer between On Device and iCloud, switch the data source and relaunch between exporting and importing."
                ),
                textSection(
                    id: "settings-workspaces-progress",
                    header: "Check or Hide Workspace Progress",
                    body: "Open Workspace Progress in Settings. Choose an unfinished step to add your first card, category, preset, income entry, or budget. Add a card before setting up a preset. A completed step stays checked even if you later remove the item.\n\nAfter you finish all five steps, go to Settings › General › Maintenance and turn on Hide Workspace Progress. Turn it off to show the checklist again. This choice is saved for the workspace."
                ),
                textSection(
                    id: "settings-workspaces-delete",
                    header: "Delete a Workspace",
                    body: "Deleting a workspace removes its budgets, cards, transactions, income, savings, and other records. Export the workspace first if you want a copy. Offshore requires at least one workspace.\n\nTo delete a workspace, open the workspace menu and choose Manage Workspaces. Choose Delete in the workspace’s row actions. If Offshore asks you to confirm, check the workspace name before continuing."
                )
            ]
        )
    ]

    // MARK: - Lookup

    private static let leafTopicsByID: [String: GeneratedHelpLeafTopic] = {
        var lookup: [String: GeneratedHelpLeafTopic] = [:]

        for topic in allLeafTopics {
            lookup[topic.id] = topic
        }

        return lookup
    }()
    private static let iPhoneOnlyQuickActionsSectionIDs: Set<String> = [
        "introduction-quick-actions-12-tap-to-pay",
        "introduction-quick-actions-13-tap-to-pay",
        "settings-quick-actions-12-tap-to-pay",
        "settings-quick-actions-13-tap-to-pay"
    ]
    private static let introductionQuickActionsNoteSectionID: String = "introduction-quick-actions-nonphone-note"
    private static let settingsQuickActionsNoteSectionID: String = "settings-quick-actions-nonphone-note"

    static var gettingStartedDestinations: [GeneratedHelpDestination] {
        destinations.filter { $0.group == .gettingStarted }
    }

    static var coreScreenDestinations: [GeneratedHelpDestination] {
        destinations.filter { $0.group == .coreScreens }
    }

    static func visibleGuideTopics(for audience: GeneratedHelpAudience = .current) -> [GeneratedHelpLeafTopic] {
        (gettingStartedDestinations + coreScreenDestinations).flatMap { destination in
            visibleLeafTopics(for: destination, audience: audience)
        }
    }

    static func destination(for id: String) -> GeneratedHelpDestination? {
        destinations.first { $0.id == id }
    }

    static func leafTopic(for id: String) -> GeneratedHelpLeafTopic? {
        leafTopicsByID[id]
    }

    static func leafTopics(for destination: GeneratedHelpDestination) -> [GeneratedHelpLeafTopic] {
        destination.leafTopicIDs.compactMap { leafTopicsByID[$0] }
    }

    static func visibleLeafTopics(for audience: GeneratedHelpAudience = .current) -> [GeneratedHelpLeafTopic] {
        allLeafTopics.map { filteredTopic($0, for: audience) }
    }

    static func visibleLeafTopic(
        for id: String,
        audience: GeneratedHelpAudience = .current
    ) -> GeneratedHelpLeafTopic? {
        guard let topic = leafTopicsByID[id] else { return nil }
        return filteredTopic(topic, for: audience)
    }

    static func visibleLeafTopics(
        for destination: GeneratedHelpDestination,
        audience: GeneratedHelpAudience = .current
    ) -> [GeneratedHelpLeafTopic] {
        destination.leafTopicIDs.compactMap { visibleLeafTopic(for: $0, audience: audience) }
    }

    private static func filteredTopic(
        _ topic: GeneratedHelpLeafTopic,
        for audience: GeneratedHelpAudience
    ) -> GeneratedHelpLeafTopic {
        guard audience == .nonPhone else { return topic }

        var filteredSections = topic.sections.filter {
            iPhoneOnlyQuickActionsSectionIDs.contains($0.id) == false
        }

        if topic.id == "introduction-quick-actions" {
            filteredSections = insertingNonPhoneQuickActionsNote(
                into: filteredSections,
                noteSectionID: introductionQuickActionsNoteSectionID
            )
        } else if topic.id == "settings-quick-actions" {
            filteredSections = insertingNonPhoneQuickActionsNote(
                into: filteredSections,
                noteSectionID: settingsQuickActionsNoteSectionID
            )
        }

        return GeneratedHelpLeafTopic(
            id: topic.id,
            destinationID: topic.destinationID,
            resolvedTitle: topic.title,
            sections: filteredSections
        )
    }

    private static func insertingNonPhoneQuickActionsNote(
        into sections: [GeneratedHelpSection],
        noteSectionID: String
    ) -> [GeneratedHelpSection] {
        guard sections.contains(where: { $0.id == noteSectionID }) == false else { return sections }

        let noteSection = textSection(
            id: noteSectionID,
            header: "Tap To Pay Automation Availability",
            body: "Tap To Pay automation setup steps are currently available on iPhone only.\n\nOpen this help topic on iPhone to view the full step-by-step setup walkthrough."
        )

        var updatedSections = sections
        let insertIndex = min(1, updatedSections.count)
        updatedSections.insert(noteSection, at: insertIndex)
        return updatedSections
    }
}

// MARK: - Builders

private func quickActionsGuideSections(prefix: String, isSettingsVariant: Bool) -> [GeneratedHelpSection] {
    let introHeader: LocalizedStringResource = isSettingsVariant ? "Install and Use Quick Actions" : "What Quick Actions Are"
    let introBody: LocalizedStringResource
    if isSettingsVariant {
        introBody = "Open Quick Actions to get Offshore shortcuts and see how to set them up. You can use them to add income or expenses from a message, email, or Apple Wallet payment. Shortcuts are optional."
    } else {
        introBody = "Quick Actions are optional Apple Shortcuts that save you time. For example, you can turn a bank alert about a $250 deposit into an income entry."
    }

    let setupPatternBody: LocalizedStringResource = isSettingsVariant
        ? "Start with one alert from your bank and check that it creates one entry. Choose Standard for more devices. The Apple Intelligence version requires Apple Intelligence and can suggest a name for the income source or merchant."
        : "Set up one alert first. Send a test and make sure the amount, card, or source is right in Offshore. If you installed an older download, you may need to replace it to get the new version."

    let deviceSetupBody: LocalizedStringResource = "Set up the automation on the device that gets the alert. On iOS or iPadOS 27 or later, open the shortcut and choose Editor › Automation. On Mac with macOS 26 or later, open the shortcut and choose Edit › Automation. On earlier iPhone and iPad versions, open Shortcuts › Automation and choose +. Choose Email or Message if it appears on your device.\n\nSet the sender and subject or message text. Choose automatic running if offered. If you use Run Shortcut, set Input to Shortcut Input so the alert text goes to the shortcut. Use one device per alert source to avoid duplicate entries."

    let tapToPayHeader: LocalizedStringResource = "Add Expense via Tap to Pay"
    let tapToPayGuideHeader: LocalizedStringResource = "Add Expense via Tap to Pay Setup Guide"
    let tapToPayBody: LocalizedStringResource = "Use Apple Shortcuts to add an Offshore expense when you pay with an Apple Wallet card. Set up one automation per card on your iPhone using Offshore’s built-in Add Expense action.\n\nSet Category if you want the same category every time. Leave it blank to use a category Offshore remembers for that merchant in the current workspace. When there is no match, the expense is Uncategorized."
    let reliabilityBody: LocalizedStringResource = "After setting up each automation, test it with one alert or payment. If Offshore doesn’t add the right amount or name, check what you selected under Shortcut Input and which version of the shortcut you installed."
    let shortcutDownloadsBody: LocalizedStringResource = "Choose Standard or Apple Intelligence to download the shortcut."
    let incomeSetup: LocalizedStringResource = "1. Under Download Add Income, choose Standard or Apple Intelligence.\n2. Follow Set Up on Your Device above. For deposit emails, choose Email and filter by sender and subject. For texts, choose Message and look for words like “direct deposit.”\n3. If the trigger is in a separate shortcut, add Run Shortcut and choose the Add Income shortcut you downloaded. Open the action, set Input to Shortcut Input, and save.\n4. Test an alert such as “Direct deposit of $250.00 was credited to your account.” Check the amount and source in Offshore. The comments in the shortcut show how to match your bank’s wording."
    let expenseSetup: LocalizedStringResource = "1. Under Download Add Expense, choose Standard or Apple Intelligence. Open the download. In both Add Expense actions, select your Offshore card. Choose a category if you like.\n2. Follow Set Up on Your Device above. For emailed receipts, choose Email and filter by sender and subject. For texts, choose Message and look for words like “Card purchase of.”\n3. If the trigger is in a separate shortcut, add Run Shortcut and choose the Add Expense shortcut you downloaded. Open the action, set Input to Shortcut Input, and save.\n4. Test with an alert such as “Card purchase of $18.42 at Corner Market.” Check the amount and card in Offshore. Use the comments in the shortcut to match your bank’s wording. A receipt with more than one matching total can add more than one expense."
    let replaceShortcutBody: LocalizedStringResource = "Open your automation and choose the new download in Run Shortcut. Keep Input set to Shortcut Input. Test it before removing the old download."

    let tapToPaySteps: [LocalizedStringResource] = [
        "Open Shortcuts, choose Automation, then tap +.",
        "Choose the trigger for Apple Wallet transactions.",
        "Choose one Apple Wallet card. You can leave all categories selected and leave the merchant filter blank. Select Run Immediately.",
        "Under Get Started, choose Create New Shortcut.",
        "Search Actions for Offshore’s Add Expense. Use this action to pass the amount, card, and merchant into Offshore and set the date.",
        "Tap Amount › Select Variable › Shortcut Input. Tap Shortcut Input in the field, change Type from Transaction to Amount, then tap Return.",
        "Choose the Offshore card that should receive these expenses.",
        "Tap Wallet Card › Select Variable › Shortcut Input. Tap Shortcut Input in the field, change Type from Transaction to Card or Pass, then tap Return.",
        "Tap Merchant › Select Variable › Shortcut Input. Tap Shortcut Input in the field, change Type from Transaction to Merchant, then tap Return.",
        "Tap Date and choose Current Date. Set Date Format to Medium and Time Format to None, then tap Return.",
        "Choose a category, or leave it blank to use a saved merchant category when there is one. Turn off Show When Run, then tap Save."
    ]

    return [
        textSection(
            id: "\(prefix)-1",
            header: introHeader,
            body: introBody
        ),
        textSection(
            id: "\(prefix)-2",
            header: "Test One Alert First",
            body: setupPatternBody
        ),
        textSection(
            id: "\(prefix)-device-setup",
            header: "Set Up on Your Device",
            body: deviceSetupBody
        ),
        textSection(
            id: "\(prefix)-3-income",
            header: "Add Income from Email or SMS",
            body: incomeSetup
        ),
        quickActionsWorkflowLinksSection(
            prefix: prefix,
            sectionNumber: 4,
            workflowSlug: "income",
            header: "Download Add Income",
            body: shortcutDownloadsBody,
            workflowID: "income"
        ),
        textSection(
            id: "\(prefix)-9-expense",
            header: "Add Expense from Email or SMS",
            body: expenseSetup
        ),
        quickActionsWorkflowLinksSection(
            prefix: prefix,
            sectionNumber: 10,
            workflowSlug: "expense",
            header: "Download Add Expense",
            body: shortcutDownloadsBody,
            workflowID: "expense"
        ),
        textSection(
            id: "\(prefix)-11-replace-shortcut",
            header: "Replace an Installed Shortcut",
            body: replaceShortcutBody
        ),
        quickActionsWorkflowTextSection(
            prefix: prefix,
            sectionNumber: 12,
            workflowSlug: "tap-to-pay",
            header: tapToPayHeader,
            body: tapToPayBody
        ),
        quickActionsWorkflowMediaSection(
            prefix: prefix,
            sectionNumber: 13,
            workflowSlug: "tap-to-pay",
            header: tapToPayGuideHeader,
            assetPrefix: "tap-to-pay",
            steps: tapToPaySteps
        ),
        textSection(
            id: "\(prefix)-built-in-actions",
            header: "Built-in Offshore Shortcut Actions",
            body: "In Apple Shortcuts, search for Offshore to find Add Expense, Add Income, Review Today, Safe Spend Today, Forecast Savings, and, on supported devices, Excursion Mode. Add Expense and Add Income use Offshore’s selected workspace. Offshore also offers Import Screenshot and Import From Clipboard to review what was recognized before saving."
        ),
        textSection(
            id: "\(prefix)-14",
            header: "Check the Result in Offshore",
            body: reliabilityBody
        )
    ]
}

private func quickActionsWorkflowTextSection(
    prefix: String,
    sectionNumber: Int,
    workflowSlug: String,
    header: LocalizedStringResource,
    body: LocalizedStringResource
) -> GeneratedHelpSection {
    textSection(
        id: "\(prefix)-\(sectionNumber)-\(workflowSlug)",
        header: header,
        body: body
    )
}

private func quickActionsWorkflowMediaSection(
    prefix: String,
    sectionNumber: Int,
    workflowSlug: String,
    header: LocalizedStringResource,
    assetPrefix: String,
    steps: [LocalizedStringResource]
) -> GeneratedHelpSection {
    let body: LocalizedStringResource = "On iOS 27 or later, create a shortcut with Offshore’s Add Expense action. In the shortcut, choose Editor › Automation › Wallet. Open Cards and choose your Apple Wallet card. Use the field setup below to tell Offshore which parts of the payment to record.\n\nOn earlier iOS versions, follow the screenshots to set up the automation from the Automation tab."
    return mediaSection(
        id: "\(prefix)-\(sectionNumber)-\(workflowSlug)",
        header: header,
        body: body,
        media: quickActionsMediaItems(
            prefix: "\(prefix)-\(sectionNumber)-\(workflowSlug)",
            assetPrefix: assetPrefix,
            steps: steps
        )
    )
}

private func quickActionsWorkflowLinksSection(
    prefix: String,
    sectionNumber: Int,
    workflowSlug: String,
    header: LocalizedStringResource,
    body: LocalizedStringResource,
    workflowID: String
) -> GeneratedHelpSection {
    let group = ShortcutLinkCatalog.installGroups.first(where: { $0.id == workflowID })

    return linkSection(
        id: "\(prefix)-\(sectionNumber)-\(workflowSlug)",
        header: header,
        body: body,
        links: group.map(helpLinkItems(for:)) ?? []
    )
}

private func quickActionsMediaItems(
    prefix: String,
    assetPrefix: String,
    steps: [LocalizedStringResource]
) -> [GeneratedHelpSectionMediaItem] {
    steps.enumerated().map { index, step in
        let stepNumber = index + 1
        let assetName = "Help/CoreScreens/Settings/Quick Actions/\(assetPrefix)-\(stepNumber)"
        let resolvedStep = String(localized: step)
        let caption = String(
            format: String(localized: "Step %@: %@", defaultValue: "Step %@: %@", comment: "Fullscreen caption for quick-actions help screenshots."),
            locale: Locale.current,
            stepNumber.formatted(.number),
            resolvedStep
        )

        return mediaItem(
            id: "\(prefix)-image-\(stepNumber)",
            assetName: assetName,
            resolvedBodyText: resolvedStep,
            resolvedFullscreenCaptionText: caption
        )
    }
}

private enum GeneratedHelpMediaDevice: Hashable {
    case phone
    case pad
    case mac

    static var current: Self {
        #if targetEnvironment(macCatalyst)
        return .mac
        #elseif canImport(UIKit)
        return UIDevice.current.userInterfaceIdiom == .phone ? .phone : .pad
        #else
        return .mac
        #endif
    }
}

private func availableMedia(
    on devices: Set<GeneratedHelpMediaDevice>,
    item: @autoclosure () -> GeneratedHelpSectionMediaItem
) -> [GeneratedHelpSectionMediaItem] {
    devices.contains(.current) ? [item()] : []
}

private func textSection(id: String, header: LocalizedStringResource?, body: LocalizedStringResource) -> GeneratedHelpSection {
    GeneratedHelpSection(
        id: id,
        header: header,
        bodyText: body,
        mediaItems: [],
        linkItems: []
    )
}

private func mediaSection(
    id: String,
    header: LocalizedStringResource?,
    body: LocalizedStringResource,
    media: [GeneratedHelpSectionMediaItem]
) -> GeneratedHelpSection {
    GeneratedHelpSection(
        id: id,
        header: header,
        bodyText: body,
        mediaItems: media,
        linkItems: []
    )
}

private func linkSection(
    id: String,
    header: LocalizedStringResource?,
    body: LocalizedStringResource,
    links: [GeneratedHelpSectionLinkItem]
) -> GeneratedHelpSection {
    GeneratedHelpSection(
        id: id,
        header: header,
        bodyText: body,
        mediaItems: [],
        linkItems: links
    )
}

private func mediaItem(
    id: String,
    assetName: String,
    displayTitle: LocalizedStringResource? = nil,
    bodyText: LocalizedStringResource,
    fullscreenCaptionText: LocalizedStringResource? = nil
) -> GeneratedHelpSectionMediaItem {
    GeneratedHelpSectionMediaItem(
        id: id,
        assetName: assetName,
        displayTitle: displayTitle,
        bodyText: bodyText,
        fullscreenCaptionText: fullscreenCaptionText
    )
}

private func mediaItem(
    id: String,
    assetName: String,
    resolvedDisplayTitle: String? = nil,
    resolvedBodyText: String,
    resolvedFullscreenCaptionText: String? = nil
) -> GeneratedHelpSectionMediaItem {
    GeneratedHelpSectionMediaItem(
        id: id,
        assetName: assetName,
        resolvedDisplayTitle: resolvedDisplayTitle,
        resolvedBodyText: resolvedBodyText,
        resolvedFullscreenCaptionText: resolvedFullscreenCaptionText
    )
}

private func helpLinkItems(for group: ShortcutLinkGroup) -> [GeneratedHelpSectionLinkItem] {
    group.variants.map { variant in
        GeneratedHelpSectionLinkItem(
            id: "\(group.id)-\(variant.id)",
            title: variant.title,
            subtitle: variant.subtitle,
            systemImageName: "square.and.arrow.down",
            url: variant.url,
            accessoryText: variant.requirementLabel
        )
    }
}
