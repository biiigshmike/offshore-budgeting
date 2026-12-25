import SwiftUI

/// First-run screens that run *before* any SwiftData views are created.
/// This allows choosing the data source without requiring an app restart.
struct OnboardingStartGateView: View {

    let onChooseDataSource: (Bool) -> Void

    @AppStorage("onboarding_didPressGetStarted") private var didPressGetStarted: Bool = false
    @AppStorage(OnboardingResetService.historyChoiceKey) private var historyChoice = OnboardingHistoryChoice.unselected

    @State private var path: [Route] = []
    @State private var showingICloudUnavailable: Bool = false
    @Environment(\.allowsBetaHistoryImports) private var allowsBetaHistoryImports
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Drives the “wake up” motion when transitioning away.
    @State private var isExitingWelcome: Bool = false

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { proxy in
                let layout = OnboardingLayoutProfile.resolve(
                    containerWidth: proxy.size.width,
                    horizontalSizeClass: horizontalSizeClass,
                    dynamicTypeSize: dynamicTypeSize
                )

                welcomeScreen(layout: layout)
                    .navigationDestination(for: Route.self) { route in
                        switch route {
                        case .historyChoice:
                            if allowsBetaHistoryImports {
                                historyChoiceScreen
                            } else {
                                dataSourceScreen
                            }
                        case .dataSource:
                            dataSourceScreen
                        }
                    }
            }
        }
        .onAppear {
            if didPressGetStarted, path.isEmpty {
                if allowsBetaHistoryImports {
                    path = historyChoice == .unselected ? [.historyChoice] : [.historyChoice, .dataSource]
                } else {
                    path = [.dataSource]
                }
            }
        }
        .alert("iCloud Unavailable", isPresented: $showingICloudUnavailable) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("To use iCloud sync, sign in to iCloud in the Settings app, then return here and try again.")
        }
    }

    // MARK: - Screens

    private func welcomeScreen(layout: OnboardingLayoutProfile) -> some View {
        ZStack {
            WaveBackdrop(isExiting: isExitingWelcome)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 14) {
                Spacer(minLength: 8)

                Image(systemName: "sailboat.fill")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(.tint)

                Text("Welcome to Offshore!")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(.primary)

                Text("A private, manual-first way to plan your money.\nNo bank connections or accounts required.")
                    .font(.title)
                    .foregroundStyle(.secondary)

                Spacer(minLength: 0)

                if #available(iOS 26.0, *) {
                    Button {
                        beginWelcomeExitThenNavigate()
                    } label: {
                        Text("Get Started")
                            .font(.headline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .glassProminentButtonStyleCompat()
                    .tint(.accentColor)
                } else {
                    Button {
                        beginWelcomeExitThenNavigate()
                    } label: {
                        Text("Get Started")
                            .font(.headline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.accentColor)
                }
            }
            .padding(.horizontal, layout.horizontalPadding)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationBarBackButtonHidden(true)
    }

    private var historyChoiceScreen: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Text("How would you like to start?")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)

                    Text("Start fresh or bring your transaction history from another budgeting app, CSV reports, or PDF statements.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section {
                historyChoiceButton("Start fresh", systemImage: "doc", choice: .startFresh)
                    .accessibilityIdentifier("onboarding.history.startFresh")
            }

            Section("Bring Your History") {
                historyChoiceButton("YNAB", systemImage: "tray.and.arrow.down", choice: .ynab)
                    .accessibilityIdentifier("onboarding.history.ynab")
                historyChoiceButton("Copilot Money", systemImage: "tray.and.arrow.down", choice: .copilot)
                    .accessibilityIdentifier("onboarding.history.copilot")
                historyChoiceButton("Rocket Money", systemImage: "tray.and.arrow.down", choice: .rocketMoney)
                    .accessibilityIdentifier("onboarding.history.rocketMoney")
                historyChoiceButton("CSV and PDF Statements", systemImage: "doc.on.doc", choice: .statements)
                    .accessibilityIdentifier("onboarding.history.statements")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Get Started")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
    }

    private func historyChoiceButton(
        _ title: LocalizedStringKey,
        systemImage: String,
        choice: OnboardingHistoryChoice
    ) -> some View {
        Button {
            guard allowsBetaHistoryImports else { return }
            historyChoice = choice
            path.append(.dataSource)
        } label: {
            HStack {
                Label(title, systemImage: systemImage)
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
    }

    private var dataSourceScreen: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Image(systemName: "externaldrive")
                        .font(.largeTitle)
                        .imageScale(.large)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)

                    Text("Where should Offshore save your data?")
                        .font(.title2.bold())
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("onboarding.storageHeading")

                    Text("Keep your data on this device, or sync it with iCloud. You can switch later from Manage Workspaces.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.center)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, alignment: .center)
                .listRowBackground(Color.clear)
            }

            Section("Storage") {
                Button {
                    onChooseDataSource(false)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "iphone")
                            .foregroundStyle(.tint)
                        Text("On Device")
                        Spacer()
                    }
                }

                Button {
                    handleICloudTapped()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "icloud")
                            .foregroundStyle(.tint)
                        Text("iCloud")
                        Spacer()
                    }
                }
            }

            Section {
                Text("On Device stores data only on this device. iCloud syncs across devices signed into the same Apple ID.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Get Started")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Actions

    private var isICloudAvailable: Bool {
        #if DEBUG
        if UITestSupport.shouldForceICloudAvailable {
            return true
        }
        #endif
        return FileManager.default.ubiquityIdentityToken != nil
    }

    private func handleICloudTapped() {
        guard isICloudAvailable else {
            showingICloudUnavailable = true
            return
        }
        onChooseDataSource(true)
    }

    private func beginWelcomeExitThenNavigate() {
        historyChoice = .unselected
        didPressGetStarted = true

        withAnimation(.easeInOut(duration: 0.55)) {
            isExitingWelcome = true
        }

        // Give the background a moment to “wake up” before navigation pushes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            path = allowsBetaHistoryImports ? [.historyChoice] : [.dataSource]
        }
    }
}

private enum Route: Hashable {
    case historyChoice
    case dataSource
}
