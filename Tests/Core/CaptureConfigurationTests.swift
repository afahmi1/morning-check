import Foundation
import XCTest
@testable import MorningCheckCore

final class CaptureConfigurationTests: XCTestCase {
    func testAlertOnlyMigrationRequiresExplicitActivationAcrossRelaunches() throws {
        let suite = "daybreak-config-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(PromptMode.appleAlert.rawValue, forKey: "morningPromptMode")
        XCTAssertEqual(CaptureConfiguration.retireNotificationCapture(in: defaults), .off)
        XCTAssertEqual(defaults.string(forKey: "morningPromptMode"), PromptMode.off.rawValue)
        XCTAssertTrue(CaptureConfiguration.needsSleepActivation(in: defaults))
        let relaunched = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(CaptureConfiguration.retireNotificationCapture(in: relaunched), .off)
        XCTAssertTrue(CaptureConfiguration.needsSleepActivation(in: relaunched))
        CaptureConfiguration.completePromptSelection(.sleepData, in: relaunched)
        XCTAssertFalse(CaptureConfiguration.needsSleepActivation(in: defaults))
        XCTAssertEqual(CaptureConfiguration.retireNotificationCapture(in: defaults), .sleepData)
        XCTAssertFalse(CaptureConfiguration.needsSleepActivation(in: defaults))
    }

    func testOnlyExplicitOffSelectionClearsPendingActivation() throws {
        let suite = "daybreak-config-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        CaptureConfiguration.requireSleepActivation(in: defaults)
        defaults.set(PromptMode.off.rawValue, forKey: "morningPromptMode")
        XCTAssertEqual(CaptureConfiguration.retireNotificationCapture(in: defaults), .off)
        XCTAssertTrue(CaptureConfiguration.needsSleepActivation(in: defaults))
        CaptureConfiguration.completePromptSelection(.off, in: defaults)
        XCTAssertFalse(CaptureConfiguration.needsSleepActivation(in: defaults))
        XCTAssertEqual(CaptureConfiguration.retireNotificationCapture(in: defaults), .off)
        XCTAssertFalse(CaptureConfiguration.needsSleepActivation(in: defaults))
    }

    func testConfiguredSleepModesDoNotRequireNewPermissionSetup() throws {
        let suite = "daybreak-config-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for previous in [PromptMode.sleepData, .either] {
            defaults.set(previous.rawValue, forKey: "morningPromptMode")
            XCTAssertEqual(CaptureConfiguration.retireNotificationCapture(in: defaults), .sleepData)
            XCTAssertFalse(CaptureConfiguration.needsSleepActivation(in: defaults))
            CaptureConfiguration.requireSleepActivation(in: defaults)
            XCTAssertEqual(CaptureConfiguration.retireNotificationCapture(in: defaults), .sleepData)
            XCTAssertTrue(CaptureConfiguration.needsSleepActivation(in: defaults))
            CaptureConfiguration.completePromptSelection(.off, in: defaults)
        }
    }

    func testRetirementClearsOnlyAlertConfigurationAndPreservesSleepStages() throws {
        let suite = "daybreak-config-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(PromptMode.either.rawValue, forKey: "morningPromptMode")
        defaults.set(true, forKey: "automaticAlertScores")
        defaults.set("[old technical status]", forKey: "lastAlertImportOutcome")
        defaults.set(Date(timeIntervalSince1970: 0), forKey: "lastAlertImportCheck")
        defaults.set(true, forKey: "logWakeStage")
        defaults.set("[unchanged preference]", forKey: "sentinel")
        XCTAssertEqual(CaptureConfiguration.retireNotificationCapture(in: defaults), .sleepData)
        XCTAssertEqual(defaults.string(forKey: "morningPromptMode"), PromptMode.sleepData.rawValue)
        XCTAssertFalse(defaults.bool(forKey: "automaticAlertScores"))
        XCTAssertNil(defaults.object(forKey: "lastAlertImportOutcome"))
        XCTAssertNil(defaults.object(forKey: "lastAlertImportCheck"))
        XCTAssertTrue(defaults.bool(forKey: "logWakeStage"))
        XCTAssertEqual(defaults.string(forKey: "sentinel"), "[unchanged preference]")
        XCTAssertEqual(CaptureConfiguration.retireNotificationCapture(in: defaults), .sleepData)
    }

    func testRetirementPreservesOffWithoutRequiringSetup() throws {
        let suite = "daybreak-config-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(PromptMode.off.rawValue, forKey: "morningPromptMode")
        for _ in 0..<2 {
            XCTAssertEqual(CaptureConfiguration.retireNotificationCapture(in: defaults), .off)
            XCTAssertFalse(CaptureConfiguration.needsSleepActivation(in: defaults))
        }
    }

    func testRetirementPausesAlertOnlyAndPreservesConfiguredSleepModes() throws {
        let suite = "daybreak-config-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for previous in PromptMode.allCases {
            CaptureConfiguration.completePromptSelection(.off, in: defaults)
            defaults.set(previous.rawValue, forKey: "morningPromptMode")
            let expected: PromptMode = previous.accepts(.watchSleep) ? .sleepData : .off
            XCTAssertEqual(CaptureConfiguration.retireNotificationCapture(in: defaults), expected)
            XCTAssertEqual(CaptureConfiguration.needsSleepActivation(in: defaults), previous == .appleAlert)
        }
        defaults.set("[unknown legacy value]", forKey: "morningPromptMode")
        XCTAssertEqual(CaptureConfiguration.retireNotificationCapture(in: defaults), .off)
        XCTAssertEqual(CaptureConfiguration.promptModes, [.off, .sleepData])
    }
}
