//
//  SettingsNotificationsView.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/22/26.
//

import SwiftUI
import SwiftData

struct SettingsNotificationsView: View {

    let workspaceID: UUID

    // MARK: - Persisted Settings

    @AppStorage(ReminderPreferences.Key.enabled) private var notificationsEnabled: Bool = false
    @AppStorage(ReminderPreferences.Key.hour) private var reminderHour: Int = 20
    @AppStorage(ReminderPreferences.Key.minute) private var reminderMinute: Int = 0

    @AppStorage(ReminderPreferences.Key.daily) private var dailyExpenseReminderEnabled: Bool = false
    @AppStorage(ReminderPreferences.Key.income) private var plannedIncomeReminderEnabled: Bool = false
    @AppStorage(ReminderPreferences.Key.preset) private var presetDueReminderEnabled: Bool = false

    // MARK: - Local UI State

    @State private var isRequestingPermission = false
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var notificationService = LocalNotificationService()

    @Environment(\.modelContext) private var modelContext

    @State private var showingErrorAlert: Bool = false
    @State private var errorMessage: String = ""

    var body: some View {
        List {
            // MARK: - Permission

            Section("Scheduled Reminders") {
                Toggle("Send Scheduled Reminders", isOn: scheduledReminders)
                    .toggleStyle(.switch)
                    .accessibilityIdentifier("scheduledRemindersEnabled")
                    .tint(Color("AccentColor"))
                    .disabled(isRequestingPermission)

                Text("Controls Daily Expense, Planned Income, and Preset Expense Due reminders. Excursion Mode is managed separately.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                ReminderPermissionView(
                    notificationService: notificationService,
                    remindersEnabled: notificationsEnabled,
                    hasSelectedReminders: hasSelectedReminders
                )

                if hasSelectedReminders && notificationsEnabled && notificationService.authorizationState == .notDetermined {
                    Button("Allow Notifications", systemImage: "bell.badge") {
                        Task { await enableScheduledReminders() }
                    }
                    .disabled(isRequestingPermission)
                }
            }

            // MARK: - Reminder Time

            Section("Reminder Time") {
                HStack {
                    Text("Time")
                    Spacer()
                    PillTimePickerField(title: "Time", time: reminderTime)
                }
                .disabled(isRequestingPermission)

                Text("This time is shared by all reminders below.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            // MARK: - Expenses

            Section("Expenses") {
                Toggle("Daily Expense Reminder", isOn: $dailyExpenseReminderEnabled)
                    .toggleStyle(.switch)
                    .tint(Color("AccentColor"))
                    .disabled(isRequestingPermission)
                    .accessibilityIdentifier("dailyExpenseReminderEnabled")

                Text("A daily reminder to open the app and log variable expenses.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            // MARK: - Income

            Section("Income") {
                Toggle("Planned Income Reminder", isOn: $plannedIncomeReminderEnabled)
                    .toggleStyle(.switch)
                    .tint(Color("AccentColor"))
                    .disabled(isRequestingPermission)

                Text("A reminder to review income and confirm anything planned for today.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            // MARK: - Presets

            Section("Presets") {
                Toggle("Preset Expense Due Reminder", isOn: $presetDueReminderEnabled)
                    .toggleStyle(.switch)
                    .tint(Color("AccentColor"))
                    .disabled(isRequestingPermission)

                Text("A reminder to review presets that may be due today.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            // MARK: - Denied

            if notificationService.authorizationState == .denied {
                Section {
                    Button {
                        notificationService.openSystemSettings()
                    } label: {
                        Label("Open Settings", systemImage: "gearshape")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Notifications")
        .task { await notificationService.refreshAuthorizationStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await notificationService.refreshAuthorizationStatus() }
            }
        }
        .blocksAutomaticExpenseReview(while: showingErrorAlert)
        .alert("Notification Error", isPresented: $showingErrorAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage)
        }
    }

    // MARK: - Computed

    private var hasSelectedReminders: Bool {
        dailyExpenseReminderEnabled || plannedIncomeReminderEnabled || presetDueReminderEnabled
    }

    private var scheduledReminders: Binding<Bool> {
        Binding {
            notificationsEnabled
        } set: { enabled in
            if enabled {
                Task { await enableScheduledReminders() }
            } else {
                ReminderPreferences.disableScheduledReminders()
            }
        }
    }

    private var reminderTime: Binding<Date> {
        Binding {
            ReminderPreferences(hour: reminderHour, minute: reminderMinute).time
        } set: { date in
            let components = Calendar.current.dateComponents([.hour, .minute], from: date)
            reminderHour = components.hour ?? reminderHour
            reminderMinute = components.minute ?? reminderMinute
        }
    }

    // MARK: - Actions

    private func enableScheduledReminders() async {
        guard !isRequestingPermission else { return }
        ReminderPreferences.restorePausedTypes()
        guard ReminderPreferences.load().hasSelectedReminders else {
            notificationsEnabled = true
            return
        }
        let wasEnabled = notificationsEnabled
        isRequestingPermission = true
        defer { isRequestingPermission = false }
        do {
            await notificationService.refreshAuthorizationStatus()
            if notificationService.authorizationState == .notDetermined {
                _ = try await notificationService.requestAuthorization()
            }
            guard notificationsEnabled == wasEnabled else { return }
            guard notificationService.isAuthorized else {
                errorMessage = String(localized: "Notifications are not allowed. Your reminder choices are saved. You can allow notifications in System Settings.")
                showingErrorAlert = true
                return
            }
            guard ReminderPreferences.load().hasSelectedReminders else { return }
            notificationsEnabled = true
            await syncSchedulesIfPossible()
        } catch {
            errorMessage = error.localizedDescription
            showingErrorAlert = true
        }
    }

    private func syncSchedulesIfPossible() async {
        do {
            try await notificationService.syncReminders(
                modelContext: modelContext, workspaceID: workspaceID,
                preferences: ReminderPreferences.load()
            )
        } catch {
            errorMessage = error.localizedDescription
            showingErrorAlert = true
        }
    }
}

#Preview("Notifications") {
    NavigationStack { SettingsNotificationsView(workspaceID: UUID()) }
}
