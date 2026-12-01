import SwiftUI

struct SettingsHelpView: View {
    @State private var route: HelpRoute?
    @State private var searchText: String = ""
    @State private var isSearchPresented = false
    @State private var expandedTopicIDs: Set<String> = []
    private let faqEngine = HelpFAQEngine()

    private var normalizedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        normalizedSearchText.isEmpty == false
    }

    private var visibleTopics: [GeneratedHelpLeafTopic] {
        GeneratedHelpContent.visibleLeafTopics()
    }

    private var faqResolution: HelpFAQResolution? {
        guard isSearching else { return nil }
        return faqEngine.resolve(
            prompt: normalizedSearchText,
            topics: visibleTopics
        )
    }

    private var rankedMatches: [HelpFAQTopicMatch] {
        guard isSearching else { return [] }
        return faqEngine.rankedTopicMatches(
            for: normalizedSearchText,
            topics: visibleTopics
        )
    }

    private var unresolvedSuggestions: [GeneratedHelpLeafTopic] {
        guard let faqResolution, faqResolution.answer == nil else { return [] }
        return faqResolution.suggestions
    }

    private var queryTokens: Set<String> {
        faqEngine.queryTokens(for: normalizedSearchText)
    }

    private var displayedSearchResults: [HelpSearchResult] {
        guard isSearching else { return [] }

        if let faqResolution, faqResolution.answer == nil {
            return unresolvedSuggestions.map { topic in
                HelpSearchResult(
                    topic: topic,
                    matchedSectionID: nil,
                    matchedSectionTitle: nil
                )
            }
        }

        return rankedMatches.compactMap { match in
            guard let topic = GeneratedHelpContent.visibleLeafTopic(for: match.topicID) else {
                return nil
            }

            return HelpSearchResult(
                topic: topic,
                matchedSectionID: match.sectionID,
                matchedSectionTitle: match.sectionTitle
            )
        }
    }

    var body: some View {
        List {
            if isSearching {
                Section(String(localized: "help.results", defaultValue: "Results", comment: "Section title for help search results.")) {
                    if displayedSearchResults.isEmpty {
                        Text(String(localized: "help.noMatches", defaultValue: "No matching help topics.", comment: "Message shown when no help topics match search."))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(displayedSearchResults) { result in
                            HelpSearchResultDisclosureRow(
                                topic: result.topic,
                                sectionTitle: sectionTitle(for: result),
                                previewSnippet: highlightedSnippet(
                                    collapsedSnippet(for: result),
                                    queryTokens: queryTokens
                                ),
                                expandedSnippet: highlightedSnippet(
                                    expandedSnippet(for: result),
                                    queryTokens: queryTokens
                                ),
                                isExpanded: expansionBinding(for: result.topic.id)
                            ) {
                                route = .searchTopic(result.topic, sectionID: result.matchedSectionID)
                            }
                        }
                    }
                }
            } else {
                Section(String(localized: "help.gettingStarted", defaultValue: "Getting Started", comment: "Section title for getting started help topics.")) {
                    ForEach(GeneratedHelpContent.gettingStartedDestinations) { destination in
                        destinationButton(destination)
                    }
                }

                Section(String(localized: "help.coreScreens", defaultValue: "Core Screens", comment: "Section title for core screen help topics.")) {
                    ForEach(GeneratedHelpContent.coreScreenDestinations) { destination in
                        destinationButton(destination)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(String(localized: "help.title", defaultValue: "Help", comment: "Title for help screen."))
        .searchable(
            text: $searchText,
            isPresented: $isSearchPresented,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: String(localized: "help.searchPrompt", defaultValue: "Search or ask a help question", comment: "Search prompt in help screen.")
        )
        .onChange(of: searchText) { _, _ in
            expandedTopicIDs = []
        }
        .navigationDestination(item: $route) { route in
            switch route {
            case .destination(let destination):
                HelpDestinationTopicsView(destination: destination, onReturnToHelp: returnToHelp)
            case .searchTopic(let topic, let sectionID):
                HelpTopicDetailView(topic: topic, initialSectionID: sectionID, onReturnToHelp: returnToHelp)
            }
        }
    }

    // MARK: - Navigation

    private func destinationButton(_ destination: GeneratedHelpDestination) -> some View {
        Button {
            route = .destination(destination)
        } label: {
            HStack {
                HelpRowLabel(
                    iconSystemName: destination.iconSystemName,
                    title: destination.title,
                    iconStyle: HelpIconStyle(generatedStyle: destination.iconStyle)
                )
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func returnToHelp() {
        searchText = ""
        isSearchPresented = false
        route = nil
    }

    // MARK: - Search Results

    private func expansionBinding(for topicID: String) -> Binding<Bool> {
        Binding(
            get: {
                expandedTopicIDs.contains(topicID)
            },
            set: { isExpanded in
                if isExpanded {
                    expandedTopicIDs.insert(topicID)
                } else {
                    expandedTopicIDs.remove(topicID)
                }
            }
        )
    }

    private func sectionTitle(for result: HelpSearchResult) -> String? {
        if let matchedSection = matchedSection(for: result),
           let header = matchedSection.header?.trimmingCharacters(in: .whitespacesAndNewlines),
           header.isEmpty == false {
            return header
        }

        if let title = result.matchedSectionTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           title.isEmpty == false {
            return title
        }

        if let firstHeader = result.topic.sections.first?.header?.trimmingCharacters(in: .whitespacesAndNewlines),
           firstHeader.isEmpty == false {
            return firstHeader
        }

        return nil
    }

    private func matchedSection(for result: HelpSearchResult) -> GeneratedHelpSection? {
        guard let sectionID = result.matchedSectionID else { return nil }
        return result.topic.sections.first(where: { $0.id == sectionID })
    }

    private func snippetSourceText(for result: HelpSearchResult) -> String {
        if let matchedSection = matchedSection(for: result) {
            let body = matchedSection.bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
            if body.isEmpty == false {
                return body
            }

            if let header = matchedSection.header?.trimmingCharacters(in: .whitespacesAndNewlines),
               header.isEmpty == false
            {
                return header
            }
        }

        if let firstSection = result.topic.sections.first {
            let body = firstSection.bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
            if body.isEmpty == false {
                return body
            }

            if let header = firstSection.header?.trimmingCharacters(in: .whitespacesAndNewlines),
               header.isEmpty == false
            {
                return header
            }
        }

        return result.topic.title
    }

    private func collapsedSnippet(for result: HelpSearchResult) -> String {
        excerpt(
            from: snippetSourceText(for: result),
            queryTokens: queryTokens,
            maxLength: 150
        )
    }

    private func expandedSnippet(for result: HelpSearchResult) -> String {
        excerpt(
            from: snippetSourceText(for: result),
            queryTokens: queryTokens,
            maxLength: 320
        )
    }

    private func excerpt(
        from text: String,
        queryTokens: Set<String>,
        maxLength: Int
    ) -> String {
        let condensed = condensedWhitespace(text)
        guard condensed.isEmpty == false else { return "" }
        guard condensed.count > maxLength else { return condensed }

        if let matchIndex = firstMatchIndex(in: condensed, queryTokens: queryTokens) {
            let leadingContext = maxLength / 3
            let start = condensed.index(matchIndex, offsetBy: -leadingContext, limitedBy: condensed.startIndex)
                ?? condensed.startIndex
            let end = condensed.index(start, offsetBy: maxLength, limitedBy: condensed.endIndex)
                ?? condensed.endIndex

            var snippet = String(condensed[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            if start > condensed.startIndex {
                snippet = "... " + snippet
            }
            if end < condensed.endIndex {
                snippet += " ..."
            }
            return snippet
        }

        return truncatedSnippet(condensed, maxLength: maxLength)
    }

    private func truncatedSnippet(_ text: String, maxLength: Int) -> String {
        guard text.count > maxLength else { return text }

        let upperBound = text.index(text.startIndex, offsetBy: maxLength)
        let prefix = String(text[..<upperBound])

        if let lastSpace = prefix.lastIndex(of: " ") {
            let trimmed = String(prefix[..<lastSpace]).trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed + " ..."
        }

        return prefix + " ..."
    }

    private func condensedWhitespace(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func firstMatchIndex(in text: String, queryTokens: Set<String>) -> String.Index? {
        faqEngine.matchedWordRanges(in: text, queryTokens: queryTokens).first?.lowerBound
    }

    private func highlightedSnippet(
        _ text: String,
        queryTokens: Set<String>
    ) -> AttributedString {
        var attributed = AttributedString(text)
        for range in faqEngine.matchedWordRanges(in: text, queryTokens: queryTokens) {
            if let attributedRange = Range(range, in: attributed) {
                attributed[attributedRange].inlinePresentationIntent = .stronglyEmphasized
            }
        }

        return attributed
    }
}

private enum HelpRoute: Hashable {
    case destination(GeneratedHelpDestination)
    case searchTopic(GeneratedHelpLeafTopic, sectionID: String?)
}

private struct HelpSearchResult: Identifiable {
    let topic: GeneratedHelpLeafTopic
    let matchedSectionID: String?
    let matchedSectionTitle: String?

    var id: String {
        topic.id
    }
}

// MARK: - Search Row UI

private struct HelpSearchResultDisclosureRow: View {
    let topic: GeneratedHelpLeafTopic
    let sectionTitle: String?
    let previewSnippet: AttributedString
    let expandedSnippet: AttributedString
    @Binding var isExpanded: Bool
    let onOpenTopic: () -> Void

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 10) {
                if expandedSnippet.characters.isEmpty == false {
                    Text(expandedSnippet)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Button(action: onOpenTopic) {
                    Label(String(localized: "help.openTopic", defaultValue: "Open Topic", comment: "Action to open a help topic."), systemImage: "arrow.right.circle")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("helpOpenTopic.\(topic.id)")
            }
            .padding(.top, 6)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(topic.title)
                    .font(.body.weight(.semibold))

                if let sectionTitle, sectionTitle.isEmpty == false {
                    Text(sectionTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if previewSnippet.characters.isEmpty == false {
                    Text(previewSnippet)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - Destination Topics

private struct HelpDestinationTopicsView: View {
    let destination: GeneratedHelpDestination
    let onReturnToHelp: () -> Void

    var body: some View {
        List {
            ForEach(GeneratedHelpContent.visibleLeafTopics(for: destination)) { topic in
                NavigationLink {
                    HelpTopicDetailView(topic: topic, onReturnToHelp: onReturnToHelp)
                } label: {
                    Text(topic.title)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(destination.title)
    }
}

// MARK: - Topic Detail

struct HelpTopicDetailView: View {
    private let topic: GeneratedHelpLeafTopic
    private let initialSectionID: String?
    private let orderedTopics: [GeneratedHelpLeafTopic]
    private let onReturnToHelp: (() -> Void)?

    @State private var currentTopicID: String
    @State private var hasAppliedInitialScroll = false
    @State private var selectedMediaIDsBySectionID: [String: String] = [:]
    @State private var fullscreenPresentation: HelpFullscreenPresentation?
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let topAnchorID: String = "help-topic-top-anchor"

    init(
        topic: GeneratedHelpLeafTopic,
        initialSectionID: String? = nil,
        onReturnToHelp: (() -> Void)? = nil
    ) {
        self.topic = topic
        self.initialSectionID = initialSectionID
        self.onReturnToHelp = onReturnToHelp
        if onReturnToHelp != nil {
            orderedTopics = GeneratedHelpContent.visibleGuideTopics()
        } else if let destination = GeneratedHelpContent.destination(for: topic.destinationID) {
            orderedTopics = GeneratedHelpContent.visibleLeafTopics(for: destination)
        } else {
            orderedTopics = [topic]
        }
        _currentTopicID = State(initialValue: topic.id)
    }

    private var currentTopic: GeneratedHelpLeafTopic {
        orderedTopics.first { $0.id == currentTopicID } ?? topic
    }

    private var currentDestinationTitle: String? {
        GeneratedHelpContent.destination(for: currentTopic.destinationID)?.title
    }

    private var currentTopicIndex: Int? {
        orderedTopics.firstIndex { $0.id == currentTopicID }
    }

    private var previousTopic: GeneratedHelpLeafTopic? {
        guard let index = currentTopicIndex, index > 0 else { return nil }
        return orderedTopics[index - 1]
    }

    private var nextTopic: GeneratedHelpLeafTopic? {
        guard let index = currentTopicIndex, index + 1 < orderedTopics.count else { return nil }
        return orderedTopics[index + 1]
    }

    var body: some View {
        ScrollViewReader { proxy in
            let topicScrollView = ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Color.clear
                        .frame(height: 0)
                        .id(topAnchorID)

                    if onReturnToHelp != nil, let currentDestinationTitle {
                        Text(currentDestinationTitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("helpTopicDestination")
                    }

                    ForEach(currentTopic.sections) { section in
                        VStack(alignment: .leading, spacing: 18) {
                            sectionContent(section)
                        }
                        .id(section.id)
                    }
                }
                .padding()
            }

            Group {
                if #available(iOS 26.0, macCatalyst 26.0, *) {
                    topicScrollView.safeAreaInset(edge: .bottom, spacing: 0) {
                        pagerBar
                    }
                } else {
                    VStack(spacing: 0) {
                        topicScrollView
                        pagerBar
                            .background(Color(.systemBackground))
                    }
                }
            }
            .navigationTitle(currentTopic.title)
            .task {
                guard !hasAppliedInitialScroll else { return }
                // Let the section anchors lay out before applying the initial search destination.
                await Task.yield()
                guard !Task.isCancelled else { return }
                hasAppliedInitialScroll = true
                let targetID = currentTopic.sections.first { $0.id == initialSectionID }?.id
                proxy.scrollTo(targetID ?? topAnchorID, anchor: .top)
            }
            .onChange(of: currentTopicID) { _, _ in
                selectedMediaIDsBySectionID = [:]
                fullscreenPresentation = nil

                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    proxy.scrollTo(topAnchorID, anchor: .top)
                }
            }
            .blocksAutomaticExpenseReview(while: fullscreenPresentation != nil)
            .fullScreenCover(item: $fullscreenPresentation) { presentation in
                HelpSectionFullscreenViewer(topicTitle: currentTopic.title, presentation: presentation)
            }
        }
    }

    private var pagerBar: some View {
        HelpTopicPagerBar(
            previous: previousTopic.map(pagerTarget),
            next: nextTopic.map(pagerTarget),
            onBack: goToPreviousTopic,
            onNext: goToNextTopic,
            onReturnToHelp: currentTopicIndex == orderedTopics.count - 1 ? onReturnToHelp : nil
        )
    }

    private func pagerTarget(for topic: GeneratedHelpLeafTopic) -> HelpTopicPagerBar.Target {
        HelpTopicPagerBar.Target(
            topicTitle: topic.title,
            sectionTitle: topic.destinationID == currentTopic.destinationID
                ? nil
                : GeneratedHelpContent.destination(for: topic.destinationID)?.title
        )
    }

    // MARK: - Section UI

    @ViewBuilder
    private func sectionContent(_ section: GeneratedHelpSection) -> some View {
        let mediaItems = currentTopic.mediaItems(for: section)
        let linkItems = currentTopic.linkItems(for: section)
        let selectedItem = selectedMediaItem(for: section, from: mediaItems)

        if let header = section.header, !header.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(header)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("helpSectionHeading.\(section.id)")
        }

        if !section.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            HelpSectionBodyCard(text: section.bodyText)
                .accessibilityIdentifier("helpSectionBody.\(section.id)")
        }

        if linkItems.isEmpty == false {
            HelpSectionLinkGrid(
                linkItems: linkItems,
                openURL: openURL
            )
        } else if let selectedItem {
            if let title = selectedItem.displayTitle,
               !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               title != section.header {
                Text(title)
                    .font(.headline)
            }

            HelpSectionMediaStrip(
                mediaItems: mediaItems,
                selectedMediaID: selectedItem.id
            ) { tappedItem in
                handleMediaTap(tappedItem, section: section, allItems: mediaItems)
            }

            if !selectedItem.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HelpSectionBodyCard(text: selectedItem.bodyText)
                    .accessibilityIdentifier("helpMediaCaption.\(section.id)")
            }
        }
    }

    private func selectedMediaItem(
        for section: GeneratedHelpSection,
        from mediaItems: [GeneratedHelpSectionMediaItem]
    ) -> GeneratedHelpSectionMediaItem? {
        guard let fallbackItem = mediaItems.first else { return nil }

        let selectedID = selectedMediaIDsBySectionID[section.id] ?? fallbackItem.id
        return mediaItems.first(where: { $0.id == selectedID }) ?? fallbackItem
    }

    private func handleMediaTap(
        _ tappedItem: GeneratedHelpSectionMediaItem,
        section: GeneratedHelpSection,
        allItems: [GeneratedHelpSectionMediaItem]
    ) {
        guard !allItems.isEmpty else { return }

        let currentSelectedID = selectedMediaIDsBySectionID[section.id]

        if currentSelectedID == nil {
            selectedMediaIDsBySectionID[section.id] = tappedItem.id
            return
        }

        if currentSelectedID == tappedItem.id {
            fullscreenPresentation = HelpFullscreenPresentation(
                sectionTitle: section.header ?? "Help",
                mediaItems: allItems,
                selectedMediaID: tappedItem.id
            )
        } else {
            selectedMediaIDsBySectionID[section.id] = tappedItem.id
        }
    }

    private func goToPreviousTopic() {
        guard let previousTopic else { return }
        currentTopicID = previousTopic.id
    }

    private func goToNextTopic() {
        guard let nextTopic else { return }
        currentTopicID = nextTopic.id
    }
}

private struct HelpFullscreenPresentation: Identifiable {
    let id: UUID = UUID()
    let sectionTitle: String
    let mediaItems: [GeneratedHelpSectionMediaItem]
    let selectedMediaID: String
}

// MARK: - Section Media

private struct HelpSectionMediaStrip: View {
    let mediaItems: [GeneratedHelpSectionMediaItem]
    let selectedMediaID: String
    let onTap: (GeneratedHelpSectionMediaItem) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(mediaItems) { item in
                    Button {
                        onTap(item)
                    } label: {
                        HelpSectionThumbnail(
                            item: item,
                            isSelected: item.id == selectedMediaID
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("helpMedia.\(item.id)")
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 4)
        }
    }
}

private struct HelpSectionThumbnail: View {

    let item: GeneratedHelpSectionMediaItem
    let isSelected: Bool

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var image: NativeImage? {
        platformImage(named: item.assetName)
    }

    private var isPortraitAsset: Bool {
        guard let image else { return false }
        let size = platformImageSize(image)
        return size.height > size.width
    }

    private var landscapeThumbnailSize: CGSize {
        #if targetEnvironment(macCatalyst)
        return CGSize(width: 200, height: 140)
        #else
        if horizontalSizeClass == .regular {
            return CGSize(width: 200, height: 140)
        }
        return CGSize(width: 176, height: 124)
        #endif
    }

    private var portraitThumbnailSize: CGSize {
        #if targetEnvironment(macCatalyst)
        return CGSize(width: 148, height: 248)
        #else
        if horizontalSizeClass == .regular {
            return CGSize(width: 148, height: 248)
        }
        return CGSize(width: 132, height: 220)
        #endif
    }

    private var thumbnailSize: CGSize {
        isPortraitAsset ? portraitThumbnailSize : landscapeThumbnailSize
    }

    private var imageSize: CGSize {
        CGSize(width: thumbnailSize.width - 4, height: thumbnailSize.height - 4)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))

            if let image {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.tertiarySystemGroupedBackground))
                    .frame(width: imageSize.width, height: imageSize.height)
                    .overlay {
                        Image(platformImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: imageSize.width, height: imageSize.height)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "photo")
                        .font(.headline)
                    Text("Import: \(item.assetName)")
                        .font(.caption2)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                .foregroundStyle(.secondary)
                .padding(8)
            }
        }
        .frame(width: thumbnailSize.width, height: thumbnailSize.height)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    isSelected ? Color.accentColor : Color.primary.opacity(0.15),
                    lineWidth: isSelected ? 2.5 : 1
                )
        )
        .shadow(
            color: isSelected ? Color.accentColor.opacity(0.25) : .clear,
            radius: isSelected ? 8 : 0,
            x: 0,
            y: isSelected ? 2 : 0
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(item.assetName))
    }
}

private struct HelpSectionLinkGrid: View {
    let linkItems: [GeneratedHelpSectionLinkItem]
    let openURL: OpenURLAction

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: max(1, min(2, linkItems.count)))
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            ForEach(linkItems) { item in
                HelpSectionLinkCard(
                    item: item,
                    openURL: openURL
                )
            }
        }
    }
}

private struct HelpSectionLinkCard: View {
    let item: GeneratedHelpSectionLinkItem
    let openURL: OpenURLAction

    var body: some View {
        Button {
            openURL(item.url)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: item.systemImageName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color("AccentColor"))
                }

                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)

                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct HelpSectionBodyCard: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.body)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}

// MARK: - Fullscreen Media

private struct HelpSectionFullscreenViewer: View {
    let topicTitle: String
    let presentation: HelpFullscreenPresentation

    @Environment(\.dismiss) private var dismiss
    @State private var selectedMediaID: String

    init(topicTitle: String, presentation: HelpFullscreenPresentation) {
        self.topicTitle = topicTitle
        self.presentation = presentation
        _selectedMediaID = State(initialValue: presentation.selectedMediaID)
    }

    private var selectedItem: GeneratedHelpSectionMediaItem? {
        presentation.mediaItems.first(where: { $0.id == selectedMediaID }) ?? presentation.mediaItems.first
    }

    private var selectedCaptionText: String? {
        guard let selectedItem else { return nil }
        return selectedItem.fullscreenCaptionText ?? selectedItem.bodyText
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                TabView(selection: $selectedMediaID) {
                    ForEach(presentation.mediaItems) { item in
                        HelpZoomableImage(assetName: item.assetName)
                            .tag(item.id)
                            .padding(.horizontal)
                            .padding(.bottom, 12)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))

                if let selectedCaptionText {
                    Text(selectedCaptionText)
                        .font(.body)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(Color.black.opacity(0.62))
                }
            }
        }
        .gesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    if value.translation.height > 120 {
                        dismiss()
                    }
                }
        )
    }

    private var header: some View {
        HStack(spacing: 12) {
            if #available(iOS 26.0, *) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .frame(width: 33, height: 33)
                }
                .glassButtonStyleCompat(catalystShape: .circle)
                .buttonBorderShape(.circle)
                .accessibilityLabel(Text("Close"))
            } else {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(width: 33, height: 33)
                }
                .buttonStyle(.plain)
                .buttonBorderShape(.circle)
                .accessibilityLabel(Text("Close"))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(topicTitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                Text(presentation.sectionTitle)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }

            Spacer()
        }
    }
}

private struct HelpZoomableImage: View {
    let assetName: String

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        Group {
            if let image = platformImage(named: assetName) {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        toggleZoom()
                    }
                    .gesture(magnifyAndPanGesture)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "photo")
                        .font(.title)
                    Text("Missing asset")
                        .font(.headline)
                    Text("Import: \(assetName)")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.white.opacity(0.8))
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var magnifyAndPanGesture: some Gesture {
        SimultaneousGesture(
            MagnificationGesture()
                .onChanged { value in
                    let updatedScale = max(1, min(lastScale * value, 4))
                    scale = updatedScale
                }
                .onEnded { _ in
                    lastScale = scale

                    if scale <= 1.01 {
                        resetPan()
                    }
                },
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard scale > 1 else { return }

                    offset = CGSize(
                        width: lastOffset.width + value.translation.width,
                        height: lastOffset.height + value.translation.height
                    )
                }
                .onEnded { _ in
                    if scale <= 1.01 {
                        resetPan()
                    } else {
                        lastOffset = offset
                    }
                }
        )
    }

    private func toggleZoom() {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            if scale > 1.01 {
                scale = 1
                lastScale = 1
                resetPan()
            } else {
                scale = 2
                lastScale = 2
            }
        }
    }

    private func resetPan() {
        offset = .zero
        lastOffset = .zero
    }
}

// MARK: - Row UI

private enum HelpIconStyle {
    case gray
    case blue
    case purple
    case red
    case green
    case orange

    init(generatedStyle: GeneratedHelpIconStyle) {
        switch generatedStyle {
        case .gray:
            self = .gray
        case .blue:
            self = .blue
        case .purple:
            self = .purple
        case .red:
            self = .red
        case .green:
            self = .green
        case .orange:
            self = .orange
        }
    }

    var background: Color {
        switch self {
        case .gray: return Color(.systemGray)
        case .blue: return Color(.systemBlue)
        case .purple: return Color(.systemPurple)
        case .red: return Color(.systemRed)
        case .green: return Color(.systemGreen)
        case .orange: return Color(.systemOrange)
        }
    }
}

private struct HelpRowLabel: View {
    let iconSystemName: String
    let title: String
    let iconStyle: HelpIconStyle

    var body: some View {
        HStack(spacing: 16) {
            HelpIconTile(systemName: iconSystemName, style: iconStyle)
            Text(title)
            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(title))
    }
}

private struct HelpIconTile: View {
    let systemName: String
    let style: HelpIconStyle

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(style.background)

            Image(systemName: systemName)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }
}

// MARK: - Platform Image Helpers

#if canImport(UIKit)
import UIKit
private typealias NativeImage = UIImage

private func platformImage(named name: String) -> NativeImage? {
    UIImage(named: name)
}

private func platformImageSize(_ image: NativeImage) -> CGSize {
    image.size
}

private extension Image {
    init(platformImage: NativeImage) {
        self.init(uiImage: platformImage)
    }
}
#elseif canImport(AppKit)
import AppKit
private typealias NativeImage = NSImage

private func platformImage(named name: String) -> NativeImage? {
    NSImage(named: name)
}

private func platformImageSize(_ image: NativeImage) -> CGSize {
    image.size
}

private extension Image {
    init(platformImage: NativeImage) {
        self.init(nsImage: platformImage)
    }
}
#endif
