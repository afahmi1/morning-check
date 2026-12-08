import Foundation

/// One saved Health sleep sample: when it ran and its `HKCategoryValueSleepAnalysis` raw value.
public struct SleepSampleRecord: Equatable, Sendable {
    public let start: Date
    public let end: Date
    public let category: Int

    public init(start: Date, end: Date, category: Int) {
        self.start = start
        self.end = end
        self.category = category
    }
}

public enum SleepNightAssembler {
    /// A pause longer than this starts a separate sleep period within the same sleep day.
    public static let maximumGap: TimeInterval = 3600

    /// Samples that start inside one sleep day, in time order, split into periods at long pauses.
    public static func periods(from samples: [SleepSampleRecord], in day: DateInterval,
                               maximumGap: TimeInterval = maximumGap) -> [[SleepSampleRecord]] {
        let night = samples.filter { $0.start >= day.start && $0.start < day.end && $0.end > $0.start }
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        var result: [[SleepSampleRecord]] = []
        var reach = Date.distantPast
        for sample in night {
            if result.isEmpty || sample.start.timeIntervalSince(reach) > maximumGap {
                result.append([sample])
                reach = sample.end
            } else {
                result[result.count - 1].append(sample)
                reach = max(reach, sample.end)
            }
        }
        return result
    }
}
