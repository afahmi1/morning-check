import Foundation

/// Retire the notification workaround without deleting ratings, scores or sleep-stage settings.
public enum CaptureConfiguration {
    public static let promptModes: [PromptMode] = [.off, .sleepData]

    public static func needsSleepActivation(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: "sleepPromptNeedsActivation")
    }

    public static func requireSleepActivation(in defaults: UserDefaults) {
        defaults.set(true, forKey: "sleepPromptNeedsActivation")
    }

    /// Only call after explicit successful activation, or an explicit manual-only selection.
    public static func completePromptSelection(_ mode: PromptMode, in defaults: UserDefaults) {
        guard promptModes.contains(mode) else { return }
        defaults.set(mode.rawValue, forKey: "morningPromptMode")
        defaults.set(false, forKey: "sleepPromptNeedsActivation")
    }

    @discardableResult
    public static func retireNotificationCapture(in defaults: UserDefaults) -> PromptMode {
        let previous = PromptMode(rawValue: defaults.string(forKey: "morningPromptMode") ?? "") ?? .off
        let supported: PromptMode = previous.accepts(.watchSleep) ? .sleepData : .off
        // Mapping a raw value is not activation. Preserve this flag on every later launch.
        if previous == .appleAlert { requireSleepActivation(in: defaults) }
        defaults.set(supported.rawValue, forKey: "morningPromptMode")
        defaults.set(false, forKey: "automaticAlertScores")
        defaults.removeObject(forKey: "lastAlertImportOutcome")
        defaults.removeObject(forKey: "lastAlertImportCheck")
        return supported
    }
}
