//
//  OnboardingView.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/25/26.
//

import SwiftUI
import SwiftData
import CloudKit

/// First-run onboarding flow.
///
/// Triggers:
/// - Fresh install: `didCompleteOnboarding == false`
/// - SettingsHelpView -> "Repeat Onboarding" sets didCompleteOnboarding = false
/// - SettingsGeneralView -> "Reset & Erase Content" sets didCompleteOnboarding = false
struct OnboardingView: View {

    private typealias Step = OnboardingStep
    private typealias HistoryImportResult = (workspaceID: UUID, source: HistoryImportSource, receipt: HistoryImportReceipt)

    private struct HistoryImportRoute: Identifiable {
        let workspace: Workspace
        let source: HistoryImportSource

        var id: UUID { workspace.id }
    }

    // MARK: - Persisted State
    
    @AppStorage("didCompleteOnboarding") private var didCompleteOnboarding: Bool = false
    @AppStorage("selectedWorkspaceID") private var selectedWorkspaceID: String = ""
    
    @AppStorage("privacy_requireBiometrics") private var requireBiometrics: Bool = false
    
    @AppStorage("icloud_useCloud") private var desiredUseICloud: Bool = false
    @AppStorage("icloud_activeUseCloud") private var activeUseICloud: Bool = false
    @AppStorage("icloud_bootstrapStartedAt") private var iCloudBootstrapStartedAt: Double = 0
    
    /// Persist step so relaunches and resets don't restart the flow.
    @AppStorage("onboarding_step") private var onboardingStep: Int = 0
    
    @AppStorage("onboarding_didChooseDataSource") private var didChooseDataSource: Bool = false
    @AppStorage("onboarding_didPressGetStarted") private var didPressGetStarted: Bool = false
    @Environment(\.allowsBetaHistoryImports) private var allowsBetaHistoryImports
    @AppStorage(OnboardingResetService.historyChoiceKey) private var historyChoice = OnboardingHistoryChoice.unselected
    // MARK: - SwiftData
    
    @Query(sort: \Workspace.name, order: .forward)
    private var workspaces: [Workspace]
    
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    
    // MARK: - Local Notifications
    
    @StateObject private var notificationService = LocalNotificationService()
    
    // MARK: - UI
    
    @State private var showingSkipPrompt: Bool = false
    @State private var skipPromptMessage: String = ""
    
    @State private var showingMissingWorkspaceAlert: Bool = false
    @State private var showingMissingCardAlert: Bool = false
    @State private var showingHistoryImportSaveError = false
    @State private var historyImportRoute: HistoryImportRoute?
    @State private var historyImportResult: HistoryImportResult?
    @State private var showingGetStartedICloudChoice: Bool = false
    @State private var isCheckingICloudForGetStarted: Bool = false
    @State private var showingRestartRequired: Bool = false
    @State private var didChooseICloudFromGetStarted: Bool = false
    // Drives the “wake up” background motion on the welcome step.
    @State private var isExitingWelcome: Bool = false
    
    // MARK: - Derived
    
    private var currentWorkspace: Workspace? {
        if let uuid = UUID(uuidString: selectedWorkspaceID),
           let found = workspaces.first(where: { $0.id == uuid }) {
            return found
        }
        return workspaces.first
    }

    private var currentHistoryImportResult: HistoryImportResult? {
        guard let historyImportResult, historyImportResult.workspaceID == currentWorkspace?.id else { return nil }
        return historyImportResult
    }
    
    private var isICloudBootstrapping: Bool {
        switch workspaceDiscoveryPhase {
        case .loading, .loadingSlow:
            return true
        case .loaded:
            return false
        }
    }

    private var workspaceDiscoveryPhase: ICloudBootstrap.WorkspaceDiscoveryPhase {
        ICloudBootstrap.workspaceDiscoveryPhase(
            useICloud: activeUseICloud,
            startedAt: iCloudBootstrapStartedAt,
            workspaceCount: workspaces.count
        )
    }

    private var finalStepValue: Int {
        Step.presets.rawValue
    }
    
    var body: some View {
        GeometryReader { proxy in
            let layout = OnboardingLayoutProfile.resolve(
                containerWidth: proxy.size.width,
                horizontalSizeClass: horizontalSizeClass,
                dynamicTypeSize: dynamicTypeSize
            )

            if #available(iOS 26.0, macCatalyst 26.0, *), Step.resolve(onboardingStep) != .welcome {
                let usesFullWidthChrome = UIDevice.current.userInterfaceIdiom == .phone
                NavigationStack {
                    stepBody
                        .padding(.horizontal, usesFullWidthChrome ? 0 : layout.horizontalPadding)
                        .environment(\.onboardingHorizontalContentInset, usesFullWidthChrome ? layout.horizontalPadding : nil)
                }
            } else {
                ZStack {
                    if onboardingStep == 0 {
                        WaveBackdrop(isExiting: isExitingWelcome)
                            .ignoresSafeArea()
                    }

                    VStack(spacing: 0) {
                        stepBody
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.horizontal, layout.horizontalPadding)
                            .padding(.top, 18)

                        if #unavailable(iOS 26.0, macCatalyst 26.0) {
                            if onboardingStep != 0 {
                                navigationButtons
                                    .padding(.horizontal, layout.horizontalPadding)
                                    .frame(maxWidth: .infinity)
                                    .background(Color(.systemBackground))
                            }
                        }
                    }
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .onAppear {
            #if DEBUG
            if activeUseICloud {
                ICloudBootstrap.logMilestone(
                    "Onboarding appeared. Workspace query count: \(workspaces.count)",
                    startedAt: iCloudBootstrapStartedAt
                )
            }
            #endif
            onboardingStep = Step.resolve(onboardingStep).rawValue
            Task { await maybeOfferSkipIfCloudAlreadyHasData() }
        }
        .onChange(of: workspaces.count) { _, newCount in
            if activeUseICloud, newCount > 0 {
                ICloudBootstrap.logFirstWorkspaceAppearance(
                    startedAt: iCloudBootstrapStartedAt,
                    workspaceCount: newCount
                )
                iCloudBootstrapStartedAt = 0
            }
        }
        .alert("Workspace Required", isPresented: $showingMissingWorkspaceAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Create at least one workspace to continue.")
        }
        .alert("Card Required", isPresented: $showingMissingCardAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Create at least one card to continue.")
        }
        .alert("Couldn’t Open Import History", isPresented: $showingHistoryImportSaveError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Offshore couldn’t save the selected workspace. Try again.")
        }
        .alert("Existing iCloud Data Detected", isPresented: $showingSkipPrompt) {
            Button("Continue Setup", role: .cancel) { }
            Button("Skip Onboarding", role: .destructive) { completeOnboarding(skippingToExistingData: true) }
        } message: {
            Text(skipPromptMessage)
        }
        .alert("Use iCloud or Continue Locally?", isPresented: $showingGetStartedICloudChoice) {
            Button("Use iCloud") { startUsingICloudFromGetStarted() }
            Button("Continue Locally", role: .cancel) { startLocalFromGetStarted() }
        } message: {
            Text("This Apple ID can sync existing Offshore data from iCloud. You can always switch later from Manage Workspaces.")
        }
        .appSheet(isPresented: $showingRestartRequired) {
            RestartRequiredView(
                title: "Restart Required",
                message: AppRestartService.restartRequiredMessage(
                    debugMessage: "Will take effect the next time you quit and relaunch the app."
                ),
                primaryButtonTitle: AppRestartService.nextButtonTitle,
                onPrimary: {
                    AppRestartService.closeAppOrDismiss {
                        showingRestartRequired = false
                        if didChooseICloudFromGetStarted {
                            didChooseICloudFromGetStarted = false
                            goNext()
                        }
                    }
                },
                secondaryButtonTitle: "Not Now",
                onSecondary: {
                    showingRestartRequired = false
                    if didChooseICloudFromGetStarted {
                        didChooseICloudFromGetStarted = false
                        desiredUseICloud = false
                        goNext()
                    }
                }
            )
            .presentationDetents([.large])
        }
        .appSheet(item: $historyImportRoute) { route in
            NavigationStack {
                HistoryImportView(source: route.source, workspace: route.workspace, isOnboarding: true) { receipt in
                    if let receipt {
                        historyImportResult = (route.workspace.id, route.source, receipt)
                    }
                    historyChoice = .startFresh
                    historyImportRoute = nil
                    goNext()
                }
            }
            .interactiveDismissDisabled()
        }
    }
    
    // MARK: - Step Body
    
    @ViewBuilder
    private var stepBody: some View {
        switch Step.resolve(onboardingStep) {
        case .welcome:
            welcomeStep

        case .workspaces:
            workspaceStep

        case .privacy:
            privacyAndSyncStep

        case .categories:
            categoriesStep

        case .cards:
            cardsStep

        case .presets:
            presetsStep

        }
    }
    
    // MARK: - Step 1: Welcome
    
    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 8)

            Image(systemName: "sailboat.fill")
                .font(.system(size: 46, weight: .semibold))
                .foregroundStyle(.tint)

            Text("Welcome to Offshore Budgeting!")
                .font(.largeTitle.weight(.bold))

            Text("Press the button below to get started setting up your budgeting workspace.")
                .font(.body)
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            if #available(iOS 26.0, *) {
                Button {
                    getStartedTapped()
                } label: {
                    Text("Get Started")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .glassProminentButtonStyleCompat()
                .tint(.accentColor)
                .disabled(isCheckingICloudForGetStarted)

                Spacer(minLength: 18)
            } else {
                Button {
                    getStartedTapped()
                } label: {
                    Text("Get Started")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentColor)
                .disabled(isCheckingICloudForGetStarted)

                Spacer(minLength: 18)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    // MARK: - Step 2: Workspaces
    
    private var workspaceStep: some View {
        OnboardingWorkspaceStep(
            workspaces: workspaces,
            selectedWorkspaceID: $selectedWorkspaceID,
            usesICloud: activeUseICloud,
            discoveryPhase: workspaceDiscoveryPhase,
            onCreate: createWorkspace(name:hexColor:),
            navigationButtons: navigationButtons
        )
    }
    
    // MARK: - Step 3: Privacy + Sync + Notifications
    
    private var privacyAndSyncStep: some View {
        OnboardingPrivacySyncStep(
            requireBiometrics: $requireBiometrics,
            hasExistingDataInCurrentStore: !workspaces.isEmpty,
            workspaceID: currentWorkspace?.id,
            notificationService: notificationService,
            navigationButtons: navigationButtons
        )
    }
    
    // MARK: - Step 4: Categories

    private var categoriesStep: some View {
        Group {
            if let ws = currentWorkspace {
                OnboardingCategoriesStep(
                    workspace: ws,
                    importedCategoryCount: currentHistoryImportResult?.receipt.createdCategoryCount ?? 0,
                    importedFrom: currentHistoryImportResult?.source.displayName,
                    navigationButtons: navigationButtons
                )
            } else {
                workspaceUnavailableStep(title: "Categories")
            }
        }
    }
    
    // MARK: - Step 5: Cards
    
    private var cardsStep: some View {
        Group {
            if let ws = currentWorkspace {
                OnboardingCardsStep(
                    workspace: ws,
                    importedCardCount: currentHistoryImportResult?.receipt.createdCardCount ?? 0,
                    importedFrom: currentHistoryImportResult?.source.displayName,
                    navigationButtons: navigationButtons
                )
            } else {
                workspaceUnavailableStep(title: "Cards")
            }
        }
    }

    // MARK: - Step 6: Presets

    private var presetsStep: some View {
        Group {
            if let ws = currentWorkspace {
                OnboardingPresetsStep(workspace: ws, navigationButtons: navigationButtons)
            } else {
                workspaceUnavailableStep(title: "Presets")
            }
        }
    }

    private func workspaceUnavailableStep(title: String) -> some View {
        VStack(spacing: 0) {
            Group {
                if isICloudBootstrapping {
                    VStack(spacing: 12) {
                        ContentUnavailableView(
                            "Setting Up iCloud Sync",
                            systemImage: "icloud.and.arrow.down",
                            description: Text("Looking for existing workspaces on this Apple ID.")
                        )
                        ProgressView()
                    }
                    .padding(.vertical, 10)
                } else {
                    ContentUnavailableView(
                        "No Workspace",
                        systemImage: "person.fill",
                        description: Text("Create a workspace first.")
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        }
        .onboardingContentPadding()
        .onboardingNavigationTitle(title)
        .onboardingControls(navigationButtons)
    }

    // MARK: - Bottom Navigation

    private var navigationButtons: OnboardingNavigationButtons {
        OnboardingNavigationButtons(
            isFinalStep: onboardingStep >= finalStepValue,
            onBack: goBack,
            onAdvance: primaryActionTapped
        )
    }

    private func primaryActionTapped() {
        // Step-specific gating
        switch onboardingStep {
        case Step.workspaces.rawValue:
            guard !workspaces.isEmpty else {
                showingMissingWorkspaceAlert = true
                return
            }
            
            if selectedWorkspaceID.isEmpty {
                selectedWorkspaceID = (workspaces.first?.id.uuidString ?? "")
            }

            if allowsBetaHistoryImports, let source = historyChoice.importSource {
                openHistoryImport(source: source)
                return
            }
            
        case Step.cards.rawValue:
            // Require at least one card before presets.
            if let ws = currentWorkspace {
                let hasCard = hasAtLeastOneCard(in: ws)
                guard hasCard else {
                    showingMissingCardAlert = true
                    return
                }
            }

        default:
            break
        }

        if onboardingStep >= finalStepValue {
            completeOnboarding()
        } else {
            goNext()
        }
    }

    private func openHistoryImport(source: HistoryImportSource) {
        guard let workspaceID = UUID(uuidString: selectedWorkspaceID),
              let workspace = workspaces.first(where: { $0.id == workspaceID }) else {
            showingMissingWorkspaceAlert = true
            return
        }
        do {
            try modelContext.save()
            historyImportRoute = HistoryImportRoute(workspace: workspace, source: source)
        } catch {
            showingHistoryImportSaveError = true
        }
    }
    
    private func returnToDataSource() {
        // Ensure the gate opens directly on the data source screen.
        didPressGetStarted = true
        
        // This flips AppBootstrapRootView back to OnboardingStartGateView.
        didChooseDataSource = false
        
        // Reset onboarding to welcome for when the user comes back through.
        onboardingStep = 0
    }
    
    private func goBack() {
        if onboardingStep == 1 {
            returnToDataSource()
            return
        }
        
        onboardingStep = Step.resolve(onboardingStep).previous.rawValue
    }
    
    private func goNext() {
        onboardingStep = Step.resolve(onboardingStep).next.rawValue
    }
    
    // MARK: - Get Started
    
    private func getStartedTapped() {
        withAnimation(.easeInOut(duration: 0.55)) {
            isExitingWelcome = true
        }
        
        #if DEBUG
        if DebugScreenshotMode.isEnabled {
            startLocalFromGetStarted()
            return
        }
        #endif
        isCheckingICloudForGetStarted = true
        Task {
            let status = (try? await CKContainer.default().accountStatus()) ?? .couldNotDetermine
            
            await MainActor.run {
                isCheckingICloudForGetStarted = false
                
                let delay: Double = 0.28
                
                if status == .available {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        showingGetStartedICloudChoice = true
                    }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        goNext()
                    }
                }
            }
        }
    }
    
    private func startLocalFromGetStarted() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            goNext()
        }
    }
    
    
    private func startUsingICloudFromGetStarted() {
        #if DEBUG
        if DebugScreenshotMode.isEnabled {
            startLocalFromGetStarted()
            return
        }
        #endif
        desiredUseICloud = true
        didChooseICloudFromGetStarted = true
        
        if desiredUseICloud == activeUseICloud {
            didChooseICloudFromGetStarted = false
            goNext()
            return
        }
        showingRestartRequired = (desiredUseICloud != activeUseICloud)
    }
    
    // MARK: - Completion
    
    private func completeOnboarding(skippingToExistingData: Bool = false) {
        let handoffStore = WorkspaceProgressHandoffStore()
        let defaults = UserDefaults.standard
        let isRepeating = defaults.bool(forKey: OnboardingResetService.isRepeatingKey)
        if let workspace = currentWorkspace {
            selectedWorkspaceID = workspace.id.uuidString
            handoffStore.enqueue(
                workspaceID: workspace.id,
                offersBudgetShortcut: !isRepeating && !skippingToExistingData
            )
        } else {
            selectedWorkspaceID = ""
            handoffStore.cancel()
        }
        
        didCompleteOnboarding = true
        onboardingStep = 0
        historyChoice = .unselected
        defaults.removeObject(forKey: OnboardingResetService.isRepeatingKey)
    }
    
    // MARK: - Workspace Create
    
    private func createWorkspace(name: String, hexColor: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedHex = hexColor.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        
        let workspace = Workspace(
            name: trimmedName,
            hexColor: trimmedHex.isEmpty ? "#3B82F6" : trimmedHex
        )
        
        modelContext.insert(workspace)
        
        // Keep this in sync for downstream onboarding steps.
        selectedWorkspaceID = workspace.id.uuidString
    }
    
    // MARK: - Cards check
    
    private func hasAtLeastOneCard(in workspace: Workspace) -> Bool {
        let workspaceID = workspace.id
        let descriptor = FetchDescriptor<Card>(
            predicate: #Predicate<Card> { $0.workspace?.id == workspaceID }
        )
        let cards = (try? modelContext.fetch(descriptor)) ?? []
        return !cards.isEmpty
    }

    // MARK: - Skip prompt
    
    /// This is a pragmatic check:
    /// - If iCloud is enabled AND we already have workspaces, onboarding is likely redundant.
    /// - If iCloud account is available, we explain why enabling iCloud can pull data from other devices.
    private func maybeOfferSkipIfCloudAlreadyHasData() async {
        #if DEBUG
        // The screenshot app deliberately has no CloudKit entitlement. Even an
        // account-availability probe must not construct a default CKContainer.
        guard !DebugScreenshotMode.isEnabled else { return }
        #endif
        // Only offer the prompt on the welcome screen.
        guard onboardingStep == 0 else { return }
        
        // If the store already has data (often after enabling iCloud), offer to skip.
        if activeUseICloud, !workspaces.isEmpty {
            skipPromptMessage = "It looks like iCloud Sync is enabled and data already exists on this Apple ID. You can skip onboarding to jump straight into your existing workspaces."
            showingSkipPrompt = true
            return
        }
        
        // If user is not using iCloud yet, still detect whether their iCloud account is available.
        // This helps message the Step 3 toggle.
        let status = try? await CKContainer.default().accountStatus()
        if status == .available {
            // No-op for now, but this is where enhanced messaging would be handy for later.
        }
    }
}

// MARK: - Step: Workspace Setup

private struct OnboardingWorkspaceStep: View {


    let workspaces: [Workspace]
    @Binding var selectedWorkspaceID: String
    let usesICloud: Bool
    let discoveryPhase: ICloudBootstrap.WorkspaceDiscoveryPhase
    let onCreate: (String, String) -> Void
    let navigationButtons: OnboardingNavigationButtons

    @Environment(\.modelContext) private var modelContext

    @AppStorage("general_confirmBeforeDeleting") private var confirmBeforeDeleting: Bool = true
    @AppStorage("general_defaultBudgetingPeriod")
    private var defaultBudgetingPeriodRaw: String = BudgetingPeriod.monthly.rawValue

    private enum SheetRoute: Identifiable {
        case add
        case edit(Workspace)

        var id: String {
            switch self {
            case .add:
                return "add"
            case .edit(let workspace):
                return "edit-\(workspace.id.uuidString)"
            }
        }
    }

    @State private var sheetRoute: SheetRoute? = nil
    @State private var showingWorkspaceDeleteConfirm: Bool = false
    @State private var pendingWorkspaceDeleteName: String = ""
    @State private var pendingWorkspaceDelete: (() -> Void)? = nil

    var body: some View {
        let header = OnboardingStepHeader(
            title: "Workspaces",
            subtitle: "A workspace keeps a complete set of finances separate. Use Personal for everyday budgeting or Work for business expenses.",
            addTitle: "Add Workspace"
        ) {
            sheetRoute = .add
        }

        VStack(alignment: .leading, spacing: 14) {
            if #unavailable(iOS 26.0, macCatalyst 26.0) {
                header
            }

            List {
                if #available(iOS 26.0, macCatalyst 26.0, *) {
                    header.subtitleRow
                }

                Section("Workspaces") {
                    if workspaces.isEmpty, discoveryPhase == .loaded(hasWorkspaces: false) {
                        OnboardingEmptyState(
                            title: usesICloud ? "No iCloud Workspaces Found" : "No Workspaces Yet",
                            systemImage: usesICloud ? "icloud.slash" : "person.fill",
                            description: usesICloud ? "Nothing was found in iCloud. Create a workspace to begin." : "Create a workspace to begin.",
                            addTitle: "Add Workspace"
                        ) {
                            sheetRoute = .add
                        }
                    } else {
                        WorkspaceListRows(
                            workspaces: workspaces,
                            selectedWorkspaceID: selectedWorkspaceID,
                            usesICloud: usesICloud,
                            discoveryPhase: discoveryPhase,
                            showsSelectionHint: false,
                            onSelect: { workspace in
                                selectedWorkspaceID = workspace.id.uuidString
                            },
                            onEdit: { workspace in
                                sheetRoute = .edit(workspace)
                            },
                            onDelete: { workspace in
                                requestDelete(workspace)
                            }
                        )
                    }
                }

                Section {
                    DefaultBudgetingPeriodControls(rawValue: $defaultBudgetingPeriodRaw)
                } header: {
                    Text("Workspace Behaviors")
                } footer: {
                    DefaultBudgetingPeriodControls.footnote
                }

                Section {
                    Toggle("Confirm Before Deleting", isOn: $confirmBeforeDeleting)
                        .toggleStyle(.switch)
                        .tint(Color("AccentColor"))
                } footer: {
                    Text("You can change these later in Settings.")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(.systemBackground))
            .onboardingNavigationTitle(header)
            .onboardingControls(navigationButtons, legacyMinHeight: 340)
        }
        .onAppear {
            seedStartingWorkspacesIfNeeded()
            ensureInitialSelection()
        }
        .onChange(of: workspaces.count) { _, _ in
            ensureInitialSelection()
        }
        .appSheet(item: $sheetRoute) { route in
            switch route {
            case .add:
                NavigationStack {
                    AddWorkspaceView(onCreate: onCreate)
                }
            case .edit(let workspace):
                NavigationStack {
                    EditWorkspaceView(workspace: workspace)
                }
            }
        }
        .alert("Delete Workspace?", isPresented: $showingWorkspaceDeleteConfirm) {
            Button("Delete", role: .destructive) {
                pendingWorkspaceDelete?()
                pendingWorkspaceDelete = nil
                pendingWorkspaceDeleteName = ""
            }
            Button("Cancel", role: .cancel) {
                pendingWorkspaceDelete = nil
                pendingWorkspaceDeleteName = ""
            }
        } message: {
            if pendingWorkspaceDeleteName.isEmpty {
                Text("This workspace will be deleted.")
            } else {
                Text("“\(pendingWorkspaceDeleteName)” will be deleted.")
            }
        }
    }

    private func requestDelete(_ workspace: Workspace) {
        if confirmBeforeDeleting {
            pendingWorkspaceDeleteName = workspace.name
            pendingWorkspaceDelete = {
                delete(workspace)
            }
            showingWorkspaceDeleteConfirm = true
        } else {
            delete(workspace)
        }
    }

    private func delete(_ workspace: Workspace) {
        let fallbackWorkspaceID = workspaces.first(where: { $0.id != workspace.id })?.id.uuidString ?? ""
        let willDeleteSelected = selectedWorkspaceID == workspace.id.uuidString

        modelContext.delete(workspace)

        if willDeleteSelected {
            selectedWorkspaceID = fallbackWorkspaceID
        }
    }

    private func seedStartingWorkspacesIfNeeded() {
        // Cloud discovery may still deliver existing workspaces. Only an empty
        // On Device store can safely receive automatic defaults here.
        guard !usesICloud,
              let count = try? modelContext.fetchCount(FetchDescriptor<Workspace>()),
              count == 0 else { return }

        let personal = Workspace(name: "Personal", hexColor: "#3B82F6")
        let work = Workspace(name: "Work", hexColor: "#10B981")
        modelContext.insert(personal)
        modelContext.insert(work)
        // Flush both inserts together so the parent query refreshes before
        // the user proceeds through onboarding.
        try? modelContext.save()
        selectedWorkspaceID = personal.id.uuidString
    }

    private func ensureInitialSelection() {
        guard selectedWorkspaceID.isEmpty else { return }
        selectedWorkspaceID = workspaces.first?.id.uuidString ?? ""
    }

}

// MARK: - Step: Privacy + iCloud + Notifications

private struct OnboardingPrivacySyncStep: View {

    
    @Binding var requireBiometrics: Bool
    let hasExistingDataInCurrentStore: Bool
    let workspaceID: UUID?
    @AppStorage("icloud_useCloud") private var desiredUseICloud: Bool = false
    @AppStorage("icloud_activeUseCloud") private var activeUseICloud: Bool = false
    
    @ObservedObject var notificationService: LocalNotificationService
    let navigationButtons: OnboardingNavigationButtons
    
    @State private var biometricsInfo = LocalAuthenticationService.biometricAvailability()
    @State private var showingReminderSetup = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @AppStorage(ReminderPreferences.Key.enabled) private var remindersEnabled = false
    @AppStorage(ReminderPreferences.Key.daily) private var dailyReminder = false
    @AppStorage(ReminderPreferences.Key.income) private var incomeReminder = false
    @AppStorage(ReminderPreferences.Key.preset) private var presetReminder = false
    @State private var showingICloudSwitchConfirm: Bool = false
    @State private var showingICloudUnavailable: Bool = false
    @State private var showingRestartRequired: Bool = false
    
    private var shouldShowICloudSyncSection: Bool {
        // If the user chose "On Device" as the data source at the start gate,
        // keep onboarding focused and hide iCloud here. They can switch later
        // from Manage Workspaces.
        activeUseICloud
    }
    
    var body: some View {
        let header = OnboardingStepHeader(
            title: shouldShowICloudSyncSection
                ? "Privacy, iCloud, and Notifications"
                : "Privacy and Notifications",
            subtitle: shouldShowICloudSyncSection
                ? "Enable App Lock, iCloud sync, and set up notifications."
                : "Enable App Lock and set up notifications."
        )

        VStack(alignment: .leading, spacing: 14) {
            if #unavailable(iOS 26.0, macCatalyst 26.0) {
                header
            }

            Form {
                if #available(iOS 26.0, macCatalyst 26.0, *) {
                    header.subtitleRow
                }

                Section("App Lock") {
                    Toggle(biometricsInfo.kind.displayName, isOn: $requireBiometrics)
                        .toggleStyle(.switch)
                        .tint(Color("AccentColor"))
                        .disabled(!biometricsInfo.isAvailable)
                    
                    
                    if !biometricsInfo.isAvailable {
                        Text(biometricsInfo.errorMessage ?? "Biometrics are not available on this device.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("When enabled, you’ll be asked to authenticate whenever the app opens.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                
                if shouldShowICloudSyncSection {
                    Section("iCloud Sync") {
                        Toggle("Enable iCloud Sync", isOn: Binding(
                            get: { desiredUseICloud },
                            set: { wantsEnabled in
                                handleICloudToggleChanged(wantsEnabled: wantsEnabled)
                            }
                        )).tint(Color("AccentColor"))
                        .toggleStyle(.switch)

                        
                        Text("Use iCloud to sync your workspaces and budgets across your devices signed into this Apple ID.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                
                Section("Notifications") {
                    notificationRow
                }
            }
            .scrollContentBackground(.hidden)
            .onboardingNavigationTitle(String(localized: "Privacy"))
            .onboardingControls(navigationButtons)

            if #unavailable(iOS 26.0, macCatalyst 26.0) {
                Spacer(minLength: 0)
            }
        }
        .onAppear {
            biometricsInfo = LocalAuthenticationService.biometricAvailability()
        }
        .alert("iCloud Unavailable", isPresented: $showingICloudUnavailable) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("To use iCloud sync, sign in to iCloud in the Settings app, then return here and try again.")
        }
        .alert("Switch to iCloud?", isPresented: $showingICloudSwitchConfirm) {
            Button("Switch") {
                desiredUseICloud = true
                if desiredUseICloud != activeUseICloud {
                    showingRestartRequired = true
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Switching to iCloud will show your iCloud data. Your on-device data will remain on this device if you switch back later.")
        }
        .appSheet(isPresented: $showingRestartRequired) {
            RestartRequiredView(
                title: "Restart Required",
                message: AppRestartService.restartRequiredMessage(
                    debugMessage: "Will take effect the next time you quit and relaunch the app."
                ),
                primaryButtonTitle: AppRestartService.closeAppButtonTitle,
                onPrimary: { AppRestartService.closeAppOrDismiss { showingRestartRequired = false } },
                secondaryButtonTitle: "Not Now",
                onSecondary: { showingRestartRequired = false }
            )
            .presentationDetents([.large])
        }
        .task { await refreshReminders() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await refreshReminders() }
            }
        }
        .appSheet(isPresented: $showingReminderSetup) {
            if let workspaceID {
                ReminderSetupView(workspaceID: workspaceID, notificationService: notificationService)
                    .presentationDetents([.large])
            }
        }
    }
    
    private func refreshReminders() async {
        if let workspaceID {
            // Background refresh is best effort; explicit setup surfaces scheduling errors.
            try? await notificationService.syncReminders(
                modelContext: modelContext, workspaceID: workspaceID,
                preferences: ReminderPreferences.load()
            )
        } else {
            await notificationService.refreshAuthorizationStatus()
        }
    }

    private var isICloudAvailable: Bool {
        FileManager.default.ubiquityIdentityToken != nil
    }
    
    private func handleICloudToggleChanged(wantsEnabled: Bool) {
        if wantsEnabled {
            guard isICloudAvailable else {
                desiredUseICloud = false
                showingICloudUnavailable = true
                return
            }
            
            if hasExistingDataInCurrentStore {
                desiredUseICloud = false
                showingICloudSwitchConfirm = true
                return
            }
            
            desiredUseICloud = true
            if desiredUseICloud != activeUseICloud {
                showingRestartRequired = true
            }
        } else {
            desiredUseICloud = false
            if desiredUseICloud != activeUseICloud {
                showingRestartRequired = true
            }
        }
    }
    
    private var notificationRow: some View {
        Group {
            Button("Set Up Reminders", systemImage: "bell.badge") {
                showingReminderSetup = true
            }
            .disabled(workspaceID == nil)

            Text("Choose reminders for daily expenses, planned income, and preset expenses due. Setup is optional.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            ReminderPermissionView(
                notificationService: notificationService,
                remindersEnabled: remindersEnabled,
                hasSelectedReminders: dailyReminder || incomeReminder || presetReminder
            )
            if notificationService.authorizationState == .denied {
                Button("Open Settings") { notificationService.openSystemSettings() }
            }
        }
    }
}

// MARK: - Step: Categories

private struct OnboardingCategoriesStep: View {

    
    let workspace: Workspace
    let importedCategoryCount: Int
    let importedFrom: String?
    let navigationButtons: OnboardingNavigationButtons
    
    @Environment(\.modelContext) private var modelContext
    @AppStorage("general_confirmBeforeDeleting") private var confirmBeforeDeleting: Bool = true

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

    @State private var sheetRoute: SheetRoute? = nil
    @State private var showingCategoryDeleteConfirm: Bool = false
    @State private var pendingCategoryDelete: (() -> Void)? = nil
    
    init(workspace: Workspace, importedCategoryCount: Int, importedFrom: String?, navigationButtons: OnboardingNavigationButtons) {
        self.workspace = workspace
        self.importedCategoryCount = importedCategoryCount
        self.importedFrom = importedFrom
        self.navigationButtons = navigationButtons
        let workspaceID = workspace.id
        _categories = Query(
            filter: #Predicate<Category> { $0.workspace?.id == workspaceID && $0.isArchived == false },
            sort: [SortDescriptor(\Category.name, order: .forward)]
        )
    }
    
    var body: some View {
        let header = OnboardingStepHeader(
            title: "Categories",
            subtitle: "Categories help you understand where money goes, such as groceries, rent, fuel, and more.",
            addTitle: "Add Category"
        ) {
            sheetRoute = .add
        }

        VStack(alignment: .leading, spacing: 14) {
            if #unavailable(iOS 26.0, macCatalyst 26.0) {
                header
            }

            List {
                if #available(iOS 26.0, macCatalyst 26.0, *) {
                    header.subtitleRow
                }

                if let importedFrom, importedCategoryCount > 0 {
                    Label("\(importedCategoryCount) from \(importedFrom)", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("onboarding.history.importedCategories")
                }

                if categories.isEmpty {
                    OnboardingEmptyState(
                        title: "No Categories Yet",
                        systemImage: "tag",
                        description: "Create categories to organize expenses and presets.",
                        addTitle: "Add Category"
                    ) {
                        sheetRoute = .add
                    }
                } else {
                    CategoryListRows(
                        categories: categories,
                        onEdit: { category in
                            sheetRoute = .edit(category)
                        },
                        onDelete: { category in
                            deleteCategoryWithOptionalConfirm(category)
                        }
                    )
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(.systemBackground))
            .onboardingNavigationTitle(header)
            .onboardingControls(navigationButtons, legacyMinHeight: 260)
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
        .alert("Delete?", isPresented: $showingCategoryDeleteConfirm) {
            Button("Delete", role: .destructive) {
                pendingCategoryDelete?()
                pendingCategoryDelete = nil
            }
            Button("Cancel", role: .cancel) {
                pendingCategoryDelete = nil
            }
        }
    }

    private func deleteCategoryWithOptionalConfirm(_ category: Category) {
        if confirmBeforeDeleting {
            pendingCategoryDelete = {
                modelContext.delete(category)
            }
            showingCategoryDeleteConfirm = true
        } else {
            modelContext.delete(category)
        }
    }
    
}

// MARK: - Step: Cards

private struct OnboardingCardsStep: View {

    
    let workspace: Workspace
    let importedCardCount: Int
    let importedFrom: String?
    let navigationButtons: OnboardingNavigationButtons
    
    @Environment(\.modelContext) private var modelContext
    @AppStorage("general_confirmBeforeDeleting") private var confirmBeforeDeleting: Bool = true

    @Query private var cards: [Card]

    private enum SheetRoute: Identifiable {
        case add
        case edit(Card)

        var id: String {
            switch self {
            case .add:
                return "add"
            case .edit(let card):
                return "edit-\(card.id.uuidString)"
            }
        }
    }

    @State private var sheetRoute: SheetRoute? = nil
    @State private var showingCardDeleteConfirm: Bool = false
    @State private var pendingCardDelete: (() -> Void)? = nil
    
    init(workspace: Workspace, importedCardCount: Int, importedFrom: String?, navigationButtons: OnboardingNavigationButtons) {
        self.workspace = workspace
        self.importedCardCount = importedCardCount
        self.importedFrom = importedFrom
        self.navigationButtons = navigationButtons
        let workspaceID = workspace.id
        _cards = Query(
            filter: #Predicate<Card> { $0.workspace?.id == workspaceID },
            sort: [SortDescriptor(\Card.name, order: .forward)]
        )
    }
    
    var body: some View {
        let header = OnboardingStepHeader(
            title: "Cards",
            subtitle: "A card can represent a credit card, checking account, or cash. Name it whatever makes sense to you. No bank connection is needed.",
            addTitle: "Add Card"
        ) {
            sheetRoute = .add
        }

        VStack(alignment: .leading, spacing: 14) {
            if #unavailable(iOS 26.0, macCatalyst 26.0) {
                header
            }

            cardsGrid(header: header)
                .onboardingNavigationTitle(header)
                .onboardingControls(navigationButtons, legacyMinHeight: 260)
        }
        .appSheet(item: $sheetRoute) { route in
            switch route {
            case .add:
                NavigationStack {
                    AddCardView(workspace: workspace)
                }
            case .edit(let card):
                NavigationStack {
                    EditCardView(workspace: workspace, card: card)
                }
            }
        }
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
    }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 260), spacing: 16)]
    }

    private func cardsGrid(header: OnboardingStepHeader) -> some View {
        ScrollView {
            if #available(iOS 26.0, macCatalyst 26.0, *) {
                header.descriptionText
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 14)
            }

            if let importedFrom, importedCardCount > 0 {
                Label("\(importedCardCount) from \(importedFrom)", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("onboarding.history.importedCards")
            }

            if cards.isEmpty {
                OnboardingEmptyState(
                    title: "No Cards Yet",
                    systemImage: "creditcard",
                    description: "Create at least one card to continue.",
                    addTitle: "Add Card"
                ) {
                    sheetRoute = .add
                }
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(cards) { card in
                        cardTile(card)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.top, 4)
                .padding(.bottom, 10)
            }
        }
    }

    private func cardTile(_ card: Card) -> some View {
        CardVisualView(
            title: card.name,
            theme: CardThemeOption(rawValue: card.theme) ?? .ruby,
            effect: CardEffectOption(rawValue: card.effect) ?? .plastic,
            showsShadow: false
        )
        .contextMenu {
            Button {
                sheetRoute = .edit(card)
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            .tint(Color("AccentColor"))

            Button(role: .destructive) {
                deleteCardWithOptionalConfirm(card)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .tint(Color("OffshoreDepth"))
        }
    }

    private func deleteCardWithOptionalConfirm(_ card: Card) {
        if confirmBeforeDeleting {
            pendingCardDelete = {
                delete(card)
            }
            showingCardDeleteConfirm = true
        } else {
            delete(card)
        }
    }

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
                modelContext.delete(expense)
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
}

// MARK: - Step: Presets

private struct OnboardingPresetsStep: View {

    
    let workspace: Workspace
    let navigationButtons: OnboardingNavigationButtons
    
    @Environment(\.modelContext) private var modelContext
    @AppStorage("general_confirmBeforeDeleting") private var confirmBeforeDeleting: Bool = true

    @Query private var presets: [Preset]
    @Query private var presetLinks: [BudgetPresetLink]

    private enum SheetRoute: Identifiable {
        case add
        case edit(Preset)

        var id: String {
            switch self {
            case .add:
                return "add"
            case .edit(let preset):
                return "edit-\(preset.id.uuidString)"
            }
        }
    }

    @State private var sheetRoute: SheetRoute? = nil
    @State private var showingPresetDeleteConfirm: Bool = false
    @State private var pendingPresetDelete: (() -> Void)? = nil
    
    init(workspace: Workspace, navigationButtons: OnboardingNavigationButtons) {
        self.workspace = workspace
        self.navigationButtons = navigationButtons
        let workspaceID = workspace.id
        _presets = Query(
            filter: #Predicate<Preset> { $0.workspace?.id == workspaceID },
            sort: [SortDescriptor(\Preset.title, order: .forward)]
        )

        // Avoid deep relationship chains in the predicate.
        _presetLinks = Query()
    }
    
    var body: some View {
        let header = OnboardingStepHeader(
            title: "Presets",
            subtitle: "Presets are reusable expense templates, such as rent or subscriptions. Include them in a budget to create its dated planned expenses.",
            addTitle: "Add Preset"
        ) {
            sheetRoute = .add
        }

        VStack(alignment: .leading, spacing: 14) {
            if #unavailable(iOS 26.0, macCatalyst 26.0) {
                header
            }

            List {
                if #available(iOS 26.0, macCatalyst 26.0, *) {
                    header.subtitleRow
                }

                if presets.isEmpty {
                    OnboardingEmptyState(
                        title: "No Presets Yet",
                        systemImage: "list.bullet.rectangle",
                        description: "Add presets now, or skip and add them later from the Presets screen.",
                        addTitle: "Add Preset"
                    ) {
                        sheetRoute = .add
                    }
                } else {
                    ForEach(presets) { preset in
                        VStack(alignment: .leading, spacing: 4) {
                            PresetRowView(
                                preset: preset,
                                assignedBudgetsCount: assignedBudgetCountsByPresetID[preset.id, default: 0]
                            )

                            if presetIDsMissingLinkedCards.contains(preset.id) {
                                Text(presetRequiresCardFootnoteText)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                        .rowActions(allowsFullLeadingSwipe: false) {
                            Button {
                                sheetRoute = .edit(preset)
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                            .tint(Color("AccentColor"))

                            if preset.isArchived {
                                Button {
                                    preset.isArchived = false
                                    preset.archivedAt = nil
                                } label: {
                                    Label("Unarchive", systemImage: "arrow.uturn.backward")
                                }
                                .tint(.green)
                            } else {
                                Button {
                                    preset.isArchived = true
                                    preset.archivedAt = .now
                                } label: {
                                    Label("Archive", systemImage: "archivebox")
                                }
                                .tint(Color("OffshoreSand"))
                            }
                        } trailing: {
                            Button(role: .destructive) {
                                deletePresetWithOptionalConfirm(preset)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .tint(Color("OffshoreDepth"))
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(.systemBackground))
            .onboardingNavigationTitle(header)
            .onboardingControls(navigationButtons, legacyMinHeight: 260)
        }
        .appSheet(item: $sheetRoute) { route in
            switch route {
            case .add:
                NavigationStack {
                    AddPresetView(workspace: workspace)
                }
            case .edit(let preset):
                NavigationStack {
                    EditPresetView(workspace: workspace, preset: preset)
                }
            }
        }
        .alert("Delete?", isPresented: $showingPresetDeleteConfirm) {
            Button("Delete", role: .destructive) {
                pendingPresetDelete?()
                pendingPresetDelete = nil
            }
            Button("Cancel", role: .cancel) {
                pendingPresetDelete = nil
            }
        }
    }

    private var assignedBudgetCountsByPresetID: [UUID: Int] {
        var counts: [UUID: Int] = [:]

        for link in presetLinks {
            guard link.budget?.workspace?.id == workspace.id else { continue }
            guard let presetID = link.preset?.id else { continue }
            counts[presetID, default: 0] += 1
        }

        return counts
    }

    private var presetIDsMissingLinkedCards: Set<UUID> {
        var ids = Set<UUID>()

        for link in presetLinks {
            guard link.budget?.workspace?.id == workspace.id else { continue }
            guard let presetID = link.preset?.id else { continue }

            let budgetHasCards = ((link.budget?.cardLinks ?? []).isEmpty == false)
            if !budgetHasCards {
                ids.insert(presetID)
            }
        }

        return ids
    }

    private var presetRequiresCardFootnoteText: String {
        let hasAnyCardsInSystem = (workspace.cards ?? []).isEmpty == false
        return hasAnyCardsInSystem
            ? String(localized: "Card Unassigned")
            : String(localized: "No Cards Available")
    }

    private func deletePresetWithOptionalConfirm(_ preset: Preset) {
        if confirmBeforeDeleting {
            pendingPresetDelete = {
                modelContext.delete(preset)
            }
            showingPresetDeleteConfirm = true
        } else {
            modelContext.delete(preset)
        }
    }
    
}

#Preview("Onboarding") {
    let container = PreviewSeed.makeContainer()
    return OnboardingView()
        .modelContainer(container)
}
