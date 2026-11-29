import AppIntents
import Foundation

struct MorningCheckFromAlert: AppIntent {
    static let title: LocalizedStringResource = "Sleep Score Alert (Retired)"
    static let description = IntentDescription("Legacy compatibility action. Notification-based score capture has been retired. This action does not read, save, or prompt. Disable the old Sleep Score automation in Shortcuts.")
    static let openAppWhenRun = false

    @Parameter(title: "Sleep Score notification text") var notificationText: String?
    @Parameter(title: "Notification received at") var receivedAt: Date?
    @Parameter(title: "Notification title") var notificationTitle: String?
    @Parameter(title: "Notification app") var notificationApp: String?

    func perform() async throws -> some IntentResult {
        // Keep the existing intent and parameter identities so saved automations do not break.
        // Do not access the log or Health, queue a reminder, or produce a result dialog.
        return .result()
    }
}

struct MorningCheckShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: MorningCheckFromAlert(),
                    phrases: ["Check in from a sleep alert with \(.applicationName)"],
                    shortTitle: "Sleep Alert (Retired)", systemImageName: "sun.horizon")
    }
}
