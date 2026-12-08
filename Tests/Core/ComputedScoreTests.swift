import Foundation
import XCTest
@testable import MorningCheckCore

/// Synthetic boundary fixtures only; none are personal health readings or diary records.
final class ComputedScoreTests: XCTestCase {
    private let day = "2001-01-01"
    private func at(_ minutes: Double) -> Date { Date(timeIntervalSince1970: minutes * 60) }
    private func sample(_ start: Double, _ end: Double, _ category: Int = 3) -> SleepSampleRecord {
        SleepSampleRecord(start: at(start), end: at(end), category: category)
    }

    func testComputedScoreFillsAnEmptyMorningBeforeAnyRating() throws {
        var diary = Diary()
        XCTAssertTrue(diary.importComputed(try XCTUnwrap(Score(100, source: .appleEngine)), on: day))
        XCTAssertEqual(diary[day]?.score?.value, 100)
        XCTAssertEqual(diary[day]?.score?.source, .appleEngine)
        XCTAssertNil(diary[day]?.rating)
    }

    func testComputedScoreUpdatesOnlyItsOwnEarlierCalculation() throws {
        var diary = Diary()
        XCTAssertTrue(diary.importComputed(try XCTUnwrap(Score(100, source: .appleEngine)), on: day))
        XCTAssertFalse(diary.importComputed(try XCTUnwrap(Score(100, source: .appleEngine)), on: day), "Unchanged value is not a write")
        XCTAssertTrue(diary.importComputed(try XCTUnwrap(Score(0, source: .appleEngine)), on: day))
        XCTAssertEqual(diary[day]?.score?.value, 0)
    }

    func testComputedScoreNeverReplacesAnEnteredScoreOrOtherSources() throws {
        var diary = Diary()
        let rating = Rating(.well, at: Date(timeIntervalSince1970: 978_350_400), zone: TimeZone(secondsFromGMT: 0)!, source: .phone)
        XCTAssertTrue(diary.record(rating))
        XCTAssertTrue(diary.confirm(try XCTUnwrap(Score(100, source: .manual)), on: rating.wakeDay))
        XCTAssertFalse(diary.importComputed(try XCTUnwrap(Score(0, source: .appleEngine)), on: rating.wakeDay))
        XCTAssertEqual(diary[rating.wakeDay]?.score?.source, .manual)
        XCTAssertFalse(diary.importComputed(try XCTUnwrap(Score(0, source: .manual)), on: day), "Only engine scores use this path")
        XCTAssertFalse(diary.importAutomatically(try XCTUnwrap(Score(0, source: .appleEngine)), on: day), "Alert path stays alert-only")
    }

    func testRemovedScoreIsNotCalculatedAgain() throws {
        var diary = Diary()
        XCTAssertTrue(diary.importComputed(try XCTUnwrap(Score(100, source: .appleEngine)), on: day))
        diary.clearScores(on: day)
        XCTAssertFalse(diary.importComputed(try XCTUnwrap(Score(100, source: .appleEngine)), on: day))
        XCTAssertNil(diary[day]?.score)
    }

    func testEngineSourceRoundTripsThroughStorage() throws {
        var diary = Diary()
        XCTAssertTrue(diary.importComputed(try XCTUnwrap(Score(100, source: .appleEngine)), on: day))
        let decoded = try JSONDecoder().decode(Diary.self, from: JSONEncoder().encode(diary))
        XCTAssertEqual(decoded, diary)
        XCTAssertTrue(ScoreSource.appleEngine.label.contains("Calculated"))
    }

    func testPeriodsKeepOnlySamplesStartingInsideTheSleepDayInTimeOrder() {
        let window = DateInterval(start: at(0), end: at(1440))
        let samples = [sample(600, 630, 5), sample(-10, 20), sample(540, 600, 4), sample(1440, 1470), sample(700, 700)]
        let periods = SleepNightAssembler.periods(from: samples, in: window)
        XCTAssertEqual(periods, [[sample(540, 600, 4), sample(600, 630, 5)]])
    }

    func testPeriodsSplitOnlyAtPausesLongerThanTheGap() {
        let window = DateInterval(start: at(0), end: at(1440))
        let samples = [sample(0, 60), sample(120, 180, 2), sample(241, 300), sample(250, 260, 4)]
        let periods = SleepNightAssembler.periods(from: samples, in: window)
        XCTAssertEqual(periods.count, 2)
        XCTAssertEqual(periods.first, [sample(0, 60), sample(120, 180, 2)], "A pause of exactly the gap stays in one period")
        XCTAssertEqual(periods.last, [sample(241, 300), sample(250, 260, 4)], "An overlapping sample stays with its period")
        XCTAssertTrue(SleepNightAssembler.periods(from: [], in: window).isEmpty)
    }
}
