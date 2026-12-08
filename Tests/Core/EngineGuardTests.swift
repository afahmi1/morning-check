import Foundation
import XCTest
@testable import MorningCheckCore

final class EngineGuardTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "EngineGuardTests-\(UUID().uuidString)"

    override func setUp() { defaults = UserDefaults(suiteName: suite) }
    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    func testFinishedRunsNeverPause() {
        for _ in 0..<5 {
            XCTAssertTrue(EngineGuard.begin(in: defaults, stamp: "a"))
            EngineGuard.finish(in: defaults)
        }
        XCTAssertFalse(EngineGuard.isPaused(in: defaults, stamp: "a"))
    }

    func testTwoUnfinishedRunsInARowPauseUntilTheStampChanges() {
        XCTAssertTrue(EngineGuard.begin(in: defaults, stamp: "a"))   // never finished
        XCTAssertTrue(EngineGuard.begin(in: defaults, stamp: "a"))   // one unfinished run: try again, never finished
        XCTAssertFalse(EngineGuard.begin(in: defaults, stamp: "a"))  // two in a row: paused
        XCTAssertTrue(EngineGuard.isPaused(in: defaults, stamp: "a"))
        XCTAssertFalse(EngineGuard.begin(in: defaults, stamp: "a"))
        XCTAssertTrue(EngineGuard.begin(in: defaults, stamp: "b"), "A new build or iOS version gets a fresh try")
        EngineGuard.finish(in: defaults)
        XCTAssertFalse(EngineGuard.isPaused(in: defaults, stamp: "b"))
    }

    func testAFinishedRunClearsAnEarlierUnfinishedOne() {
        XCTAssertTrue(EngineGuard.begin(in: defaults, stamp: "a"))   // never finished
        XCTAssertTrue(EngineGuard.begin(in: defaults, stamp: "a"))
        EngineGuard.finish(in: defaults)
        XCTAssertTrue(EngineGuard.begin(in: defaults, stamp: "a"))   // never finished
        XCTAssertTrue(EngineGuard.begin(in: defaults, stamp: "a"), "Only consecutive unfinished runs count")
    }
}
