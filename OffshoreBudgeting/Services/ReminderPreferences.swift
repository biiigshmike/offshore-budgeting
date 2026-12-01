import Foundation

/// Device-local reminder choices. Reading preferences never opts an existing user in.
struct ReminderPreferences: Equatable {
    // Matches the master switch's FalseValue in Notifications.plist.
    private static let disableAllRequest = "disableAll"

    enum Key {
        static let enabled = "notifications_enabled"
        static let hour = "notifications_reminderHour"
        static let minute = "notifications_reminderMinute"
        static let daily = "notifications_dailyExpenseReminderEnabled"
        static let income = "notifications_plannedIncomeReminderEnabled"
        static let preset = "notifications_presetDueReminderEnabled"
        static let configured = "notifications_remindersConfigured"
        static let pausedTypes = "notifications_pausedReminderTypes"
    }

    private static let typeKeys = [Key.daily, Key.income, Key.preset]

    var enabled = false
    var daily = false
    var income = false
    var preset = false
    var hour = 20
    var minute = 0

    var hasSelectedReminders: Bool { daily || income || preset }

    static func disableScheduledReminders(in defaults: UserDefaults = .standard) {
        defaults.set(disableAllRequest, forKey: Key.enabled)
        applyMasterSetting(in: defaults)
    }

    static func applyMasterSetting(in defaults: UserDefaults = .standard) {
        if defaults.bool(forKey: Key.enabled) {
            restorePausedTypes(in: defaults)
            return
        }
        // Ordinary false values also represent setup choices made before permission is granted.
        guard defaults.string(forKey: Key.enabled) == disableAllRequest else { return }
        if defaults.stringArray(forKey: Key.pausedTypes) == nil {
            let selectedTypes = typeKeys.filter { defaults.bool(forKey: $0) }
            defaults.set(selectedTypes, forKey: Key.pausedTypes)
        }
        for key in typeKeys {
            defaults.set(false, forKey: key)
        }
        defaults.set(false, forKey: Key.enabled)
    }

    static func restorePausedTypes(in defaults: UserDefaults = .standard) {
        guard let pausedTypes = defaults.stringArray(forKey: Key.pausedTypes) else { return }
        if !typeKeys.contains(where: { defaults.bool(forKey: $0) }) {
            for key in typeKeys where pausedTypes.contains(key) {
                defaults.set(true, forKey: key)
            }
        }
        defaults.removeObject(forKey: Key.pausedTypes)
    }

    static func load(from defaults: UserDefaults = .standard) -> Self {
        Self(
            enabled: defaults.bool(forKey: Key.enabled),
            daily: defaults.bool(forKey: Key.daily),
            income: defaults.bool(forKey: Key.income),
            preset: defaults.bool(forKey: Key.preset),
            hour: defaults.object(forKey: Key.hour) as? Int ?? 20,
            minute: defaults.object(forKey: Key.minute) as? Int ?? 0
        )
    }

    /// Defaults apply only to an unsaved setup draft, never to live scheduling.
    static func setupDraft(from defaults: UserDefaults = .standard) -> Self {
        var preferences = load(from: defaults)
        let hasSavedChoices = defaults.bool(forKey: Key.configured)
            || typeKeys.contains { defaults.object(forKey: $0) != nil }
        if !hasSavedChoices {
            preferences.daily = true
            preferences.income = true
            preferences.preset = true
        }
        return preferences
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: Key.pausedTypes)
        defaults.set(daily, forKey: Key.daily)
        defaults.set(income, forKey: Key.income)
        defaults.set(preset, forKey: Key.preset)
        defaults.set(hour, forKey: Key.hour)
        defaults.set(minute, forKey: Key.minute)
        defaults.set(enabled, forKey: Key.enabled)
        defaults.set(true, forKey: Key.configured)
    }

    var time: Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    mutating func setTime(_ date: Date) {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        hour = parts.hour ?? hour
        minute = parts.minute ?? minute
    }
}
