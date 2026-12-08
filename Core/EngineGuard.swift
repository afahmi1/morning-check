import Foundation

/// Keeps an unexpected failure inside the iOS scoring code from breaking the rest of the app.
/// A run that never finishes (for example a crash) is counted at the next start; after two in a
/// row the calculation pauses until the app build or iOS version changes.
public enum EngineGuard {
    public static let maximumUnfinishedRuns = 2
    private static let inFlight = "scoreEngineInFlight"
    private static let unfinished = "scoreEngineUnfinishedRuns"
    private static let stampKey = "scoreEngineStamp"

    /// Call immediately before running. Returns false while the calculation is paused.
    public static func begin(in defaults: UserDefaults, stamp: String) -> Bool {
        if defaults.string(forKey: stampKey) != stamp {
            defaults.set(stamp, forKey: stampKey)
            defaults.set(false, forKey: inFlight)
            defaults.set(0, forKey: unfinished)
        }
        if defaults.bool(forKey: inFlight) {
            defaults.set(defaults.integer(forKey: unfinished) + 1, forKey: unfinished)
            defaults.set(false, forKey: inFlight)
        }
        guard defaults.integer(forKey: unfinished) < maximumUnfinishedRuns else { return false }
        defaults.set(true, forKey: inFlight)
        defaults.synchronize()
        return true
    }

    /// Call when a run returns, whatever its result.
    public static func finish(in defaults: UserDefaults) {
        defaults.set(false, forKey: inFlight)
        defaults.set(0, forKey: unfinished)
    }

    public static func isPaused(in defaults: UserDefaults, stamp: String) -> Bool {
        defaults.string(forKey: stampKey) == stamp && !defaults.bool(forKey: inFlight)
            && defaults.integer(forKey: unfinished) >= maximumUnfinishedRuns
    }
}
