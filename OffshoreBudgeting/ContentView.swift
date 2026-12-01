//
//  ContentView.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/20/26.
//

import SwiftUI
import SwiftData
import Foundation

struct ContentView: View {
    let initialSectionOverride: AppSection?
    @StateObject private var resumeState = ContentViewResumeState()
    private let widgetRefreshExecutor: ContentViewWidgetRefreshExecutor

    init(
        initialSectionOverride: AppSection? = nil,
        modelContainer: ModelContainer
    ) {
        self.initialSectionOverride = initialSectionOverride
        self.widgetRefreshExecutor = ContentViewWidgetRefreshExecutor(modelContainer: modelContainer)
    }

    private func backfillSelectedWorkspaceProgress() {
        guard let workspace = selectedWorkspace else { return }
        do {
            try WorkspaceProgressService.backfill(in: workspace, modelContext: modelContext)
        } catch {
            // Leave the milestones untouched and retry on the next foreground or selection.
            #if DEBUG
            print("Workspace progress backfill failed: \(error)")
            #endif
        }
    }

    private func restoreWorkspaceProgressPreferences() {
        for workspace in workspaces {
            do {
                try WorkspaceProgressPreferences.restoreChoice(for: workspace) {
                    try modelContext.save()
                }
            } catch {
                #if DEBUG
                print("Workspace progress preference restore failed: \(error)")
                #endif
            }
        }
    }

    private func migrateLegacyCategoryGoalSettings() {
        do {
            try BudgetCategoryGoalStore.migrateLegacyAutoConfigurations(
                workspaceIDs: Set(workspaces.map(\.id)), modelContainer: modelContext.container
            )
        } catch {
            #if DEBUG
            print("Category goal settings migration failed: \(error)")
            #endif
        }
    }

    // MARK: - Selection

    @AppStorage("selectedWorkspaceID") private var selectedWorkspaceID: String = ""
    @AppStorage("didSeedDefaultWorkspaces") private var didSeedDefaultWorkspaces: Bool = false
    @AppStorage("general_confirmBeforeDeleting") private var confirmBeforeDeleting: Bool = true
    @AppStorage("general_defaultBudgetingPeriod")
    private var defaultBudgetingPeriodRaw: String = BudgetingPeriod.monthly.rawValue
    @AppStorage("general_hideFuturePlannedExpenses")
    private var hideFuturePlannedExpenses: Bool = false
    @AppStorage("general_excludeFuturePlannedExpensesFromCalculations")
    private var excludeFuturePlannedExpensesFromCalculations: Bool = false
    @AppStorage("general_hideFutureVariableExpenses")
    private var hideFutureVariableExpenses: Bool = false
    @AppStorage("general_excludeFutureVariableExpensesFromCalculations")
    private var excludeFutureVariableExpensesFromCalculations: Bool = false

    @AppStorage("general_reviewUncategorizedExpensesOnOpen")
    private var reviewUncategorizedExpensesOnOpen = false
    @State private var expenseReviewSession = UncategorizedExpenseReviewSession()
    @State private var presentationActivity = AppPresentationActivity()

    // MARK: - Notifications

    @AppStorage(ReminderPreferences.Key.enabled) private var notificationsEnabled: Bool = false
    @AppStorage(ReminderPreferences.Key.enabled) private var reminderMasterValue: String = ""
    @AppStorage(ReminderPreferences.Key.hour) private var reminderHour: Int = 20
    @AppStorage(ReminderPreferences.Key.minute) private var reminderMinute: Int = 0

    @AppStorage(ReminderPreferences.Key.daily) private var dailyExpenseReminderEnabled: Bool = false
    @AppStorage(ReminderPreferences.Key.income) private var plannedIncomeReminderEnabled: Bool = false
    @AppStorage(ReminderPreferences.Key.preset) private var presetDueReminderEnabled: Bool = false

    // MARK: - Onboarding

    @AppStorage("didCompleteOnboarding") private var didCompleteOnboarding: Bool = false
    @AppStorage(WorkspaceProgressHandoffStore.pendingWorkspaceIDKey)
    private var pendingWorkspaceProgressID = ""
    @State private var progressHandoffCoordinator = WorkspaceProgressHandoffCoordinator.shared
    @State private var progressHandoffOwnerID = UUID()
    @State private var progressHandoffWorkspace: Workspace?
    @State private var progressHandoffForcesHome = false
    @State private var progressHandoffOffersBudgetShortcut = false
    @State private var setupBudgetID: UUID?

    private var defersAutomaticLaunchPrompts: Bool {
        !pendingWorkspaceProgressID.isEmpty || progressHandoffCoordinator.isPresenting
            || OffshoreControlPresentation.shared.pendingSheet != nil
            || OffshoreControlPresentation.shared.pendingExcursionBlockers != nil
    }

    private var progressHandoffEligibility: [String] {
        [pendingWorkspaceProgressID, selectedWorkspaceID, String(didCompleteOnboarding),
         String(scenePhase == .active), String(presentationActivity.isBusy),
         progressHandoffCoordinator.ownerID?.uuidString ?? "", String(activeUseICloud)]
        + workspaces.map { $0.id.uuidString }
    }

    private var waitingForProgressHandoffWorkspace: Bool {
        guard activeUseICloud, let requestedID = UUID(uuidString: pendingWorkspaceProgressID),
              UUID(uuidString: selectedWorkspaceID) == requestedID else { return false }
        return !workspaces.contains { $0.id == requestedID }
    }

    // MARK: - Privacy

    @AppStorage("privacy_requireBiometrics") private var requireBiometrics: Bool = false

    // MARK: - iCloud

    @AppStorage("icloud_activeUseCloud") private var activeUseICloud: Bool = false
    @AppStorage("icloud_bootstrapStartedAt") private var iCloudBootstrapStartedAt: Double = 0

    // MARK: - Alerts

    @State private var showingCannotDeleteLastWorkspaceAlert: Bool = false
    @State private var showingWorkspaceDeleteConfirm: Bool = false
    @State private var pendingWorkspaceDelete: (() -> Void)? = nil

    // MARK: - SwiftData

    @Query(sort: \Workspace.name, order: .forward)
    private var workspaces: [Workspace]
    @Query private var allCards: [Card]
    @Query private var allIncomes: [Income]
    @Query private var allPlannedExpenses: [PlannedExpense]
    @Query private var allVariableExpenses: [VariableExpense]

    @Environment(\.modelContext) private var modelContext
    @Environment(PostBoardingTipsStore.self) private var postBoardingTipsStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var notificationService = LocalNotificationService()

    // MARK: - Body

    var body: some View {
        AppLockGate(isEnabled: .constant(didCompleteOnboarding && requireBiometrics)) {
            Group {
                if didCompleteOnboarding == false {
                    OnboardingView()
                } else if let selected = selectedWorkspace {
                    AppRootView(
                        workspace: selected,
                        selectedWorkspaceID: $selectedWorkspaceID,
                        initialSectionOverride: !pendingWorkspaceProgressID.isEmpty || progressHandoffForcesHome ? .home : initialSectionOverride,
                        setupBudgetID: $setupBudgetID,
                        onTabInteraction: handleTabInteraction
                    )
                    .modifier(UncategorizedExpenseReviewPresenter(
                        workspace: selected,
                        session: expenseReviewSession,
                        activity: presentationActivity,
                        onSave: {
                            Task { _ = await widgetRefreshExecutor.refreshAll(workspaceID: selected.id) }
                        }
                    ))
                } else {
                    NavigationStack {
                        WorkspacePickerView(
                            workspaces: workspaces,
                            selectedWorkspaceID: $selectedWorkspaceID,
                            showsCloseButton: false,
                            onCreate: createWorkspace(name:hexColor:),
                            onDelete: deleteWorkspaces
                        )
                    }
                }
            }
            .appSheet(item: $progressHandoffWorkspace, onDismiss: finishProgressHandoff) { workspace in
                WorkspaceProgressHandoffView(workspace: workspace, onBudgetCreated: { budgetID in
                    guard progressHandoffOffersBudgetShortcut, setupBudgetID == nil,
                          !postBoardingTipsStore.hasSeen(HomeView.tipKey),
                          selectedWorkspaceID == workspace.id.uuidString else { return }
                    setupBudgetID = budgetID
                }) {
                    progressHandoffWorkspace = nil
                }
            }
            .task(id: progressHandoffEligibility) {
                // Mount Home inside the app-lock gate before trying to present a sheet.
                await Task.yield()
                guard !Task.isCancelled else { return }
                presentProgressHandoffIfNeeded()
            }
            .task {
                let discoveryPhase = ICloudBootstrap.workspaceDiscoveryPhase(
                    useICloud: activeUseICloud,
                    startedAt: iCloudBootstrapStartedAt,
                    workspaceCount: workspaces.count
                )
                let isBootstrapping = discoveryPhase == .loading || discoveryPhase == .loadingSlow

                if didCompleteOnboarding {
                    if !isBootstrapping {
                        if !activeUseICloud {
                            seedDefaultWorkspacesIfNeeded()
                        }
                    }
                } else {
                    didSeedDefaultWorkspaces = false
                    if workspaces.isEmpty {
                        selectedWorkspaceID = ""
                    }
                }

                if didCompleteOnboarding, !isScreenshotSession, !activeUseICloud, workspaces.isEmpty, !isBootstrapping {
                    #if DEBUG
                    StartupDiagnostics.log("onboarding reset: local workspace query is empty")
                    StartupDiagnostics.logContainer(modelContext.container)
                    StartupDiagnostics.logWorkspaceCount(container: modelContext.container, stage: "onboarding reset")
                    #endif
                    didCompleteOnboarding = false
                    didSeedDefaultWorkspaces = false
                    selectedWorkspaceID = ""
                }
            }
            .onAppear {
                #if DEBUG
                StartupDiagnostics.logDisplayedContext(modelContext, selectedWorkspaceID: selectedWorkspaceID)
                #endif
                traceResume("contentView onAppear")
                TabFlickerDiagnostics.beginWatch(
                    reason: "coldLaunch",
                    metadata: ["selectedWorkspaceID": selectedWorkspaceID],
                    duration: 2.5
                )
                TabFlickerDiagnostics.markEvent(
                    "contentViewOnAppear",
                    metadata: ["selectedWorkspaceID": selectedWorkspaceID]
                )
                performImmediateResumeWiring()
                backfillSelectedWorkspaceProgress()
                scheduleDeferredResumeRefresh(
                    trigger: .initialAppear,
                    includesWidgets: true,
                    includesSavings: true,
                    includesNotifications: true
                )
                syncICloudPreferenceSnapshots()
            }
            .onChange(of: selectedWorkspaceID) { _, newValue in
                setupBudgetID = nil
                if progressHandoffCoordinator.ownerID == progressHandoffOwnerID,
                   progressHandoffCoordinator.workspaceID != UUID(uuidString: newValue) {
                    progressHandoffWorkspace = nil
                }
                backfillSelectedWorkspaceProgress()
                syncSelectedWorkspaceToWidgetStores(newValue)
                TabFlickerDiagnostics.markEvent(
                    "selectedWorkspaceChanged",
                    metadata: ["selectedWorkspaceID": newValue]
                )
                scheduleDeferredResumeRefresh(
                    trigger: .workspaceSelectionChanged,
                    includesWidgets: true,
                    includesSavings: true,
                    includesNotifications: true
                )
            }
            .onChange(of: defaultBudgetingPeriodRaw) { _, _ in
                syncGeneralSettingsToWidgets()
                scheduleDeferredResumeRefresh(
                    trigger: .settingsChanged,
                    includesWidgets: true,
                    includesSavings: true,
                    includesNotifications: false
                )
            }
            .onChange(of: hideFuturePlannedExpenses) { _, _ in
                syncGeneralSettingsToWidgets()
            }
            .onChange(of: excludeFuturePlannedExpensesFromCalculations) { _, _ in
                syncGeneralSettingsToWidgets()
                scheduleDeferredResumeRefresh(
                    trigger: .settingsChanged,
                    includesWidgets: true,
                    includesSavings: false,
                    includesNotifications: false
                )
            }
            .onChange(of: hideFutureVariableExpenses) { _, _ in
                syncGeneralSettingsToWidgets()
            }
            .onChange(of: excludeFutureVariableExpensesFromCalculations) { _, _ in
                syncGeneralSettingsToWidgets()
                scheduleDeferredResumeRefresh(
                    trigger: .settingsChanged,
                    includesWidgets: true,
                    includesSavings: false,
                    includesNotifications: false
                )
            }
            .onChange(of: widgetRefreshSignature) { oldValue, newValue in
                guard let oldValue, let newValue, oldValue.workspaceID == newValue.workspaceID,
                      oldValue.cardsSignature != newValue.cardsSignature
                        || oldValue.lockScreenDataSignature != newValue.lockScreenDataSignature
                else { return }

                publishWidgetPickerOptions()
                scheduleDeferredResumeRefresh(
                    trigger: .widgetDataChanged,
                    includesWidgets: true,
                    includesSavings: false,
                    includesNotifications: false
                )
            }
            .onChange(of: savingsRefreshSignature) { oldValue, newValue in
                guard oldValue != newValue else { return }
                scheduleDeferredResumeRefresh(
                    trigger: .savingsDataChanged,
                    includesWidgets: false,
                    includesSavings: true,
                    includesNotifications: false
                )
            }
            .onChange(of: notificationRefreshSignature) { oldValue, newValue in
                guard let newValue, oldValue?.workspaceID == newValue.workspaceID else { return }
                ReminderPreferences.applyMasterSetting()
                Task { await syncNotificationSchedulesIfPossible() }
            }
            .onChange(of: reminderMasterValue) { _, _ in
                ReminderPreferences.applyMasterSetting()
            }
            .onChange(of: scenePhase) { _, newPhase in
                traceResume("scenePhase changed=\(debugScenePhase(newPhase))")
                TabFlickerDiagnostics.markEvent(
                    "scenePhaseChanged",
                    metadata: ["phase": debugScenePhase(newPhase)]
                )
                if newPhase == .active {
                    restoreWorkspaceProgressPreferences()
                    migrateLegacyCategoryGoalSettings()
                    backfillSelectedWorkspaceProgress()
                    TabFlickerDiagnostics.beginWatch(
                        reason: "sceneResume",
                        metadata: [
                            "phase": "active",
                            "selectedWorkspaceID": selectedWorkspaceID
                        ],
                        duration: 2.0
                    )
                    performImmediateResumeWiring()
                    scheduleDeferredResumeRefresh(
                        trigger: .sceneBecameActive,
                        includesWidgets: true,
                        includesSavings: true,
                        includesNotifications: true
                    )
                    syncICloudPreferenceSnapshots()
                } else {
                    cancelDeferredResumeRefresh()
                }
            }
            .onChange(of: workspaces.count) { _, newCount in
                if activeUseICloud, newCount > 0 {
                    ICloudBootstrap.logFirstWorkspaceAppearance(
                        startedAt: iCloudBootstrapStartedAt,
                        workspaceCount: newCount
                    )
                    iCloudBootstrapStartedAt = 0
                }

                if didCompleteOnboarding, newCount > 0, selectedWorkspace == nil,
                   !waitingForProgressHandoffWorkspace {
                    selectedWorkspaceID = workspaces.first?.id.uuidString ?? ""
                }

                backfillSelectedWorkspaceProgress()
                performImmediateResumeWiring()
                syncICloudPreferenceSnapshots()
                scheduleDeferredResumeRefresh(
                    trigger: .workspaceCountChanged,
                    includesWidgets: true,
                    includesSavings: true,
                    includesNotifications: true
                )
            }
            .blocksAutomaticExpenseReview(while: showingCannotDeleteLastWorkspaceAlert)
            .alert("You must keep at least one workspace.", isPresented: $showingCannotDeleteLastWorkspaceAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Create another workspace first, then you can delete this one.")
            }
            .blocksAutomaticExpenseReview(while: showingWorkspaceDeleteConfirm)
            .alert("Delete?", isPresented: $showingWorkspaceDeleteConfirm) {
                Button("Delete", role: .destructive) {
                    pendingWorkspaceDelete?()
                    pendingWorkspaceDelete = nil
                }
                Button("Cancel", role: .cancel) {
                    pendingWorkspaceDelete = nil
                }
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: NSUbiquitousKeyValueStore.didChangeExternallyNotification
                )
            ) { notification in
                syncICloudPreferenceSnapshots(
                    changedKeys: ICloudPreferenceSyncService.changedKeys(from: notification)
                )
            }
        }
        .environment(\.appPresentationActivity, presentationActivity)
        .environment(\.automaticLaunchPromptsDeferred, defersAutomaticLaunchPrompts)
        .onChange(of: didCompleteOnboarding) { _, completed in
            if completed {
                scheduleDeferredResumeRefresh(
                    trigger: .settingsChanged,
                    includesWidgets: false, includesSavings: true, includesNotifications: true
                )
            } else {
                progressHandoffWorkspace = nil
                setupBudgetID = nil
                cancelDeferredResumeRefresh()
            }
        }
        .onChange(of: workspaces.map(\.id), initial: true) { previousIDs, currentIDs in
            restoreWorkspaceProgressPreferences()
            migrateLegacyCategoryGoalSettings()
            let store = WorkspaceProgressHandoffStore()
            if let requestedID = store.pendingWorkspaceID,
               previousIDs.contains(requestedID), !currentIDs.contains(requestedID) {
                store.cancel()
            }
            if progressHandoffCoordinator.ownerID == progressHandoffOwnerID,
               let presentedID = progressHandoffCoordinator.workspaceID,
               !currentIDs.contains(presentedID) {
                progressHandoffWorkspace = nil
            }
            if let selectedID = UUID(uuidString: selectedWorkspaceID), !currentIDs.contains(selectedID) {
                setupBudgetID = nil
            }
        }
        .onDisappear {
            cancelDeferredResumeRefresh()
            // Closing a window releases its process-wide claim; consumed requests stay consumed.
            finishProgressHandoff()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            expenseReviewSession.update(phase: phase, enabled: reviewUncategorizedExpensesOnOpen)
        }
        .onChange(of: selectedWorkspaceID) { _, value in
            expenseReviewSession.selectWorkspace(UUID(uuidString: value))
        }
        .onChange(of: reviewUncategorizedExpensesOnOpen) { _, enabled in
            if !enabled { expenseReviewSession.consume() }
        }
    }

    private func presentProgressHandoffIfNeeded() {
        guard didCompleteOnboarding, scenePhase == .active,
              !progressHandoffCoordinator.isPresenting, !presentationActivity.isBusy,
              !pendingWorkspaceProgressID.isEmpty else { return }
        let store = WorkspaceProgressHandoffStore()
        guard let requestedID = store.pendingWorkspaceID else {
            store.cancel()
            return
        }
        guard selectedWorkspaceID == requestedID.uuidString else {
            store.cancel()
            return
        }
        guard let workspace = workspaces.first(where: { $0.id == requestedID }) else {
            // An empty iCloud query may still be restoring. Never substitute another workspace.
            if !activeUseICloud { store.cancel() }
            return
        }
        do {
            try WorkspaceProgressService.backfill(in: workspace, modelContext: modelContext)
        } catch {
            // Keep the request for a future foreground retry if the store cannot be read/saved.
            return
        }
        progressHandoffForcesHome = true
        if WorkspaceProgressService.canHideProgress(in: workspace) {
            store.consume(workspaceID: requestedID)
            return
        }
        let offersBudgetShortcut = store.offersBudgetShortcut
        guard progressHandoffCoordinator.claim(workspaceID: requestedID, ownerID: progressHandoffOwnerID, store: store) else { return }
        progressHandoffOffersBudgetShortcut = offersBudgetShortcut
        progressHandoffWorkspace = workspace
    }

    private func finishProgressHandoff() {
        progressHandoffOffersBudgetShortcut = false
        progressHandoffCoordinator.finish(ownerID: progressHandoffOwnerID)
    }

    private func syncICloudPreferenceSnapshots(changedKeys: [String]? = nil) {
        ICloudPreferenceSyncService().pullEnabledSnapshots(
            workspaceIDs: workspaces.map(\.id),
            changedKeys: changedKeys
        )
    }

    // MARK: - Widget Refresh

    private enum ResumeScheduling {
        static let coldLaunchDelayNanos: UInt64 = 1_200_000_000
        static let standardDelayNanos: UInt64 = 450_000_000
        static let savingsDelayNanos: UInt64 = 1_500_000_000
    }

    @MainActor
    private func performImmediateResumeWiring() {
        let start = DispatchTime.now().uptimeNanoseconds
        TabFlickerDiagnostics.markEvent("resumeImmediatePhaseStarted")
        ReminderPreferences.applyMasterSetting()
        syncSelectedWorkspaceToWidgetStores(selectedWorkspaceID)
        syncGeneralSettingsToWidgets()
        let elapsedMillis = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        TabFlickerDiagnostics.markEvent(
            "resumeImmediatePhaseFinished",
            metadata: ["elapsedMs": String(format: "%.1f", elapsedMillis)]
        )
    }

    @MainActor
    private func syncSelectedWorkspaceToWidgetStores(_ workspaceID: String) {
        IncomeWidgetSnapshotStore.setSelectedWorkspaceID(workspaceID)
        CardWidgetSnapshotStore.setSelectedWorkspaceID(workspaceID)
        NextPlannedExpenseWidgetSnapshotStore.setSelectedWorkspaceID(workspaceID)
        SpendTrendsWidgetSnapshotStore.setSelectedWorkspaceID(workspaceID)
        SafeSpendTodayWidgetSnapshotBuilder.setSelectedWorkspaceID(workspaceID)
        ForecastSavingsWidgetSnapshotBuilder.setSelectedWorkspaceID(workspaceID)
        publishWidgetPickerOptions()
    }

    @MainActor
    private func publishWidgetPickerOptions() {
        guard let workspace = selectedWorkspace else { return }
        NextPlannedExpenseWidgetSnapshotBuilder.publishCardOptions(
            cards: cards(in: workspace.id), workspaceID: workspace.id
        )
        CategoryLimitWidgetSnapshotBuilder.publishPickerOptions(workspace: workspace)
    }

    @MainActor
    private func scheduleDeferredResumeRefresh(
        trigger: ContentViewResumeTrigger,
        includesWidgets: Bool,
        includesSavings: Bool,
        includesNotifications: Bool
    ) {
        let shouldRefreshWidgetsOnForeground = shouldRefreshWidgetsOnForeground()
        let shouldRefreshSavingsOnForeground = shouldRefreshSavingsOnForeground()

        let plan = ContentViewDeferredRefreshPlanner.plan(
            trigger: trigger,
            widgetSignature: includesWidgets ? widgetRefreshSignature : nil,
            savingsSignature: includesSavings && didCompleteOnboarding ? savingsRefreshSignature : nil,
            notificationSignature: includesNotifications ? notificationRefreshSignature : nil,
            shouldRefreshWidgetsOnForeground: shouldRefreshWidgetsOnForeground,
            shouldRefreshSavingsOnForeground: shouldRefreshSavingsOnForeground
        )

        traceResume(
            "schedule trigger=\(trigger.rawValue) " +
            "widgets=\(plan.widgetSignature != nil) forceWidgets=\(plan.forceWidgetRefresh) " +
            "savings=\(plan.savingsSignature != nil) forceSavings=\(plan.forceSavingsRefresh) " +
            "notifications=\(plan.notificationSignature != nil)"
        )
        TabFlickerDiagnostics.markEvent(
            "resumeRefreshScheduled",
            metadata: [
                "trigger": trigger.rawValue,
                "widgets": plan.widgetSignature != nil ? "true" : "false",
                "forceWidgets": plan.forceWidgetRefresh ? "true" : "false",
                "savings": plan.savingsSignature != nil ? "true" : "false",
                "forceSavings": plan.forceSavingsRefresh ? "true" : "false",
                "notifications": plan.notificationSignature != nil ? "true" : "false"
            ]
        )

        let request = resumeState.schedule(plan: plan)
        guard let request else { return }
        let initialDelayNanos = initialDelayNanos(for: trigger)

        resumeState.replaceDeferredResumeTask(Task {
            try? await Task.sleep(nanoseconds: initialDelayNanos)
            guard Task.isCancelled == false else { return }

            let shouldContinue = await MainActor.run { resumeState.coordinator.isCurrent(request) }
            guard shouldContinue else { return }

            if let widgetSignature = request.widgetSignature {
                let shouldRunWidgets = await waitForNavigationQuietPeriod(
                    trigger: trigger,
                    request: request,
                    stage: "widgets"
                )
                guard shouldRunWidgets else { return }

                await MainActor.run {
                    traceResume(
                        "starting widgets trigger=\(trigger.rawValue) workspaceID=\(widgetSignature.workspaceID.uuidString)"
                    )
                    TabFlickerDiagnostics.markEvent(
                        "widgetsRefreshStarted",
                        metadata: [
                            "trigger": trigger.rawValue,
                            "workspaceID": widgetSignature.workspaceID.uuidString
                        ]
                    )
                }

                let widgetReport = await widgetRefreshExecutor.refreshAll(
                    workspaceID: widgetSignature.workspaceID
                )

                await MainActor.run {
                    resumeState.markWidgetRefreshCompleted(request)
                    traceResume(
                        "completed widgets trigger=\(trigger.rawValue) \(widgetReport.traceSummary)"
                    )
                    TabFlickerDiagnostics.markEvent(
                        "widgetsRefreshCompleted",
                        metadata: [
                            "trigger": trigger.rawValue,
                            "summary": widgetReport.traceSummary
                        ]
                    )
                }
            }

            if request.notificationSignature != nil {
                let shouldRunNotifications = await waitForNavigationQuietPeriod(
                    trigger: trigger,
                    request: request,
                    stage: "notifications"
                )
                guard shouldRunNotifications else { return }

                await syncNotificationSchedulesIfPossible()
                await MainActor.run {
                    resumeState.markNotificationRefreshCompleted(request)
                    traceResume("completed notifications trigger=\(trigger.rawValue)")
                    TabFlickerDiagnostics.markEvent(
                        "notificationsRefreshCompleted",
                        metadata: ["trigger": trigger.rawValue]
                    )
                }
            }

            guard let savingsSignature = request.savingsSignature else { return }

            try? await Task.sleep(nanoseconds: ResumeScheduling.savingsDelayNanos)
            guard Task.isCancelled == false else { return }

            let shouldRunSavings = await MainActor.run { resumeState.coordinator.isCurrent(request) }
            guard shouldRunSavings else { return }

            let shouldContinueSavings = await waitForNavigationQuietPeriod(
                trigger: trigger,
                request: request,
                stage: "savings"
            )
            guard shouldContinueSavings else { return }

            await MainActor.run {
                guard !Task.isCancelled,
                      resumeState.coordinator.isCurrent(request),
                      didCompleteOnboarding,
                      UUID(uuidString: selectedWorkspaceID) == savingsSignature.workspaceID else { return }
                runSavingsAutoCaptureIfPossible(workspaceID: savingsSignature.workspaceID)
                resumeState.markSavingsRefreshCompleted(request)
                traceResume("completed savings trigger=\(trigger.rawValue)")
                TabFlickerDiagnostics.markEvent(
                    "savingsRefreshCompleted",
                    metadata: ["trigger": trigger.rawValue]
                )
            }
        })
    }

    @MainActor
    private func cancelDeferredResumeRefresh() {
        traceResume("cancel deferred refresh")
        TabFlickerDiagnostics.markEvent("resumeRefreshCancelled")
        TabFlickerDiagnostics.endWatch(reason: "coldLaunch")
        TabFlickerDiagnostics.endWatch(reason: "sceneResume")
        resumeState.cancelPending()
    }

    @MainActor
    private func shouldRefreshWidgetsOnForeground(now: Date = .now) -> Bool {
        guard resumeState.lastWidgetRefreshDayStart != nil else { return true }
        let todayStart = Calendar.current.startOfDay(for: now)
        return resumeState.lastWidgetRefreshDayStart != todayStart
    }

    @MainActor
    private func shouldRefreshSavingsOnForeground(now: Date = .now) -> Bool {
        guard didCompleteOnboarding, let workspace = selectedWorkspace else { return false }
        return SavingsAccountService.shouldRunForegroundAutoCapture(
            for: workspace,
            defaultBudgetingPeriodRaw: defaultBudgetingPeriodRaw,
            modelContext: modelContext,
            now: now
        )
    }

    private func initialDelayNanos(for trigger: ContentViewResumeTrigger) -> UInt64 {
        switch trigger {
        case .initialAppear, .workspaceCountChanged:
            return ResumeScheduling.coldLaunchDelayNanos
        case .sceneBecameActive, .workspaceSelectionChanged, .settingsChanged, .widgetDataChanged, .savingsDataChanged:
            return ResumeScheduling.standardDelayNanos
        }
    }

    private func navigationQuietPeriodNanos(for trigger: ContentViewResumeTrigger) -> UInt64 {
        switch trigger {
        case .initialAppear, .sceneBecameActive:
            return 900_000_000
        case .workspaceSelectionChanged, .workspaceCountChanged, .settingsChanged, .widgetDataChanged, .savingsDataChanged:
            return 0
        }
    }

    private func waitForNavigationQuietPeriod(
        trigger: ContentViewResumeTrigger,
        request: ContentViewDeferredRefreshRequest,
        stage: String
    ) async -> Bool {
        let quietPeriodNanos = navigationQuietPeriodNanos(for: trigger)
        guard quietPeriodNanos > 0 else { return true }

        while true {
            let shouldContinue = await MainActor.run { resumeState.coordinator.isCurrent(request) }
            guard shouldContinue else { return false }

            let hasRecentInteraction = await MainActor.run {
                resumeState.hasRecentUserInteraction(within: quietPeriodNanos)
            }
            guard hasRecentInteraction == false else {
                await MainActor.run {
                    TabFlickerDiagnostics.markEvent(
                        "resumeRefreshPostponedForInteraction",
                        metadata: [
                            "trigger": trigger.rawValue,
                            "stage": stage
                        ]
                    )
                }
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard Task.isCancelled == false else { return false }
                continue
            }

            return true
        }
    }

    private var widgetRefreshSignature: ContentViewWidgetRefreshSignature? {
        guard let workspaceID = UUID(uuidString: selectedWorkspaceID) else { return nil }
        return ContentViewWidgetRefreshSignature(
            workspaceID: workspaceID,
            defaultBudgetingPeriodRaw: defaultBudgetingPeriodRaw,
            excludeFuturePlannedExpensesFromCalculations: excludeFuturePlannedExpensesFromCalculations,
            excludeFutureVariableExpensesFromCalculations: excludeFutureVariableExpensesFromCalculations,
            cardsSignature: SnapshotContentSignature.cards(cards(in: workspaceID)),
            lockScreenDataSignature: lockScreenDataSignature(workspaceID: workspaceID)
        )
    }

    private func lockScreenDataSignature(workspaceID: UUID) -> Int {
        var signature = Hasher()
        for income in allIncomes where income.workspace?.id == workspaceID && income.isPlanned {
            signature.combine(income.id)
            signature.combine(income.date)
        }

        var limitedCategories = Set<UUID>()
        for budget in selectedWorkspace?.budgets ?? [] where budget.workspace?.id == workspaceID {
            signature.combine(budget.id)
            signature.combine(budget.startDate)
            signature.combine(budget.endDate)
            for limit in budget.categoryLimits ?? [] {
                guard let category = limit.category, category.workspace?.id == workspaceID else { continue }
                signature.combine(limit.id)
                signature.combine(category.id)
                signature.combine(category.name)
                signature.combine(limit.maxAmount)
                if (limit.maxAmount ?? 0) > 0 {
                    limitedCategories.insert(category.id)
                }
            }
        }

        for expense in allPlannedExpenses where expense.workspace?.id == workspaceID {
            signature.combine(expense.id)
            signature.combine(expense.title)
            signature.combine(expense.card?.id)
            signature.combine(expense.category?.id)
            signature.combine(expense.sourceBudgetID)
            signature.combine(expense.expenseDate)
            signature.combine(expense.plannedAmount)
            signature.combine(expense.actualAmount)
            if let categoryID = expense.category?.id, limitedCategories.contains(categoryID) {
                signature.combine(SavingsMathService.plannedBudgetImpactAmount(for: expense))
            }
        }

        for expense in allVariableExpenses where expense.workspace?.id == workspaceID {
            guard let categoryID = expense.category?.id, limitedCategories.contains(categoryID) else { continue }
            signature.combine(expense.id)
            signature.combine(categoryID)
            signature.combine(expense.transactionDate)
            signature.combine(SavingsMathService.variableBudgetImpactAmount(for: expense))
        }
        return signature.finalize()
    }

    private func cards(in workspaceID: UUID) -> [Card] {
        allCards.filter { $0.workspace?.id == workspaceID }
    }

    private var savingsRefreshSignature: ContentViewSavingsRefreshSignature? {
        guard let workspaceID = UUID(uuidString: selectedWorkspaceID) else { return nil }
        guard let dataSignature = savingsDataSignature(workspaceID: workspaceID) else { return nil }
        return ContentViewSavingsRefreshSignature(
            workspaceID: workspaceID,
            defaultBudgetingPeriodRaw: defaultBudgetingPeriodRaw,
            dataSignature: dataSignature
        )
    }

    private func savingsDataSignature(workspaceID: UUID) -> ContentViewSavingsDataSignature? {
        let incomes = allIncomes.filter { $0.workspace?.id == workspaceID }
        let plannedExpenses = allPlannedExpenses.filter { $0.workspace?.id == workspaceID }
        let variableExpenses = allVariableExpenses.filter { $0.workspace?.id == workspaceID }

        guard !(incomes.isEmpty && plannedExpenses.isEmpty && variableExpenses.isEmpty) else {
            return ContentViewSavingsDataSignature(
                incomeCount: 0,
                incomeLatestUpdateStamp: 0,
                incomeTotalCents: 0,
                plannedExpenseCount: 0,
                plannedExpenseLatestUpdateStamp: 0,
                plannedExpenseTotalCents: 0,
                variableExpenseCount: 0,
                variableExpenseLatestUpdateStamp: 0,
                variableExpenseTotalCents: 0
            )
        }

        return ContentViewSavingsDataSignature(
            incomeCount: incomes.count,
            incomeLatestUpdateStamp: latestDateStamp(for: incomes.map(\.date)),
            incomeTotalCents: totalCents(for: incomes.map(\.amount)),
            plannedExpenseCount: plannedExpenses.count,
            plannedExpenseLatestUpdateStamp: latestDateStamp(for: plannedExpenses.map(\.expenseDate)),
            plannedExpenseTotalCents: totalCents(for: plannedExpenses.map { $0.plannedAmount + $0.actualAmount }),
            variableExpenseCount: variableExpenses.count,
            variableExpenseLatestUpdateStamp: latestDateStamp(for: variableExpenses.map(\.transactionDate)),
            variableExpenseTotalCents: totalCents(for: variableExpenses.map(\.amount))
        )
    }

    private func latestDateStamp(for dates: [Date]) -> Int64 {
        Int64(dates.map(\.timeIntervalSinceReferenceDate).max() ?? 0)
    }

    private func totalCents(for amounts: [Double]) -> Int64 {
        Int64(amounts.reduce(0, +) * 100)
    }

    private var notificationRefreshSignature: ContentViewNotificationRefreshSignature? {
        guard didCompleteOnboarding else { return nil }
        guard let workspaceID = UUID(uuidString: selectedWorkspaceID) else { return nil }
        return ContentViewNotificationRefreshSignature(
            workspaceID: workspaceID,
            notificationsEnabled: notificationsEnabled,
            dailyExpenseReminderEnabled: dailyExpenseReminderEnabled,
            plannedIncomeReminderEnabled: plannedIncomeReminderEnabled,
            presetDueReminderEnabled: presetDueReminderEnabled,
            reminderHour: reminderHour,
            reminderMinute: reminderMinute
        )
    }

    private func traceResume(_ message: String) {
        #if DEBUG
        guard UserDefaults.standard.bool(forKey: "debug_resumeTraceEnabled") else { return }
        print("[ResumeTrace] \(message)")
        #endif
    }

    private func debugScenePhase(_ phase: ScenePhase) -> String {
        switch phase {
        case .active:
            return "active"
        case .inactive:
            return "inactive"
        case .background:
            return "background"
        @unknown default:
            return "unknown"
        }
    }

    @MainActor
    private func syncGeneralSettingsToWidgets() {
        guard let defaults = UserDefaults(suiteName: IncomeWidgetSnapshotStore.appGroupID) else { return }
        defaults.set(defaultBudgetingPeriodRaw, forKey: "general_defaultBudgetingPeriod")
        defaults.set(hideFuturePlannedExpenses, forKey: "general_hideFuturePlannedExpenses")
        defaults.set(
            excludeFuturePlannedExpensesFromCalculations,
            forKey: "general_excludeFuturePlannedExpensesFromCalculations"
        )
        defaults.set(hideFutureVariableExpenses, forKey: "general_hideFutureVariableExpenses")
        defaults.set(
            excludeFutureVariableExpensesFromCalculations,
            forKey: "general_excludeFutureVariableExpensesFromCalculations"
        )
    }

    @MainActor
    private func handleTabInteraction(_ section: AppSection) {
        resumeState.recordUserInteraction()
        TabFlickerDiagnostics.markEvent(
            "tabInteractionObserved",
            metadata: ["tab": section.rawValue]
        )
    }

    @MainActor
    private func runSavingsAutoCaptureIfPossible(workspaceID: UUID) {
        if DebugScreenshotFormDefaults.isEnabled {
            return
        }

        // Resolve the workspace in the write context before assigning ledger relationships.
        var workspaceDescriptor = FetchDescriptor<Workspace>(
            predicate: #Predicate<Workspace> { $0.id == workspaceID }
        )
        workspaceDescriptor.fetchLimit = 1
        guard let workspace = (try? modelContext.fetch(workspaceDescriptor))?.first else { return }
        let start = DispatchTime.now().uptimeNanoseconds
        TabFlickerDiagnostics.markEvent(
            "savingsAutoCaptureStarted",
            metadata: ["workspaceID": workspace.id.uuidString]
        )
        _ = SavingsAccountService.normalizeSavingsData(for: workspace, modelContext: modelContext)

        let incomeDescriptor = FetchDescriptor<Income>(
            predicate: #Predicate<Income> { $0.workspace?.id == workspaceID }
        )
        let plannedDescriptor = FetchDescriptor<PlannedExpense>(
            predicate: #Predicate<PlannedExpense> { $0.workspace?.id == workspaceID }
        )
        let variableDescriptor = FetchDescriptor<VariableExpense>(
            predicate: #Predicate<VariableExpense> { $0.workspace?.id == workspaceID }
        )

        let incomes = (try? modelContext.fetch(incomeDescriptor)) ?? []
        let plannedExpenses = (try? modelContext.fetch(plannedDescriptor)) ?? []
        let variableExpenses = (try? modelContext.fetch(variableDescriptor)) ?? []

        SavingsAccountService.runAutoCaptureIfNeeded(
            for: workspace,
            defaultBudgetingPeriodRaw: defaultBudgetingPeriodRaw,
            incomes: incomes,
            plannedExpenses: plannedExpenses,
            variableExpenses: variableExpenses,
            modelContext: modelContext
        )

        let elapsedMillis = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        TabFlickerDiagnostics.markEvent(
            "savingsAutoCaptureFinished",
            metadata: [
                "workspaceID": workspaceID.uuidString,
                "elapsedMs": String(format: "%.1f", elapsedMillis)
            ]
        )
    }

    // MARK: - Notification Sync

    @MainActor
    private func syncNotificationSchedulesIfPossible() async {
        guard didCompleteOnboarding else { return }
        guard let workspaceID = UUID(uuidString: selectedWorkspaceID) else { return }

        let start = DispatchTime.now().uptimeNanoseconds
        TabFlickerDiagnostics.markEvent(
            "notificationsRefreshStarted",
            metadata: ["workspaceID": workspaceID.uuidString]
        )

        do {
            try await notificationService.syncReminders(
                modelContext: modelContext,
                workspaceID: workspaceID,
                preferences: ReminderPreferences.load()
            )
        } catch {
            // intentionally ignoring errors here so notifications never block app startup.
        }

        let elapsedMillis = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        TabFlickerDiagnostics.markEvent(
            "notificationsRefreshFinished",
            metadata: [
                "workspaceID": workspaceID.uuidString,
                "elapsedMs": String(format: "%.1f", elapsedMillis)
            ]
        )
    }

    // MARK: - Derived

    private var selectedWorkspace: Workspace? {
        guard let uuid = UUID(uuidString: selectedWorkspaceID) else { return nil }
        return workspaces.first(where: { $0.id == uuid })
    }

    private var isScreenshotSession: Bool {
        #if DEBUG
        DebugScreenshotMode.isEnabled
        #else
        false
        #endif
    }

    // MARK: - Seeding

    private func seedDefaultWorkspacesIfNeeded() {
        // Screenshot startup owns its workspace. An empty transient UI query must
        // never manufacture the normal Personal/Work defaults in the demo store.
        guard !isScreenshotSession else { return }
        if !workspaces.isEmpty {
            didSeedDefaultWorkspaces = true

            if selectedWorkspace == nil {
                selectedWorkspaceID = workspaces.first?.id.uuidString ?? ""
            }
            return
        }

        if didSeedDefaultWorkspaces == false || workspaces.isEmpty {
            let personal = Workspace(name: "Personal", hexColor: "#3B82F6")
            let work = Workspace(name: "Work", hexColor: "#10B981")

            modelContext.insert(personal)
            modelContext.insert(work)

            selectedWorkspaceID = personal.id.uuidString
            didSeedDefaultWorkspaces = true
        }
    }

    // MARK: - Actions

    private func createWorkspace(name: String, hexColor: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedHex = hexColor.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedName.isEmpty else { return }

        let workspace = Workspace(
            name: trimmedName,
            hexColor: trimmedHex.isEmpty ? "#3B82F6" : trimmedHex
        )

        modelContext.insert(workspace)
        selectedWorkspaceID = workspace.id.uuidString
    }

    private func deleteWorkspaces(at offsets: IndexSet) {
        let remainingIndices = workspaces.indices.filter { !offsets.contains($0) }
        guard !remainingIndices.isEmpty else {
            showingCannotDeleteLastWorkspaceAlert = true
            return
        }

        let workspacesToDelete = offsets.compactMap { index in
            workspaces.indices.contains(index) ? workspaces[index] : nil
        }

        let deletedIDs = workspacesToDelete.map { $0.id.uuidString }
        let willDeleteSelected = deletedIDs.contains(selectedWorkspaceID)
        let fallbackSelectedID = workspaces[remainingIndices[0]].id.uuidString

        if confirmBeforeDeleting {
            pendingWorkspaceDelete = {
                for workspace in workspacesToDelete {
                    modelContext.delete(workspace)
                }

                if willDeleteSelected {
                    selectedWorkspaceID = fallbackSelectedID
                }
            }
            showingWorkspaceDeleteConfirm = true
        } else {
            for workspace in workspacesToDelete {
                modelContext.delete(workspace)
            }

            if willDeleteSelected {
                selectedWorkspaceID = fallbackSelectedID
            }
        }
    }
}
