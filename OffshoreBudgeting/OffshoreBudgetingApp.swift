//  OffshoreBudgetingApp.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/20/26.
//

import SwiftUI
import SwiftData
#if DEBUG && !OFFSHORE_SCREENSHOTS
import CoreData
#endif
#if canImport(UIKit)
import UIKit
#endif

struct AppWindowContext: Codable, Hashable {
    let sectionRawValue: String
    let nonce: UUID

    init(sectionRawValue: String, nonce: UUID = UUID()) {
        self.sectionRawValue = sectionRawValue
        self.nonce = nonce
    }
}

@main
struct OffshoreBudgetingApp: App {

    init() {
        #if DEBUG && !OFFSHORE_SCREENSHOTS
        if ProcessInfo.processInfo.arguments.contains("-initializeCloudKitSchema") {
            do {
                try Self.initializeDevelopmentCloudKitSchema()
                print("Offshore CloudKit schema initialized successfully.")
                exit(EXIT_SUCCESS)
            } catch {
                print("Offshore CloudKit schema initialization failed: \(String(reflecting: error))")
                exit(EXIT_FAILURE)
            }
        }
        #endif

        #if DEBUG
        StartupDiagnostics.beginLaunch()
        StartupDiagnostics.log("launch pid=\(ProcessInfo.processInfo.processIdentifier) arguments=\(ProcessInfo.processInfo.arguments)")
        StartupDiagnostics.log("flags screenshotMode=\(Self.isScreenshotModeEnabled) resetSeed=\(Self.isSeedResetRequested) unitTestHost=\(Self.isUnitTestHost)")
        StartupDiagnostics.log("preferences didCompleteOnboarding=\(UserDefaults.standard.bool(forKey: "didCompleteOnboarding")) didChooseDataSource=\(UserDefaults.standard.bool(forKey: "onboarding_didChooseDataSource")) desiredICloud=\(UserDefaults.standard.bool(forKey: "icloud_useCloud")) selectedWorkspaceID=\(UserDefaults.standard.string(forKey: "selectedWorkspaceID") ?? "<none>")")
        if DebugScreenshotMode.isEnabled, !Self.isUnitTestHost {
            _modelContainer = State(initialValue: nil)
        } else {
            _modelContainer = State(initialValue: Self.startupModelContainer)
        }
        #else
        _modelContainer = State(initialValue: Self.startupModelContainer)
        #endif
        configureLegacyTabBarAppearanceIfNeeded()
    }

    // MARK: - Notifications Delegate

    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(NotificationsAppDelegate.self)
    private var notificationsAppDelegate
    #endif

    // MARK: - iCloud Opt-In State

    @AppStorage("app_rootResetToken") private var rootResetToken: String = UUID().uuidString
    @State private var postBoardingTipsStore = PostBoardingTipsStore()

    // MARK: - ModelContainer

    @State private var modelContainer: ModelContainer?

    private static let startupModelContainer: ModelContainer = {
        #if DEBUG
        if Self.isUnitTestHost {
            return Self.makeModelContainer(useICloud: false, inMemoryOnly: true)
        }
        if UITestSupport.isIncomeOverviewScenario {
            let container = Self.makeModelContainer(useICloud: false, inMemoryOnly: true)
            UITestSupport.seedIncomeOverviewScenario(context: container.mainContext)
            return container
        }
        if UITestSupport.usesInMemoryBudgetMenuScenario {
            let container = Self.makeModelContainer(useICloud: false, inMemoryOnly: true)
            UITestSupport.applyScenarioDataIfNeeded(container: container)
            return container
        }
        UITestSupport.applyResetIfNeeded()
        #endif

        let desiredUseICloud = UserDefaults.standard.bool(forKey: "icloud_useCloud")
        UserDefaults.standard.set(desiredUseICloud, forKey: "icloud_activeUseCloud")

        if desiredUseICloud {
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "icloud_bootstrapStartedAt")
        } else {
            UserDefaults.standard.set(0.0, forKey: "icloud_bootstrapStartedAt")
        }

        #if DEBUG
        if UITestSupport.isEnabled, UITestSupport.scenario == .workspaceProgress {
            let container = Self.makeModelContainer(useICloud: false, debugStoreOverride: "WorkspaceProgressUITests")
            UITestSupport.applyScenarioDataIfNeeded(container: container)
            return container
        }
        if UITestSupport.isEnabled, UITestSupport.scenario == .uncategorizedReview {
            let container = Self.makeModelContainer(useICloud: false, debugStoreOverride: "UncategorizedReviewUITests")
            UITestSupport.applyScenarioDataIfNeeded(container: container)
            return container
        }
        #endif

        let container = Self.makeModelContainer(useICloud: desiredUseICloud)
        #if DEBUG
        UITestSupport.applyScenarioDataIfNeeded(container: container)
        #endif
        return container
    }()

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup(for: AppWindowContext.self) { windowContext in
            if Self.isUnitTestHost {
                Color.clear
            } else {
                windowRoot(initialSectionOverride: initialSection(from: windowContext.wrappedValue))
                    .id(rootResetToken)
                    .onAppear {
                        refreshShoppingModeForForeground(reason: "sceneOnAppear")
                    }
                    .onChange(of: scenePhase) { _, newValue in
                        if newValue == .background {
                            ShoppingModeLocationService.shared.setApplicationInForeground(false)
                            ShoppingModeManager.shared.refreshIfExpired()
                        }
                        guard newValue == .active else { return }
                        ShoppingModeLocationService.shared.setApplicationInForeground(true)
                        refreshShoppingModeForForeground(reason: "sceneBecameActive")
                    }
                    .onOpenURL { url in
                        _ = OffshoreDeepLinkHandler.handle(url)
                    }
            }
        }
        .commands {
            if shouldInstallMenuCommands {
                OffshoreAppCommands()
            }
        }
    }

    @ViewBuilder
    private func windowRoot(initialSectionOverride: AppSection?) -> some View {
        #if DEBUG
        if DebugScreenshotMode.isEnabled {
            ScreenshotStartupRootView(
                postBoardingTipsStore: postBoardingTipsStore,
                initialSectionOverride: initialSectionOverride
            )
        } else if let container = Binding($modelContainer) {
            WindowSceneRootView(
                modelContainer: container,
                postBoardingTipsStore: postBoardingTipsStore,
                initialSectionOverride: initialSectionOverride
            )
        }
        #else
        if let container = Binding($modelContainer) {
            WindowSceneRootView(
                modelContainer: container,
                postBoardingTipsStore: postBoardingTipsStore,
                initialSectionOverride: initialSectionOverride
            )
        }
        #endif
    }

    private func initialSection(from context: AppWindowContext?) -> AppSection? {
        guard let context else { return nil }
        return AppSection.fromStorageRaw(context.sectionRawValue)
    }

    private var shouldInstallMenuCommands: Bool {
        #if targetEnvironment(macCatalyst)
        return true
        #elseif canImport(UIKit)
        return UIDevice.current.userInterfaceIdiom == .pad
        #else
        return false
        #endif
    }

    // MARK: - Legacy UI Configuration

    private func configureLegacyTabBarAppearanceIfNeeded() {
        #if canImport(UIKit)
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        if #available(iOS 26.0, *) { return }

        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.shadowColor = .clear

        let tabBar = UITabBar.appearance()
        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
        #endif
    }

    @MainActor
    private func refreshShoppingModeForForeground(reason: String) {
        guard scenePhase == .active else { return }
        let start = DispatchTime.now().uptimeNanoseconds
        traceShoppingModeForeground("starting reason=\(reason)")
        TabFlickerDiagnostics.markEvent(
            "shoppingModeForegroundStart",
            metadata: ["reason": reason]
        )

        ShoppingModeLocationService.shared.setApplicationInForeground(true)
        ShoppingModeLocationService.shared.refreshAuthorizationState()
        ShoppingModeManager.shared.refreshIfExpired()
        let isActive = ShoppingModeManager.shared.status.isActive
        traceShoppingModeForeground("refreshed reason=\(reason) isActive=\(isActive)")
        TabFlickerDiagnostics.markEvent(
            "shoppingModeForegroundRefreshed",
            metadata: [
                "reason": reason,
                "isActive": isActive ? "true" : "false"
            ]
        )

        if isActive {
            ShoppingModeLocationService.shared.startMonitoringIfPossible()
            traceShoppingModeForeground("monitoring restarted reason=\(reason)")
            TabFlickerDiagnostics.markEvent(
                "shoppingModeMonitoringRestarted",
                metadata: ["reason": reason]
            )
        }

        let elapsedMillis = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        traceShoppingModeForeground(
            "completed reason=\(reason) elapsedMs=\(String(format: "%.1f", elapsedMillis))"
        )
        TabFlickerDiagnostics.markEvent(
            "shoppingModeForegroundCompleted",
            metadata: [
                "reason": reason,
                "elapsedMs": String(format: "%.1f", elapsedMillis)
            ]
        )
    }

    private func traceShoppingModeForeground(_ message: String) {
        #if DEBUG
        guard UserDefaults.standard.bool(forKey: "debug_shoppingModeForegroundTraceEnabled") else { return }
        print("[ShoppingModeForeground] \(message)")
        #endif
    }

    // MARK: - Container Factory

    /// Opt-in isolation for a hosted unit-test run. Never opens Local or iCloud data.
    private static var isUnitTestHost: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["OFFSHORE_UNIT_TEST_HOST"] == "1"
        #else
        false
        #endif
    }

    private static let cloudKitContainerIdentifier: String = "iCloud.com.mb.offshore-budgeting"

    private static var modelTypes: [any PersistentModel.Type] {
        [
            Workspace.self,
            Budget.self,
            BudgetCategoryLimit.self,
            Card.self,
            BudgetCardLink.self,
            BudgetPresetLink.self,
            Category.self,
            Preset.self,
            PlannedExpense.self,
            VariableExpense.self,
            AllocationAccount.self,
            ExpenseAllocation.self,
            AllocationSettlement.self,
            SavingsAccount.self,
            SavingsLedgerEntry.self,
            ImportMerchantRule.self,
            AssistantAliasRule.self,
            MarinaChatSession.self,
            IncomeSeries.self,
            Income.self
        ]
    }

    static var modelSchema: Schema {
        Schema(modelTypes)
    }

    #if DEBUG && !OFFSHORE_SCREENSHOTS
    private static func initializeDevelopmentCloudKitSchema() throws {
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: modelTypes) else {
            throw CocoaError(.persistentStoreInvalidType)
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }

        // Register the app's model without opening any of its regular stores.
        let description = NSPersistentStoreDescription(url: directory.appendingPathComponent("Schema.store"))
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
            containerIdentifier: cloudKitContainerIdentifier
        )
        description.shouldAddStoreAsynchronously = false

        let container = NSPersistentCloudKitContainer(name: "OffshoreSchema", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }

        let coordinator = container.persistentStoreCoordinator
        guard let store = coordinator.persistentStores.first else {
            throw CocoaError(.persistentStoreOpen)
        }
        defer { try? coordinator.remove(store) }

        try container.initializeCloudKitSchema()
    }
    #endif

    #if DEBUG
    static func makeScreenshotContainer() throws -> ModelContainer {
        let url = DebugScreenshotMode.storeURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let configuration = ModelConfiguration(
            DebugScreenshotMode.storeName,
            schema: modelSchema,
            url: url,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        StartupDiagnostics.log("opening requested screenshot store url=\(url.absoluteString)")
        let container = try ModelContainer(for: modelSchema, configurations: [configuration])
        StartupDiagnostics.logContainer(container)
        return container
    }
    #endif

    static func makeModelContainer(useICloud: Bool, debugStoreOverride: String? = nil, inMemoryOnly: Bool = false) -> ModelContainer {
        #if DEBUG
        StartupDiagnostics.log("container request useICloud=\(useICloud) debugStoreOverride=\(debugStoreOverride ?? "<none>") inMemoryOnly=\(inMemoryOnly)")
        if DebugScreenshotMode.isEnabled, !inMemoryOnly {
            do {
                return try ScreenshotStartupCoordinator.shared.requireContainer()
            } catch {
                // UI startup handles this error through the coordinator's error screen.
                // Nonthrowing legacy callers must never open a normal store instead.
                fatalError("Screenshot session is unavailable: \(error)")
            }
        }
        #endif
        do {
            let schema = modelSchema

            #if DEBUG
            if inMemoryOnly {
                let configuration = ModelConfiguration(
                    "UnitTests",
                    schema: schema,
                    isStoredInMemoryOnly: true,
                    cloudKitDatabase: .none
                )
                StartupDiagnostics.log("opening requested store name=\(configuration.name) url=\(configuration.url.absoluteString) inMemory=\(configuration.isStoredInMemoryOnly)")
                let container = try ModelContainer(for: schema, configurations: [configuration])
                StartupDiagnostics.logContainer(container)
                return container
            }
            #endif

            let appSupport = PersistentStoreLocation.directory(
                in: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            )
            try FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)

            let localStoreURL = appSupport.appendingPathComponent("Local.store")
            let cloudStoreURL = appSupport.appendingPathComponent("Cloud.store")

            #if DEBUG
            if let debugStoreOverride {
                let debugURL = appSupport.appendingPathComponent("\(debugStoreOverride).store")
                let configuration = ModelConfiguration(
                    debugStoreOverride,
                    schema: schema,
                    url: debugURL,
                    allowsSave: true,
                    cloudKitDatabase: .none
                )
                StartupDiagnostics.log("opening requested store name=\(configuration.name) url=\(configuration.url.absoluteString) inMemory=\(configuration.isStoredInMemoryOnly)")
                let container = try ModelContainer(for: schema, configurations: [configuration])
                StartupDiagnostics.logContainer(container)
                return container
            }
            #endif

            let configuration: ModelConfiguration

            if useICloud {
                #if DEBUG
                if UITestSupport.shouldUseLocalCloudStore {
                    let uiTestCloudStoreURL = appSupport.appendingPathComponent("UITestCloud.store")
                    configuration = ModelConfiguration(
                        "Cloud-UITests",
                        schema: schema,
                        url: uiTestCloudStoreURL,
                        allowsSave: true,
                        cloudKitDatabase: .none
                    )
                } else {
                    configuration = ModelConfiguration(
                        "Cloud",
                        schema: schema,
                        url: cloudStoreURL,
                        allowsSave: true,
                        cloudKitDatabase: .private(cloudKitContainerIdentifier)
                    )
                }
                #else
                configuration = ModelConfiguration(
                    "Cloud",
                    schema: schema,
                    url: cloudStoreURL,
                    allowsSave: true,
                    cloudKitDatabase: .private(cloudKitContainerIdentifier)
                )
                #endif
            } else {
                configuration = ModelConfiguration(
                    "Local",
                    schema: schema,
                    url: localStoreURL,
                    allowsSave: true,
                    cloudKitDatabase: .none
                )
            }

            #if DEBUG
            StartupDiagnostics.log("opening requested store name=\(configuration.name) url=\(configuration.url.absoluteString)")
            #endif
            let container = try ModelContainer(for: schema, configurations: [configuration])
            #if DEBUG
            StartupDiagnostics.logContainer(container)
            #endif
            return container

        } catch {
            #if DEBUG
            StartupDiagnostics.log("requested container failed error=\(String(reflecting: error)) details=\((error as NSError).userInfo)")
            #endif
            // Fallback local store (still needs a non-optional URL and CloudKitDatabase)
            let fallbackSchema = Schema([
                Workspace.self,
                Budget.self,
                BudgetCategoryLimit.self,
                Card.self,
                BudgetCardLink.self,
                BudgetPresetLink.self,
                Category.self,
                Preset.self,
                PlannedExpense.self,
                VariableExpense.self,
                AllocationAccount.self,
                ExpenseAllocation.self,
                AllocationSettlement.self,
                SavingsAccount.self,
                SavingsLedgerEntry.self,
                ImportMerchantRule.self,
                AssistantAliasRule.self,
                MarinaChatSession.self,
                IncomeSeries.self,
                Income.self
            ])

            let appSupport = PersistentStoreLocation.directory(
                in: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            )
            try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)

            let fallbackStoreURL = appSupport.appendingPathComponent("FallbackLocal.store")

            let fallbackConfiguration = ModelConfiguration(
                "FallbackLocal",
                schema: fallbackSchema,
                url: fallbackStoreURL,
                allowsSave: true,
                cloudKitDatabase: .none
            )

            #if DEBUG
            StartupDiagnostics.log("opening fallback store url=\(fallbackStoreURL.absoluteString)")
            #endif
            do {
                let container = try ModelContainer(for: fallbackSchema, configurations: [fallbackConfiguration])
                #if DEBUG
                StartupDiagnostics.logContainer(container)
                #endif
                return container
            } catch let fallbackError {
                #if DEBUG
                StartupDiagnostics.log("fallback container failed error=\(String(reflecting: fallbackError)) details=\((fallbackError as NSError).userInfo)")
                #endif
                fatalError("Failed to create SwiftData ModelContainer: \(error)")
            }
        }
    }

    // MARK: - DEBUG Screenshot Mode

    #if DEBUG
    private static var isScreenshotModeEnabled: Bool {
        DebugScreenshotMode.isEnabled
    }

    private static var isSeedResetRequested: Bool {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-resetSeed") { return true }
        return false
    }
    #endif
}

struct WindowSceneRootView: View {
    @Binding var modelContainer: ModelContainer
    let postBoardingTipsStore: PostBoardingTipsStore
    let initialSectionOverride: AppSection?

    @StateObject private var commandHub: AppCommandHub = Self.makeCommandHub()

    private static func makeCommandHub() -> AppCommandHub {
        #if targetEnvironment(macCatalyst)
        return AppCommandHub(policy: .enabled)
        #elseif canImport(UIKit)
        let policy: AppCommandHubPolicy = UIDevice.current.userInterfaceIdiom == .phone ? .disabled : .enabled
        return AppCommandHub(policy: policy)
        #else
        return AppCommandHub(policy: .enabled)
        #endif
    }

    private var shouldUseFocusedSceneObject: Bool {
        #if targetEnvironment(macCatalyst)
        return true
        #elseif canImport(UIKit)
        return UIDevice.current.userInterfaceIdiom != .phone
        #else
        return true
        #endif
    }

    var body: some View {
        let root = AppBootstrapRootView(
            modelContainer: $modelContainer,
            initialSectionOverride: initialSectionOverride
        )
        .modelContainer(modelContainer)
        .environment(\.appCommandHub, commandHub)
        .environment(postBoardingTipsStore)

        if shouldUseFocusedSceneObject {
            root.focusedSceneObject(commandHub)
        } else {
            root
        }
    }
}

enum TabFlickerDiagnostics {
    @MainActor
    static func beginWatch(
        reason: String,
        metadata: [String: String] = [:],
        duration: TimeInterval = 1.0
    ) {
        #if DEBUG && canImport(UIKit)
        MainThreadHitchMonitor.shared.beginWatch(reason: reason, metadata: metadata, duration: duration)
        #endif
    }

    @MainActor
    static func endWatch(reason: String) {
        #if DEBUG && canImport(UIKit)
        MainThreadHitchMonitor.shared.endWatch(reason: reason)
        #endif
    }

    @MainActor
    static func markEvent(_ message: String, metadata: [String: String] = [:]) {
        #if DEBUG && canImport(UIKit)
        MainThreadHitchMonitor.shared.markEvent(message, metadata: metadata)
        #endif
    }
}

#if DEBUG && canImport(UIKit)
@MainActor
private final class MainThreadHitchMonitor: NSObject {
    static let shared = MainThreadHitchMonitor()

    private struct Watch: Identifiable {
        let id = UUID()
        let reason: String
        let metadata: [String: String]
        let startedAtUptimeNs: UInt64
        let expiresAtUptimeNs: UInt64
    }

    private struct Event {
        let uptimeNs: UInt64
        let message: String
        let metadata: [String: String]
    }

    private enum Constants {
        static let enabledKey = "debug_tabFlickerDiagnosticsEnabled"
        static let verboseKey = "debug_tabFlickerVerboseEventsEnabled"
        static let warningThresholdMs = 50.0
        static let severeThresholdMs = 100.0
        static let duplicateHitchWindowNs: UInt64 = 400_000_000
        static let recentEventWindowNs: UInt64 = 2_000_000_000
        static let maxBufferedEvents = 30
    }

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?
    private var watches: [Watch] = []
    private var recentEvents: [Event] = []
    private var lastHitchPrintedAtUptimeNs: UInt64 = 0

    private var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: Constants.enabledKey)
    }

    private var isVerboseEnabled: Bool {
        UserDefaults.standard.bool(forKey: Constants.verboseKey)
    }

    func beginWatch(reason: String, metadata: [String: String], duration: TimeInterval) {
        guard isEnabled else { return }
        ensureDisplayLink()

        let now = DispatchTime.now().uptimeNanoseconds
        let expiresAt = now + UInt64(max(duration, 0) * 1_000_000_000)
        watches.removeAll { $0.reason == reason }
        watches.append(
            Watch(
                reason: reason,
                metadata: metadata,
                startedAtUptimeNs: now,
                expiresAtUptimeNs: expiresAt
            )
        )

        logEvent("watchBegin:\(reason)", metadata: metadata, now: now)
    }

    func endWatch(reason: String) {
        guard isEnabled else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        watches.removeAll { $0.reason == reason }
        logEvent("watchEnd:\(reason)", metadata: [:], now: now)
    }

    func markEvent(_ message: String, metadata: [String: String]) {
        guard isEnabled else { return }
        ensureDisplayLink()
        logEvent(message, metadata: metadata, now: DispatchTime.now().uptimeNanoseconds)
    }

    private func ensureDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(handleDisplayLinkTick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func logEvent(_ message: String, metadata: [String: String], now: UInt64) {
        recentEvents.append(Event(uptimeNs: now, message: message, metadata: metadata))
        if recentEvents.count > Constants.maxBufferedEvents {
            recentEvents.removeFirst(recentEvents.count - Constants.maxBufferedEvents)
        }

        if isVerboseEnabled {
            print("[TabFlickerTrace] event=\(message)\(formattedMetadata(metadata))")
        }
    }

    @objc
    private func handleDisplayLinkTick(_ link: CADisplayLink) {
        let now = DispatchTime.now().uptimeNanoseconds
        watches.removeAll { $0.expiresAtUptimeNs <= now }

        guard isEnabled else {
            displayLink?.invalidate()
            displayLink = nil
            lastTimestamp = nil
            return
        }

        guard let previousTimestamp = lastTimestamp else {
            lastTimestamp = link.timestamp
            return
        }

        lastTimestamp = link.timestamp
        guard watches.isEmpty == false else { return }

        let deltaSeconds = link.timestamp - previousTimestamp
        let deltaMs = deltaSeconds * 1_000
        guard deltaMs >= Constants.warningThresholdMs else { return }
        guard now - lastHitchPrintedAtUptimeNs >= Constants.duplicateHitchWindowNs else { return }
        lastHitchPrintedAtUptimeNs = now

        let expectedFrameSeconds = expectedFrameDuration(for: link)
        let droppedFrames = max(Int((deltaSeconds / expectedFrameSeconds).rounded()) - 1, 1)
        let severity = deltaMs >= Constants.severeThresholdMs ? "severe" : "warning"
        let activeReasons = watches.map(\.reason).sorted().joined(separator: ",")
        let mergedMetadata = mergedWatchMetadata()
        let hitchKind =
            activeReasons.contains("tabSelection") ||
            activeReasons.contains("sceneResume") ||
            activeReasons.contains("coldLaunch")
            ? "probableTabBarFlicker"
            : "mainThreadHitch"

        print(
            "[TabFlickerTrace] \(hitchKind) severity=\(severity) " +
            "deltaMs=\(String(format: "%.1f", deltaMs)) " +
            "droppedFrames=\(droppedFrames) watches=\(activeReasons)\(formattedMetadata(mergedMetadata))"
        )

        let recent = recentEvents.filter { now - $0.uptimeNs <= Constants.recentEventWindowNs }
        for event in recent {
            let ageMs = Double(now - event.uptimeNs) / 1_000_000
            print(
                "[TabFlickerTrace] recent ageMs=\(String(format: "%.1f", ageMs)) " +
                "event=\(event.message)\(formattedMetadata(event.metadata))"
            )
        }
    }

    private func expectedFrameDuration(for link: CADisplayLink) -> CFTimeInterval {
        let preferredDuration = link.targetTimestamp - link.timestamp
        if preferredDuration > 0 {
            return preferredDuration
        }

        let preferredFramesPerSecond = link.preferredFramesPerSecond > 0 ? link.preferredFramesPerSecond : 60
        return 1.0 / Double(preferredFramesPerSecond)
    }

    private func mergedWatchMetadata() -> [String: String] {
        var merged: [String: String] = [:]
        for watch in watches {
            for (key, value) in watch.metadata {
                merged[key] = value
            }
        }
        return merged
    }

    private func formattedMetadata(_ metadata: [String: String]) -> String {
        guard metadata.isEmpty == false else { return "" }
        let text = metadata
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: " ")
        return " " + text
    }
}
#endif
