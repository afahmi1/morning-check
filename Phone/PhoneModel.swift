import Combine
import Foundation
import MorningCheckCore
import UIKit
import UserNotifications
import WatchConnectivity

struct PhoneDisk: Codable {
    var diary = Diary()
    var lastPromptDay: String?
    var pendingPromptDay: String?
    var discardedThrough: Date?
}

extension PromptMode {
    var title: String {
        switch self {
        case .off: "Manual only"
        case .sleepData: "When Watch sleep data arrives"
        case .appleAlert: "Apple Sleep Score alert experiment"
        case .either: "Watch sleep or iPhone alert"
        }
    }
}

extension PromptOutcome {
    var description: String {
        switch self {
        case .off: "That prompt source is off in DayBreak."
        case .stale: "Outside today’s check-in window."
        case .alreadyRated: "You’ve already rated this morning."
        case .alreadyQueued: "A check-in was already queued for today."
        case .logUnavailable: "DayBreak couldn’t access its local log."
        case .logErased: "The iPhone log was erased today. No reminder will be sent for this date."
        case .submissionUncertain: "DayBreak can’t tell if iOS accepted an earlier request. It won’t retry today to avoid a duplicate."
        case .healthLocked: "Couldn't read Health while locked. DayBreak rechecks when it can run after unlock."
        case .healthUnavailable: "Health data is unavailable on this device."
        case .sleepNotReady: "No recent qualifying Watch sleep was readable."
        case .healthReadFailed: "Couldn't read Watch sleep. Check DayBreak’s Sleep access in Health."
        case .notificationsOff: "iOS hasn't allowed DayBreak notifications."
        case .queued: "iOS accepted the check-in request. That doesn’t confirm a banner appeared."
        case .queueFailed: "iOS couldn't queue the check-in. Try the notification test."
        }
    }
}

enum StageReadState: Equatable {
    case reading, missing, unavailable(PromptOutcome), saveFailed
}

@MainActor
final class PhoneModel: NSObject, ObservableObject {
    static let shared = PhoneModel()
    @Published private(set) var disk = PhoneDisk()
    @Published private(set) var mode: PromptMode
    @Published private(set) var needsSleepActivation: Bool

    @Published private(set) var appearance: DayBreakAppearance
    @Published private(set) var promptStatus = ""
    @Published private(set) var promptChecks = PromptChecks()
    @Published private(set) var promptChecksUnavailable = false
    @Published private(set) var storageError: String?
    @Published private(set) var showCheckIn = 0
    @Published private(set) var wakeStagesEnabled: Bool

    @Published private(set) var stageAccessInProgress = false
    @Published private(set) var stageAccessMessage: String?
    @Published private(set) var stageReads: [String: StageReadState] = [:]
    @Published private(set) var automaticScoresEnabled: Bool
    @Published private(set) var automaticScoreStatus = ""

    private let file: LocalFile<PhoneDisk>?
    private let stageTestFixture: Bool
    private let appearanceDefaults: UserDefaults?
    private let promptCheckFile = LocalFile<PromptChecks>(name: "prompt-checks.json")
    private let signal = SleepSignal()
    private let promptQueue = PromptSubmissionQueue()
    private var promptCheckJournal = PromptCheckJournal()
    private var started = false
    private var changingMode = false
    private var promptConfiguration = UUID()
    private var queuedInSession: String?
    private var sendingPromptDays = Set<String>()
    private var evaluatingSleep = false
    private var recheckSleep = false
    private var mayWrite = true
    private var stageConfiguration = UUID()
    private var readingStageDays = Set<String>()
    private var retryStageDays = Set<String>()
    private var refreshingScores = false
    private var recheckScores = false

    override private init() {
        #if DEBUG
        let isolated = ProcessInfo.processInfo.arguments.contains("-isolated-ui-test")
        let testDefaults = ProcessInfo.processInfo.environment["DAYBREAK_TEST_APPEARANCE_SUITE"]
            .flatMap(UserDefaults.init(suiteName:))
        let useStageFixture = isolated && ProcessInfo.processInfo.arguments.contains("-wake-stage-test-fixture")
        #else
        let isolated = false
        let testDefaults: UserDefaults? = nil
        let useStageFixture = false
        #endif
        file = isolated ? nil : LocalFile(name: "phone.json")
        appearanceDefaults = isolated ? testDefaults : .standard
        appearance = DayBreakAppearance.load(from: appearanceDefaults)
        mode = isolated ? .off : CaptureConfiguration.retireNotificationCapture(in: .standard)
        needsSleepActivation = isolated ? false : CaptureConfiguration.needsSleepActivation(in: .standard)
        stageTestFixture = useStageFixture
        wakeStagesEnabled = isolated ? useStageFixture : UserDefaults.standard.bool(forKey: "logWakeStage")
        automaticScoresEnabled = isolated ? false : UserDefaults.standard.object(forKey: Self.automaticScoreKey) as? Bool ?? true

        super.init()
        #if DEBUG
        if isolated, ProcessInfo.processInfo.arguments.contains("-pending-sleep-activation-test-fixture") {
            // Technical in-memory configuration fixture only; no diary or Health readings.
            mode = .off
            needsSleepActivation = true
        }
        #endif
    }

    func start() {
        guard !started else { return }
        started = true
        loadDiary()
        #if DEBUG
        if file == nil, ProcessInfo.processInfo.arguments.contains("-appearance-review-fixture") {
            // Hypothetical mornings for design review and UI tests, in the isolated in-memory diary only.
            let examples: [(Restedness, Int?, SleepStage?)] = [
                (.slightly, 100, .core), (.notAtAll, 94, .core), (.somewhat, 52, .core), (.veryWell, 72, .rem), (.well, nil, .rem),
                (.somewhat, 81, .core), (.well, 88, .rem), (.somewhat, 64, .deep), (.slightly, 70, .deep), (.well, 90, .core),
                (.veryWell, 92, .rem), (.somewhat, nil, nil), (.well, 77, nil), (.somewhat, 85, .rem)
            ]
            var fixture = PhoneDisk()
            for (offset, sample) in examples.enumerated() {
                let date = Date(timeIntervalSince1970: 1_784_640_000 + Double(offset * 86_400))
                let rating = Rating(sample.0, at: date, source: .phone)
                fixture.diary.record(rating)
                if let value = sample.1, let score = Score(value, source: .manual) {
                    fixture.diary.confirm(score, on: rating.wakeDay)
                }
                if let last = sample.2 {
                    let night = SleepInterval(start: date.addingTimeInterval(-8 * 3600), end: date.addingTimeInterval(-600), stage: last)
                    if let stage = SleepWindow.wakeStage(in: [night], for: rating) { fixture.diary.attach(stage, to: rating) }
                }
            }
            disk = fixture
        }
        #endif
        #if DEBUG
        if file == nil, ProcessInfo.processInfo.arguments.contains("-automatic-alert-score-test-fixture") {
            // Legacy automatic-score boundary fixture, in the isolated in-memory diary only.
            if let score = Score(100, source: .automaticNotification) {
                _ = disk.diary.importAutomatically(score, on: WakeDay.key(.now))
            }
        }
        #endif
        #if DEBUG
        if file == nil, ProcessInfo.processInfo.arguments.contains("-engine-score-test-fixture") {
            // Synthetic boundary value in the isolated in-memory diary only; no Health reading and no engine call.
            if let score = Score(100, source: .appleEngine) {
                _ = disk.diary.importComputed(score, on: WakeDay.key(.now))
            }
        }
        #endif
        guard file != nil else { return }
        syncPromptChecks()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        PromptStyle.register()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
        updateSleepObserver()
        if needsSleepScores {
            // Registration is kept by iOS; repeating it at launch is the documented pattern.
            Task { try? await signal.enableDelivery() }
        } else if automaticScoresEnabled {
            automaticScoreStatus = Self.engineMissing
        }
        if ProcessInfo.processInfo.arguments.contains("-engine-self-check") {
            Task { await writeEngineSelfCheck() }
        }
    }

    private func requireSleepActivation() {
        mode = .off
        needsSleepActivation = true
        UserDefaults.standard.set(PromptMode.off.rawValue, forKey: "morningPromptMode")
        CaptureConfiguration.requireSleepActivation(in: .standard)
        updateSleepObserver()
    }

    private func loadDiary() {
        guard let file else { return }
        do {
            disk = try file.load() ?? PhoneDisk()
            mayWrite = true
            storageError = nil
        } catch {
            mayWrite = false
            storageError = "The log couldn’t open. Existing data was not overwritten."
        }
    }

    func refreshHealthData() async {
        if !mayWrite { loadDiary() }
        if promptChecksUnavailable { syncPromptChecks() }
        await evaluateSleep()
        await refreshRecentWakeStages()
        await refreshAutomaticScores()
    }

    func changeAppearance(to next: DayBreakAppearance) {
        guard next != appearance else { return }
        appearance = next
        next.save(to: appearanceDefaults)
        syncAppearance()
    }

    func syncAppearance() {
        guard file != nil, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        var context = session.applicationContext
        context[PeerKey.appearance] = appearance.payload
        // This is the latest state, not an event. WatchConnectivity queues it for an offline Watch.
        // If unavailable, retry on activation, Watch state change or next foreground.
        try? session.updateApplicationContext(context)
    }

    func changePromptMode(to next: PromptMode) async {
        guard CaptureConfiguration.promptModes.contains(next) else { return }
        guard file != nil, !changingMode else { return }
        changingMode = true
        promptConfiguration = UUID()
        defer { changingMode = false }
        if next == .off {
            mode = .off
            needsSleepActivation = false
            CaptureConfiguration.completePromptSelection(.off, in: .standard)
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            updateSleepObserver()
            if !needsSleepScores { try? await signal.disableDelivery() }
            promptStatus = "Automatic prompts off."
            return
        }
        requireSleepActivation()
        do {
            guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
                promptStatus = "Notifications are off. Watch sleep prompts remain paused; allow notifications and use Set up Watch sleep prompts to retry."; return
            }
            guard signal.isAvailable else { promptStatus = "Health data is unavailable on this device. Watch sleep prompts remain paused."; return }
            try await signal.authorize()
            try await signal.enableDelivery()
            mode = next
            needsSleepActivation = false
            CaptureConfiguration.completePromptSelection(next, in: .standard)
            updateSleepObserver()
            promptStatus = "Background sleep updates registered. Sleep read access is managed in Health; registration doesn’t confirm access."
            await evaluateSleep()
        } catch { promptStatus = "Couldn’t enable Watch sleep prompts. Use Set up Watch sleep prompts to retry, check permissions, or select Manual only." }
    }

    private func updateSleepObserver() {
        guard (mode.accepts(.watchSleep) && !needsSleepActivation) || wakeStagesEnabled || needsSleepScores else { signal.stop(); return }
        signal.start { [weak self] failure in
            guard let self else { return }
            if let failure {
                let day = WakeDay.key(.now)
                guard self.blocked(.watchSleep, day: day) == nil else { return }
                self.recordCheck(failure, for: .watchSleep)
            } else {
                await self.evaluateSleep()
                await self.refreshRecentWakeStages()
                await self.refreshAutomaticScores()
            }
        }
    }

    func evaluateSleep() async {
        guard file != nil, mode.accepts(.watchSleep), !needsSleepActivation else { return }
        if evaluatingSleep { recheckSleep = true; return }
        evaluatingSleep = true
        defer { evaluatingSleep = false }
        repeat {
            recheckSleep = false
            let now = Date.now
            let day = WakeDay.key(now)
            if let reason = blocked(.watchSleep, day: day, now: now) {
                if reason == .submissionUncertain || reason == .logUnavailable { recordCheck(reason, for: .watchSleep) }
                return
            }
            let eraseCutoff = disk.discardedThrough
            let configuration = promptConfiguration
            let reading = await signal.readRecentNight(now: now)
            // A stale result must not discard a new unlock or observer event.
            guard configuration == promptConfiguration, eraseCutoff == disk.discardedThrough,
                  blocked(.watchSleep, day: day) == nil else { continue }
            let outcome: PromptOutcome
            switch reading {
            case .session(let end) where WakeDay.key(end) == day:
                outcome = await notify(on: day, from: .watchSleep, signalAt: end, eraseCutoff: eraseCutoff, configuration: configuration)
            case .session: outcome = .sleepNotReady
            case .notReady(let reason): outcome = reason
            }
            if configuration == promptConfiguration, eraseCutoff == disk.discardedThrough { recordCheck(outcome, for: .watchSleep) }
        } while recheckSleep
    }

    func sendTestReminder() async {
        guard file != nil else { return }
        do {
            guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
                promptStatus = "Allow notifications to run the routing test."; return
            }
            let content = UNMutableNotificationContent()
            content.title = "DayBreak test"
            content.body = "Notification routing test. Nothing will be logged."
            content.sound = .default
            let request = UNNotificationRequest(identifier: "morning-check-test", content: content,
                                                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 12, repeats: false))
            try await UNUserNotificationCenter.current().add(request)
            promptStatus = "Test set for 12 seconds. Lock your iPhone and keep the Watch unlocked."
        } catch { promptStatus = "Couldn’t schedule the test." }
    }

    private func blocked(_ source: PromptSource, day: String, now: Date = .now) -> PromptOutcome? {
        if source == .watchSleep, needsSleepActivation { return .off }
        return PromptPolicy.blocked(source, mode: mode, day: day, currentDay: WakeDay.key(now),
                             alreadyRated: disk.diary[day]?.rating != nil,
                             lastQueuedDay: queuedInSession == day ? day : disk.lastPromptDay, storageAvailable: mayWrite,
                             unresolvedDay: sendingPromptDays.contains(day) ? nil : disk.pendingPromptDay,
                             erasedToday: disk.discardedThrough.map { WakeDay.key($0) } == day)
    }

    private func recordCheck(_ outcome: PromptOutcome, for source: PromptSource) {
        guard file != nil, mode.accepts(source) || outcome == .queued, outcome != .off else { return }
        promptCheckJournal.record(outcome, for: source, at: .now)
        syncPromptChecks()
    }

    private func syncPromptChecks() {
        guard file != nil else { return }
        let checkFile = promptCheckFile
        do {
            try promptCheckJournal.sync(load: checkFile.load, save: checkFile.save)
            promptChecksUnavailable = false
        } catch {
            promptChecksUnavailable = true
        }
        promptChecks = promptCheckJournal.checks
    }

    private func notify(on day: String, from source: PromptSource, signalAt: Date, eraseCutoff: Date?, configuration: UUID) async -> PromptOutcome {
        let revalidate: @MainActor @Sendable () -> PromptOutcome? = {
            let now = Date.now
            guard configuration == self.promptConfiguration, eraseCutoff == self.disk.discardedThrough,
                  PromptPolicy.eligibleDay(for: source, signalAt: signalAt, now: now) == day else { return .stale }
            return self.blocked(source, day: day, now: now)
        }
        return await promptQueue.attempt(on: day, revalidate: revalidate) {
            await self.submitPrompt(on: day, eraseCutoff: eraseCutoff, revalidate: revalidate)
        }
    }

    private func submitPrompt(on day: String, eraseCutoff: Date?, revalidate: @MainActor @Sendable () -> PromptOutcome?) async -> PromptOutcome {
        let content = UNMutableNotificationContent()
        content.title = "DayBreak"
        content.body = "How rested do you feel?"
        content.categoryIdentifier = PromptStyle.category
        content.sound = .default
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if let reason = revalidate() { return reason }
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return .notificationsOff }
        return await PromptTransaction.submit(revalidate: revalidate, reserve: {
            var next = disk
            next.pendingPromptDay = day
            guard save(next) else { return false }
            // Other enabled routes can wait on this in-process request instead of treating it as interrupted.
            sendingPromptDays.insert(day)
            return true
        }, send: {
            try await center.add(UNNotificationRequest(identifier: "morning-\(day)", content: content, trigger: nil))
        }, finalize: { accepted in
            let cancel = accepted && revalidate() != nil
            defer {
                sendingPromptDays.remove(day)
                // An immediate banner might already have appeared before we can remove it.
                if cancel { cancelPrompt(on: day) }
            }
            guard eraseCutoff == disk.discardedThrough, disk.pendingPromptDay == day else { return }
            var next = disk
            next.pendingPromptDay = nil
            if accepted, day == WakeDay.key(.now) {
                queuedInSession = day
                next.lastPromptDay = day
            }
            // On a failed write, the durable reservation still blocks a duplicate after relaunch.
            _ = save(next)
        })
    }

    @discardableResult
    func recordPhoneRating(_ value: Restedness) -> Bool {
        receive(Rating(value, source: .phone))
    }

    @discardableResult
    private func receive(_ rating: Rating) -> Bool {
        guard rating.isConsistent, rating.reportedAt <= Date.now.addingTimeInterval(24 * 3600) else { return false }
        if let cutoff = disk.discardedThrough, rating.reportedAt <= cutoff { return true }
        var next = disk
        guard next.diary.record(rating) else { return mayWrite }
        guard save(next) else { return false }
        cancelPrompt(on: rating.wakeDay)
        if wakeStagesEnabled { Task { await self.refreshWakeStage(on: rating.wakeDay) } }
        return true
    }

    @discardableResult
    func confirmScore(_ score: Score, day: String) -> Bool {
        var next = disk
        guard next.diary.confirm(score, on: day) else { return false }
        return save(next)
    }

    func clearScore(day: String) {
        var next = disk
        next.diary.clearScores(on: day)
        _ = save(next)
    }

    func eraseDiary() {
        let next = PhoneDisk(diary: Diary(), discardedThrough: .now)
        guard save(next) else { return }
        queuedInSession = nil
        stageReads.removeAll()
        retryStageDays.removeAll()
        promptCheckJournal.clear()
        syncPromptChecks()
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    private func cancelPrompt(on day: String) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["morning-\(day)"])
        center.removeDeliveredNotifications(withIdentifiers: ["morning-\(day)"])
    }

    private func save(_ next: PhoneDisk) -> Bool {
        guard mayWrite else { return false }
        do {
            try file?.save(next)
            disk = next
            storageError = nil
            return true
        } catch {
            storageError = "Couldn’t save locally. Please try again."
            return false
        }
    }

    nonisolated private static func rating(in payload: [String: Any]) -> Rating? {
        guard let content = payload[PeerKey.rating] as? Data, content.count <= 4096,
              let rating = try? JSONDecoder().decode(Rating.self, from: content), rating.source == .watch else { return nil }
        return rating
    }
}

struct EngineSelfCheck: Codable {
    struct Day: Codable {
        let day: String
        let calculated: Int?
        let components: [String: Int]?
        let saved: Int?
        let savedSource: String?
    }

    var generatedAt = Date.now
    var build = ""
    var system = ""
    var engineAvailable = false
    var missingSymbols: [String] = []
    var summarySurface = false
    var algorithmVersion: Int?
    var reading = ""
    var sampleCount = 0
    var lastSampleEnd: Date?
    var days: [Day] = []
}

extension PhoneModel {
    static let automaticScoreKey = "automaticSleepScore"
    private static let engineScoredDays = 14
    private static let engineLookbackDays = 30
    private static let engineMissing = "This iOS version doesn’t include the Sleep Score code DayBreak uses. Type the score or read a screenshot instead."
    private static let enginePaused = "Automatic calculation is paused after an unexpected failure. It retries after the next DayBreak or iOS update. Type the score or read a screenshot instead."
    private static var engineStamp: String {
        "\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?")|\(ProcessInfo.processInfo.operatingSystemVersionString)"
    }

    /// Runs the iOS scoring code behind the failure guard. Nil means the calculation is paused.
    private func guardedScores(samples: [SleepSampleRecord], through now: Date, scoredDays: Int, zone: TimeZone = .current) -> [AppleScoreEngine.Result]? {
        guard EngineGuard.begin(in: .standard, stamp: Self.engineStamp) else { return nil }
        defer { EngineGuard.finish(in: .standard) }
        return AppleScoreEngine.scores(samples: samples, through: now, scoredDays: scoredDays, zone: zone)
    }

    /// The observer and background delivery are needed for calculated scores.
    var needsSleepScores: Bool { file != nil && automaticScoresEnabled && AppleScoreEngine.isAvailable }
    var automaticScoresSupported: Bool { AppleScoreEngine.isAvailable }

    func changeAutomaticScores(to enabled: Bool) async {
        guard file != nil, enabled != automaticScoresEnabled, !stageAccessInProgress else { return }
        if enabled {
            guard AppleScoreEngine.isAvailable else { automaticScoreStatus = Self.engineMissing; return }
            guard signal.isAvailable else { automaticScoreStatus = "Health data is unavailable on this device."; return }
            stageAccessInProgress = true
            defer { stageAccessInProgress = false }
            do {
                try await signal.authorize()
                try await signal.enableDelivery()
            } catch { automaticScoreStatus = "Couldn’t request access. Check DayBreak’s Sleep access in Health."; return }
        }
        automaticScoresEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.automaticScoreKey)
        updateSleepObserver()
        if enabled { await refreshAutomaticScores() }
        else {
            automaticScoreStatus = ""
            if !mode.accepts(.watchSleep) || needsSleepActivation { try? await signal.disableDelivery() }
        }
    }

    /// Calculates Sleep Scores from saved Watch sleep stages and stores them without showing them:
    /// the score panel appears only after the morning has a restedness rating.
    func refreshAutomaticScores() async {
        guard needsSleepScores else { return }
        if refreshingScores { recheckScores = true; return }
        refreshingScores = true
        defer { refreshingScores = false }
        repeat {
            recheckScores = false
            guard mayWrite else { return }
            let now = Date.now
            let cutoff = disk.discardedThrough
            let reading = await signal.readEngineSamples(now: now, days: Self.engineLookbackDays)
            guard needsSleepScores, cutoff == disk.discardedThrough else { continue }
            switch reading {
            case .unavailable(.healthLocked):
                automaticScoreStatus = "Waiting for the iPhone to be unlocked to read last night’s sleep stages."
            case .unavailable:
                automaticScoreStatus = "Couldn’t read sleep stages from Health. DayBreak will retry."
            case .samples(let samples):
                let today = WakeDay.key(now)
                let erasedThrough = cutoff.map { WakeDay.key($0) }
                guard let results = guardedScores(samples: samples, through: now, scoredDays: Self.engineScoredDays) else {
                    automaticScoreStatus = Self.enginePaused
                    return
                }
                var next = disk
                var changed = false
                for result in results {
                    if let erasedThrough, result.day <= erasedThrough { continue }
                    // Today is filled as soon as the night is readable; earlier days only when already rated.
                    guard result.day == today || next.diary[result.day]?.rating != nil,
                          let score = Score(result.total, source: .appleEngine) else { continue }
                    if next.diary.importComputed(score, on: result.day) { changed = true }
                }
                if changed, !save(next) { automaticScoreStatus = "Couldn’t save the calculated score. DayBreak will retry."; return }
                writeEngineReceipt(reading: "ok", samples: samples, results: results)
                if results.contains(where: { $0.day == today }) {
                    automaticScoreStatus = "Today’s score is calculated. It appears after you rate the morning."
                } else if samples.isEmpty {
                    automaticScoreStatus = "No Apple Watch sleep stages are readable. Check DayBreak’s Sleep access in Health."
                } else {
                    automaticScoreStatus = "Waiting for last night’s sleep stages from your Watch."
                }
            }
        } while recheckScores
    }

    /// A small local record of the last calculation, beside any scores already saved in the log,
    /// so the calculation can be checked against numbers typed from Health. Stays in DayBreak's storage.
    private func writeEngineReceipt(reading: String, samples: [SleepSampleRecord], results: [AppleScoreEngine.Result]) {
        var report = EngineSelfCheck()
        let info = Bundle.main.infoDictionary
        report.build = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        report.system = ProcessInfo.processInfo.operatingSystemVersionString
        report.engineAvailable = AppleScoreEngine.isAvailable
        report.missingSymbols = AppleScoreEngine.missingSymbols
        report.summarySurface = DBSleepSummarySurfaceAvailable()
        report.algorithmVersion = AppleScoreEngine.algorithmVersion
        report.reading = reading
        report.sampleCount = samples.count
        report.lastSampleEnd = samples.map(\.end).max()
        let calculated = Dictionary(results.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
        let days = Set(calculated.keys).union(disk.diary.rows.filter { $0.score != nil }.map(\.id))
        report.days = days.sorted().map { day in
            let saved = disk.diary[day]?.score
            return EngineSelfCheck.Day(day: day, calculated: calculated[day]?.total, components: calculated[day]?.components,
                                       saved: saved?.value, savedSource: saved?.source.rawValue)
        }
        try? LocalFile<EngineSelfCheck>(name: "engine-self-check.json").save(report)
    }

    /// Development launch (`-engine-self-check`): writes the record even when Health can't be read,
    /// so a locked iPhone or a missing engine is visible. Changes nothing in the log.
    func writeEngineSelfCheck() async {
        var now = Date.now
        var zone = TimeZone.current
        var reading = SleepSignal.EngineReading.unavailable(.healthUnavailable)
        var replayed = false
        #if DEBUG
        // Simulator-only replay of a samples file, so the app's own engine path can be checked without Health.
        struct Replay: Decodable { let now: Double; let zone: String; let samples: [[Double]] }
        if let path = ProcessInfo.processInfo.environment["DAYBREAK_ENGINE_REPLAY"],
           let replay = try? JSONDecoder().decode(Replay.self, from: Data(contentsOf: URL(fileURLWithPath: path))) {
            now = Date(timeIntervalSince1970: replay.now)
            zone = TimeZone(identifier: replay.zone) ?? .current
            reading = .samples(replay.samples.filter { $0.count == 3 }.map {
                SleepSampleRecord(start: Date(timeIntervalSince1970: $0[0]), end: Date(timeIntervalSince1970: $0[1]), category: Int($0[2]))
            })
            replayed = true
        }
        #endif
        if !replayed { reading = await signal.readEngineSamples(now: now, days: Self.engineLookbackDays) }
        switch reading {
        case .unavailable(let reason): writeEngineReceipt(reading: "unavailable: \(reason)", samples: [], results: [])
        case .samples(let samples):
            guard let results = guardedScores(samples: samples, through: now, scoredDays: replayed ? 28 : Self.engineScoredDays, zone: zone) else {
                writeEngineReceipt(reading: "paused", samples: samples, results: []); return
            }
            writeEngineReceipt(reading: replayed ? "replay" : "ok", samples: samples, results: results)
        }
    }

    func changeWakeStageLogging(to enabled: Bool) async {
        guard file != nil, enabled != wakeStagesEnabled, !stageAccessInProgress else { return }
        stageAccessMessage = nil
        stageAccessInProgress = true
        defer { stageAccessInProgress = false }
        if enabled {
            guard signal.isAvailable else { stageAccessMessage = "Health data is unavailable on this device."; return }
            do { try await signal.authorize() }
            catch { stageAccessMessage = "Couldn’t request access. Check DayBreak’s Sleep access in Health."; return }
        }
        stageConfiguration = UUID()
        stageReads.removeAll()
        retryStageDays.removeAll()
        wakeStagesEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "logWakeStage")
        updateSleepObserver()
        if enabled { Task { await refreshRecentWakeStages() } }
    }

    private func refreshRecentWakeStages() async {
        guard wakeStagesEnabled, mayWrite else { return }
        let cutoff = Date.now.addingTimeInterval(-7 * 24 * 3600)
        let days = disk.diary.rows.filter { $0.rating.map { $0.reportedAt >= cutoff } ?? false }.map(\.id)
        for day in days { await refreshWakeStage(on: day) }
    }

    func refreshWakeStage(on day: String) async {
        guard wakeStagesEnabled, mayWrite, disk.diary[day]?.rating != nil else { return }
        if !readingStageDays.insert(day).inserted { retryStageDays.insert(day); return }
        defer {
            readingStageDays.remove(day)
            retryStageDays.remove(day)
            if stageReads[day] == .reading { stageReads[day] = nil }
        }
        repeat {
            retryStageDays.remove(day)
            guard wakeStagesEnabled, mayWrite, let rating = disk.diary[day]?.rating else { return }
            stageReads[day] = .reading
            let configuration = stageConfiguration
            let cutoff = disk.discardedThrough
            let reading = await readWakeStage(for: rating)
            guard wakeStagesEnabled, stageConfiguration == configuration, disk.discardedThrough == cutoff,
                  disk.diary[day]?.rating == rating else { continue }
            switch reading {
            case .unavailable(let reason): stageReads[day] = .unavailable(reason)
            case .result(nil): stageReads[day] = .missing
            case .result(.some(let stage)):
                var next = disk
                if next.diary.attach(stage, to: rating), !save(next) { stageReads[day] = .saveFailed }
                else { stageReads[day] = nil }
            }
        } while retryStageDays.contains(day)
    }

    private func readWakeStage(for rating: Rating) async -> SleepSignal.StageReading {
        #if DEBUG
        if stageTestFixture {
            // Hypothetical interval for the isolated, in-memory UI test; do not touch HealthKit.
            let end = rating.reportedAt
            let interval = SleepInterval(start: end.addingTimeInterval(-8 * 3600), end: end, stage: .rem)
            return .result(SleepWindow.wakeStage(in: [interval], for: rating))
        }
        #endif
        return await signal.readWakeStage(for: rating)
    }
}

extension PhoneModel: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             didReceive response: UNNotificationResponse) async {
        await MainActor.run { showCheckIn += 1 }
    }
}

extension PhoneModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if activationState == .activated { Task { @MainActor in syncAppearance() } }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in syncAppearance() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        guard let rating = Self.rating(in: message) else { replyHandler([:]); return }
        Task { @MainActor in
            replyHandler(receive(rating) ? [PeerKey.ack: rating.id.uuidString] : [:])
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let rating = Self.rating(in: userInfo) else { return }
        Task { @MainActor in
            guard receive(rating), WCSession.default.activationState == .activated else { return }
            #if !targetEnvironment(simulator)
            WCSession.default.transferUserInfo([PeerKey.ack: rating.id.uuidString])
            #endif
        }
    }
}
