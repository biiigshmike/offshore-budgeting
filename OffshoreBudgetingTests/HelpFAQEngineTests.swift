import Foundation
import Testing
@testable import Offshore

@MainActor
struct HelpFAQEngineTests {

    @Test func refundAndAdjustmentQuestion_findsTransactionGuide() {
        let matches = HelpFAQEngine().rankedTopicMatches(
            for: "Purchases refunds adjustments",
            topics: GeneratedHelpContent.allLeafTopics
        )
        #expect(matches.first?.topicID == "accounts-transaction-types")
    }

    @Test func categoryGoalsQuestion_findsGoalsGuide() {
        let matches = HelpFAQEngine().rankedTopicMatches(
            for: "Category Goals minimum maximum",
            topics: GeneratedHelpContent.allLeafTopics
        )
        #expect(matches.first?.topicID == "budgets-category-goals")
    }

    @Test(arguments: [
        ("How do I delete a budget?", "budgets-details-delete-budget"),
        ("How do I record a refund?", "accounts-transaction-types-credit"),
        ("How do I import a statement?", "introduction-import-2"),
        ("How do I back up a workspace?", "settings-workspaces-transfer"),
        ("How do I copy a budget?", "budgets-overview-copy-setup"),
        ("How do I assign income to a card?", "income-assign-card"),
        ("Where can I find income received on a card?", "accounts-card-details-income-received"),
        ("What happens to income when I delete a card?", "accounts-card-details-delete"),
        ("Why do my reconciliation totals differ?", "accounts-reconciliations-detail-view"),
        ("Where can I find Lock Screen widgets?", "home-system-widgets-gallery"),
        ("Can I add widgets to my Mac desktop?", "home-system-widgets-desktop")
    ])
    func taskQueriesFindRelevantHelpSection(prompt: String, expectedSectionID: String) {
        let matches = HelpFAQEngine().rankedTopicMatches(
            for: prompt,
            topics: GeneratedHelpContent.visibleLeafTopics(for: .phone)
        )

        #expect(matches.first?.sectionID == expectedSectionID)
    }

    @Test(arguments: [
        ("شاشة القفل", "إضافة الأدوات", "يمكنك إضافة أداة إلى شاشة القفل.", "شاشة"),
        ("如何在锁定屏幕添加小组件", "锁定屏幕小组件", "在锁定屏幕上添加小组件。", "屏幕"),
        ("depense", "Ajouter une dépense", "Sélectionnez une dépense.", "dépense")
    ])
    func localizedSearchFindsAndHighlightsWords(prompt: String, heading: String, body: String, expectedWord: String) {
        let engine = HelpFAQEngine()
        let topic = GeneratedHelpLeafTopic(
            id: "localized-topic",
            destinationID: "accounts",
            resolvedTitle: heading,
            sections: [GeneratedHelpSection(id: "localized-section", resolvedHeader: heading, resolvedBodyText: body)]
        )

        #expect(engine.rankedTopicMatches(for: prompt, topics: [topic]).first?.sectionID == "localized-section")
        let matches = engine.matchedWordRanges(in: body, queryTokens: engine.queryTokens(for: prompt))
        #expect(matches.contains { body[$0] == expectedWord })
    }

    // MARK: - Answering

    @Test func answer_exactTopicQuestion_returnsHomeTopic() {
        let engine = HelpFAQEngine()

        let answer = engine.answer(
            prompt: "How do I customize Home?",
            topics: GeneratedHelpContent.allLeafTopics
        )

        #expect(answer != nil)
        #expect(answer?.match.topicID == "home-customization")
    }

    @Test func answer_budgetQuestion_returnsBudgetTopic() {
        let engine = HelpFAQEngine()

        let answer = engine.answer(
            prompt: "How do I create a budget?",
            topics: GeneratedHelpContent.allLeafTopics
        )

        #expect(answer != nil)
        #expect(answer?.match.topicID == "budgets-overview")
    }

    @Test func answer_sectionHeaderLanguage_resolvesBudgetOverviewTopic() {
        let engine = HelpFAQEngine()

        let answer = engine.answer(
            prompt: "How do I create a budget?",
            topics: GeneratedHelpContent.allLeafTopics
        )

        #expect(answer != nil)
        #expect(answer?.match.topicID == "budgets-overview")
    }

    @Test func answer_prefersFocusedTitleAndHeader_overBroadBodyMatch() {
        let engine = HelpFAQEngine()

        let topics: [GeneratedHelpLeafTopic] = [
            makeTopic(
                id: "budget-setup",
                title: "Budget Setup",
                header: "Create a Budget",
                body: "Create a budget, choose cards, and verify setup in one flow."
            ),
            makeTopic(
                id: "home-overview",
                title: "Home Overview",
                header: "Overview",
                body: "Home summarizes budgets, spending, and trends after setup is complete."
            )
        ]

        let answer = engine.answer(
            prompt: "How can I create a budget?",
            topics: topics
        )

        #expect(answer != nil)
        #expect(answer?.match.topicID == "budget-setup")
    }

    @Test func resolve_offTopicPrompt_returnsLowConfidenceWithThreeSuggestions() {
        let engine = HelpFAQEngine()

        let resolution = engine.resolve(
            prompt: "Tell me a joke about space turtles",
            topics: GeneratedHelpContent.allLeafTopics
        )

        #expect(resolution.answer == nil)
        #expect(resolution.confidence == .low)
        #expect(resolution.suggestions.count == 3)
    }

    @Test func suggestedTopics_samePrompt_returnsDeterministicTopThree() {
        let engine = HelpFAQEngine()

        let topics: [GeneratedHelpLeafTopic] = [
            makeTopic(
                id: "notifications",
                title: "Notifications",
                header: "Notification Reminders",
                body: "Manage notification reminders and alert schedule for your budget periods."
            ),
            makeTopic(
                id: "general",
                title: "General Settings",
                header: "Defaults",
                body: "Adjust default budgeting period and reminder behavior."
            ),
            makeTopic(
                id: "budgets",
                title: "Budgets",
                header: "Overview",
                body: "Learn about budgets and planned expenses."
            ),
            makeTopic(
                id: "privacy",
                title: "Privacy",
                header: "Permissions",
                body: "Review privacy controls and data settings."
            )
        ]

        let prompt = "notification reminder settings"

        let first = engine.suggestedTopics(for: prompt, topics: topics, limit: 3).map(\.id)
        let second = engine.suggestedTopics(for: prompt, topics: topics, limit: 3).map(\.id)

        #expect(first == second)
        #expect(first == ["notifications", "general", "budgets"])
    }

    @Test func rankedTopicMatches_prioritizesFocusedMatch_andIncludesSectionMetadata() {
        let engine = HelpFAQEngine()

        let topics: [GeneratedHelpLeafTopic] = [
            makeTopic(
                id: "budget-setup",
                title: "Budget Setup",
                header: "Create a Budget",
                body: "Create a budget, choose cards, and verify setup in one flow."
            ),
            makeTopic(
                id: "home-overview",
                title: "Home Overview",
                header: "Overview",
                body: "Home summarizes budgets, spending, and trends after setup is complete."
            )
        ]

        let matches = engine.rankedTopicMatches(
            for: "How can I create a budget?",
            topics: topics
        )

        #expect(matches.isEmpty == false)
        #expect(matches.first?.topicID == "budget-setup")
        #expect(matches.first?.sectionID == "budget-setup-section")
        #expect(matches.first?.sectionTitle == "Create a Budget")
    }

    @Test func rankedTopicMatches_samePrompt_returnsDeterministicOrdering() {
        let engine = HelpFAQEngine()

        let topics: [GeneratedHelpLeafTopic] = [
            makeTopic(
                id: "notifications",
                title: "Notifications",
                header: "Notification Reminders",
                body: "Manage notification reminders and alert schedule for your budget periods."
            ),
            makeTopic(
                id: "general",
                title: "General Settings",
                header: "Defaults",
                body: "Adjust default budgeting period and reminder behavior."
            ),
            makeTopic(
                id: "privacy",
                title: "Privacy",
                header: "Permissions",
                body: "Review privacy controls and data settings."
            )
        ]

        let prompt = "notification reminder settings"
        let first = engine.rankedTopicMatches(for: prompt, topics: topics).map(\.topicID)
        let second = engine.rankedTopicMatches(for: prompt, topics: topics).map(\.topicID)

        #expect(first == second)
        #expect(first.first == "notifications")
    }

    // MARK: - Content Visibility

    @Test(arguments: [GeneratedHelpAudience.phone, .nonPhone])
    func visibleGuideTopics_followHelpContentsOrder(audience: GeneratedHelpAudience) {
        let topics = GeneratedHelpContent.visibleGuideTopics(for: audience)
        let sections = GeneratedHelpContent.gettingStartedDestinations + GeneratedHelpContent.coreScreenDestinations

        #expect(sections.map(\.id) == ["introduction", "home", "budgets", "income", "accounts", "settings"])
        #expect(topics == sections.flatMap { GeneratedHelpContent.visibleLeafTopics(for: $0, audience: audience) })
        #expect(Set(topics.map(\.id)) == Set(GeneratedHelpContent.visibleLeafTopics(for: audience).map(\.id)))
        #expect(topics.first?.id == "introduction-building-blocks")
        #expect(topics.last?.id == "settings-workspaces")
    }

    @Test func visibleLeafTopic_nonPhone_hidesIntroductionTapToPaySteps_andAddsAvailabilityNote() {
        let topic = GeneratedHelpContent.visibleLeafTopic(
            for: "introduction-quick-actions",
            audience: .nonPhone
        )

        #expect(topic != nil)

        let sectionIDs = Set(topic?.sections.map(\.id) ?? [])
        #expect(sectionIDs.contains("introduction-quick-actions-3") == false)
        #expect(sectionIDs.contains("introduction-quick-actions-nonphone-note"))
    }

    @Test func visibleLeafTopic_nonPhone_hidesSettingsTapToPaySteps_andAddsAvailabilityNote() {
        let topic = GeneratedHelpContent.visibleLeafTopic(
            for: "settings-quick-actions",
            audience: .nonPhone
        )

        #expect(topic != nil)

        let sectionIDs = Set(topic?.sections.map(\.id) ?? [])
        #expect(sectionIDs.contains("settings-quick-actions-2"))
        #expect(sectionIDs.contains("settings-quick-actions-3") == false)
        #expect(sectionIDs.contains("settings-quick-actions-nonphone-note"))
    }

    @Test func visibleLeafTopic_phone_keepsTapToPaySteps_withoutAvailabilityNote() {
        let topic = GeneratedHelpContent.visibleLeafTopic(
            for: "settings-quick-actions",
            audience: .phone
        )

        #expect(topic != nil)

        let sectionIDs = Set(topic?.sections.map(\.id) ?? [])
        #expect(sectionIDs.contains("settings-quick-actions-2"))
        #expect(sectionIDs.contains("settings-quick-actions-3-income"))
        #expect(sectionIDs.contains("settings-quick-actions-9-expense"))
        #expect(sectionIDs.contains("settings-quick-actions-13-tap-to-pay"))
        let downloads = topic?.sections.filter { !$0.linkItems.isEmpty } ?? []
        #expect(downloads.map(\.id) == ["settings-quick-actions-4-income", "settings-quick-actions-10-expense"])
        for download in downloads {
            #expect(download.linkItems.count == 2)
        }
        #expect(sectionIDs.contains("settings-quick-actions-nonphone-note") == false)
    }

    // MARK: - Helpers

    private func makeTopic(
        id: String,
        title: LocalizedStringResource,
        header: LocalizedStringResource,
        body: LocalizedStringResource
    ) -> GeneratedHelpLeafTopic {
        GeneratedHelpLeafTopic(
            id: id,
            destinationID: "test",
            title: title,
            sections: [
                GeneratedHelpSection(
                    id: "\(id)-section",
                    header: header,
                    bodyText: body,
                    mediaItems: []
                )
            ]
        )
    }
}
