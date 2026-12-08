import DBPrivateObjC
import Foundation
import MorningCheckCore
@_weakLinked import HealthKitSPI
@_weakLinked import SleepHealth

/// Runs the Sleep Score calculation that ships inside iOS on sleep stages DayBreak reads with
/// ordinary Health permission. It does not read the score Apple stores or shows: Apple offers
/// no interface for that. The result is the same arithmetic on the same Watch data, so it is
/// labelled as calculated, not as copied from Health.
enum AppleScoreEngine {
    struct Result: Equatable {
        let day: String
        let total: Int
        let components: [String: Int]
    }

    /// Every non-public symbol the code below links against. Generated from the compiled object
    /// (Scripts/verify-engine-symbols.sh keeps it honest). A missing symbol turns the engine off
    /// instead of crashing, for example after an iOS update that changes this code.
    static let requiredSymbols: [String] = [
        // ENGINE-SYMBOLS-BEGIN
        "$s11SleepHealth0A15ScoreDaySummaryV12morningIndex0B3Kit0dG0Vvg",
        "$s11SleepHealth0A15ScoreDaySummaryV5scoreAA0aC0VSgvg",
        "$s11SleepHealth0A15ScoreDaySummaryVMa",
        "$s11SleepHealth0A15ScoreDaySummaryVMn",
        "$s11SleepHealth0A21ScoreAlgorithmVersionO7currentACvgZ",
        "$s11SleepHealth0A21ScoreAlgorithmVersionO8rawValueSivg",
        "$s11SleepHealth0A21ScoreAlgorithmVersionOMa",
        "$s11SleepHealth0A22ScoreMetricsDaySummaryV05usualA28StartTimeBaselineDaysDefaultSivgZ",
        "$s11SleepHealth0A25ScoreDaySummaryEnumeratorV12makeIterators03AnyH0VyAA0acdE0VGyF",
        "$s11SleepHealth0A25ScoreDaySummaryEnumeratorVMn",
        "$s11SleepHealth0A25ScoreDaySummaryEnumeratorV_16algorithmVersion17gregorianCalendar12baselineDaysACyxGx_AA0ac9AlgorithmH0O10Foundation0J0VSitcfC",
        "$s11SleepHealth0A5ScoreV03remA14DurationPointsSivg",
        "$s11SleepHealth0A5ScoreV04deepA14DurationPointsSivg",
        "$s11SleepHealth0A5ScoreV11totalPointsSivg",
        "$s11SleepHealth0A5ScoreV19awakeDurationPointsSivg",
        "$s11SleepHealth0A5ScoreV19sleepDurationPointsSivg",
        "$s11SleepHealth0A5ScoreV23awakeInterruptionPointsSivg",
        "$s11SleepHealth0A5ScoreV27sleepStartPunctualityPointsSivg",
        "$s11SleepHealth0A5ScoreVMa",
        "$s11SleepHealth0A5ScoreVMn",
        "$s9HealthKit15SleepDaySummaryV4withACSo07HKSleepdE0C_tcfC",
        "$s9HealthKit15SleepDaySummaryVMa",
        "$s9HealthKit15SleepDaySummaryVMn",
        "$s9HealthKit8DayIndexV5valueSivg",
        "$s9HealthKit8DayIndexVMa",
        // ENGINE-SYMBOLS-END
    ]

    static let missingSymbols: [String] = {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        return requiredSymbols.filter { dlsym(everywhere, $0) == nil }
    }()

    static let isAvailable: Bool = !requiredSymbols.isEmpty && missingSymbols.isEmpty && DBSleepSummarySurfaceAvailable()

    static var algorithmVersion: Int? { isAvailable ? SleepScoreAlgorithmVersion.current.rawValue : nil }

    /// Scores for the `scoredDays` sleep days ending with the one that contains `now`.
    /// `samples` must reach back far enough to cover iOS's bedtime baseline before the first scored day.
    static func scores(samples: [SleepSampleRecord], through now: Date, scoredDays: Int, zone: TimeZone = .current) -> [Result] {
        guard isAvailable, (1...60).contains(scoredDays) else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let baseline = SleepScoreMetricsDaySummary.usualSleepStartTimeBaselineDaysDefault
        let target = DBSleepMorningIndex(now, calendar)
        guard (1...60).contains(baseline), target != NSNotFound else { return [] }

        var summaries: [SleepDaySummary] = []
        var days: [Int: String] = [:]
        for index in (target - baseline - scoredDays + 1)...target {
            guard let window = DBSleepDayInterval(index, calendar) else { return [] }
            let periods = SleepNightAssembler.periods(from: samples, in: window).map { period in
                period.map { [NSNumber(value: $0.start.timeIntervalSince1970), NSNumber(value: $0.end.timeIntervalSince1970), NSNumber(value: $0.category)] }
            }
            guard let legacy = DBBuildSleepDaySummary(index, calendar, periods, zone.identifier) else { return [] }
            summaries.append(SleepDaySummary(with: unsafeBitCast(legacy as AnyObject, to: HKSleepDaySummary.self)))
            // A sleep day runs from the evening before to the evening of its wake date.
            days[index] = WakeDay.key(window.end.addingTimeInterval(-6 * 3600), in: zone)
        }

        let iterator = SleepScoreDaySummaryEnumerator(summaries, algorithmVersion: .current,
                                                      gregorianCalendar: calendar, baselineDays: baseline).makeIterator()
        var results: [Result] = []
        while let summary = iterator.next() {
            guard let score = summary.score, let day = days[summary.morningIndex.value],
                  (0...100).contains(score.totalPoints) else { continue }
            results.append(Result(day: day, total: score.totalPoints, components: [
                "duration": score.sleepDurationPoints, "deep": score.deepSleepDurationPoints, "rem": score.remSleepDurationPoints,
                "bedtime": score.sleepStartPunctualityPoints, "interruptions": score.awakeInterruptionPoints,
                "awakeTime": score.awakeDurationPoints
            ]))
        }
        return results
    }
}
