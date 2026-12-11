import XCTest

final class MorningCheckUITests: XCTestCase {
    @MainActor
    func testPendingSleepActivationIsNotPresentedAsReady() {
        let app = XCUIApplication()
        // Technical in-memory configuration fixture; no personal readings or Health access.
        app.launchArguments = ["-isolated-ui-test", "-pending-sleep-activation-test-fixture"]
        app.launch()
        app.buttons["Settings"].tap()
        let status = app.staticTexts["sleep-prompt-activation-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(status.label.contains("prompts are paused"))
        XCTAssertTrue(app.buttons["activate-sleep-prompts"].exists)
        XCTAssertFalse(app.buttons["prompt-mode-sleepData"].isSelected)
        XCTAssertTrue(app.buttons["prompt-mode-off"].isSelected)
        XCTAssertFalse(app.staticTexts["Last prompt checks"].exists)
    }

    @MainActor
    func testManualEntryRemainsAvailableAfterRemovingLegacyAutomaticScore() {
        let app = XCUIApplication()
        // Synthetic boundary fixture in an isolated diary; reproduces build 10's hidden-entry bug.
        app.launchArguments = ["-isolated-ui-test", "-automatic-alert-score-test-fixture"]
        app.launch()
        app.buttons["phone-rating-3"].tap()
        let remove = app.buttons["Remove score"]
        reveal(remove, in: app)
        remove.tap()
        let field = app.textFields["apple-score-field"]
        reveal(field, in: app)
        XCTAssertTrue(field.isHittable, "A missing alert or removed score must never disable manual entry")
        capture("Restored manual score form (synthetic isolated fixture)")
        field.tap()
        field.typeText("100")
        app.buttons["Save score"].tap()
        XCTAssertTrue(app.staticTexts["confirmed-apple-score"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Typed from Apple Health"].exists)
        capture("Manual entry restored after legacy automatic score removal (synthetic fixture)")
    }

    @MainActor
    func testLegacyAlertScoreKeepsItsSourceAndRatingGate() {
        let app = XCUIApplication()
        // Synthetic boundary value in a disposable in-memory diary; never live Health data.
        app.launchArguments = ["-isolated-ui-test", "-automatic-alert-score-test-fixture"]
        app.launch()
        XCTAssertTrue(app.buttons["phone-rating-3"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["confirmed-apple-score"].exists)
        XCTAssertFalse(app.textFields["apple-score-field"].exists)
        app.buttons["workspace-compare"].tap()
        XCTAssertFalse(app.staticTexts["confirmed-apple-score"].exists)
        XCTAssertEqual(app.descendants(matching: .any)["pair-count"].firstMatch.label, "0 mornings with a score")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "morning-history-")).firstMatch.exists)
        app.buttons["workspace-checkIn"].tap()
        app.buttons["phone-rating-3"].tap()
        let score = app.staticTexts["confirmed-apple-score"]
        reveal(score, in: app)
        XCTAssertTrue(score.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Copied automatically from Health alert; not independently verified"].exists)
        XCTAssertFalse(app.buttons["Confirm 100"].exists)
        XCTAssertFalse(app.buttons["Save score"].exists)
        capture("Legacy alert score after rating (synthetic isolated fixture)")
        app.buttons["workspace-compare"].tap()
        XCTAssertEqual(app.descendants(matching: .any)["pair-count"].firstMatch.label, "1 morning with a score")
    }

    @MainActor
    func testSettingsExplainCalculatedScoreAndItsLimit() {
        let app = XCUIApplication()
        app.launchArguments = ["-isolated-ui-test"]
        app.launch()
        app.buttons["Settings"].tap()
        XCTAssertFalse(app.switches["automatic-alert-scores-setting"].exists)
        let toggle = app.switches["automatic-score-setting"]
        reveal(toggle, in: app)
        XCTAssertTrue(toggle.exists)
        let status = app.staticTexts["score-source-status"]
        reveal(status, in: app)
        XCTAssertTrue(status.exists)
        XCTAssertTrue(status.label.contains("no way to read the Sleep Score it shows"))
        XCTAssertTrue(status.label.contains("labelled as calculated"))
        XCTAssertTrue(status.label.contains("can differ from Health"))
        XCTAssertFalse(status.label.localizedCaseInsensitiveContains("shortcut"))
        capture("Calculated score settings")
    }

    @MainActor
    func testCalculatedScoreStaysHiddenUntilRatingAndKeepsItsLabel() {
        let app = XCUIApplication()
        // Synthetic boundary value in a disposable in-memory diary; never live Health data or a real engine result.
        app.launchArguments = ["-isolated-ui-test", "-engine-score-test-fixture"]
        app.launch()
        XCTAssertTrue(app.buttons["phone-rating-3"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["confirmed-apple-score"].exists)
        XCTAssertFalse(app.textFields["apple-score-field"].exists)
        app.buttons["workspace-compare"].tap()
        XCTAssertFalse(app.staticTexts["confirmed-apple-score"].exists)
        XCTAssertEqual(app.descendants(matching: .any)["pair-count"].firstMatch.label, "0 mornings with a score")
        app.buttons["workspace-checkIn"].tap()
        app.buttons["phone-rating-3"].tap()
        let score = app.staticTexts["confirmed-apple-score"]
        reveal(score, in: app)
        XCTAssertTrue(score.waitForExistence(timeout: 5))
        XCTAssertEqual(score.label, "100 of 100")
        XCTAssertTrue(app.staticTexts["Calculated automatically on this iPhone with iOS’s Sleep Score code, from your Watch sleep stages"].exists)
        XCTAssertFalse(app.buttons["Save score"].exists)
        capture("Calculated score after rating (synthetic isolated fixture)")
        let remove = app.buttons["Remove score"]
        reveal(remove, in: app)
        remove.tap()
        let field = app.textFields["apple-score-field"]
        reveal(field, in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Typing the number from Health stays available")
        XCTAssertFalse(app.staticTexts["confirmed-apple-score"].exists)
    }

    @MainActor
    func testRatingFirstThenPairWithScore() {
        let app = XCUIApplication()
        app.launchArguments = ["-isolated-ui-test"]
        app.launch()
        XCTAssertTrue(app.staticTexts["How rested do you feel?"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["DayBreak"].exists)
        XCTAssertFalse(app.textFields["apple-score-field"].exists)
        app.buttons["phone-rating-1"].tap()
        let field = app.textFields["apple-score-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save score"].isEnabled)
        field.tap()
        // Boundary of the product's input domain, in a disposable in-memory UI test.
        field.typeText("100")
        XCTAssertTrue(app.buttons["Save score"].isEnabled)
        app.buttons["Save score"].tap()
        XCTAssertTrue(app.staticTexts["confirmed-apple-score"].exists)
        app.buttons["workspace-compare"].tap()
        let paired = app.descendants(matching: .any)["pair-count"].firstMatch
        XCTAssertTrue(paired.waitForExistence(timeout: 5))
        XCTAssertEqual(paired.label, "1 morning with a score")
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["1 of 1 high-score mornings felt only slightly rested or worse."].exists)

        let historyEntry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "morning-history-")).firstMatch
        reveal(historyEntry, in: app)
        XCTAssertTrue(historyEntry.isHittable)
        historyEntry.tap()
        XCTAssertTrue(app.staticTexts["confirmed-apple-score"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testLastWatchStageAppearsAfterRatingAndComparesWithoutAScore() {
        let app = XCUIApplication()
        app.launchArguments = ["-isolated-ui-test", "-wake-stage-test-fixture"]
        app.launch()
        let action = app.buttons["phone-rating-3"]
        let stage = app.staticTexts["logged-wake-stage"]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        XCTAssertFalse(stage.exists)
        action.tap()
        reveal(stage, in: app)
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        XCTAssertEqual(stage.label, "REM")
        XCTAssertFalse(app.staticTexts["confirmed-apple-score"].exists)
        capture("Stage after rating (isolated test fixture)")

        app.buttons["workspace-compare"].tap()
        let group = app.descendants(matching: .any)["wake-stage-group-rem"].firstMatch
        reveal(group, in: app)
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        XCTAssertTrue(group.label.contains("Median restedness: 3 / 5 (1 morning)"), group.label)
        XCTAssertTrue(group.label.contains("No confirmed Sleep Scores"), group.label)
        capture("Stage comparison (isolated test fixture)")

        let history = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "morning-history-")).firstMatch
        reveal(history, in: app)
        XCTAssertTrue(history.isHittable)
        XCTAssertTrue(history.label.contains("Last stage: REM"), history.label)
        history.tap()
        reveal(stage, in: app)
        XCTAssertTrue(stage.isHittable)
    }

    @MainActor
    func testStageChartShowsTheSplitAndEachStagesRatings() {
        let app = XCUIApplication()
        // Hypothetical mornings in a disposable in-memory diary; no Health data and no personal ratings.
        app.launchArguments = ["-isolated-ui-test", "-appearance-review-fixture"]
        app.launchEnvironment["DAYBREAK_TEST_APPEARANCE_SUITE"] = "daybreak-tests-\(UUID().uuidString)"
        app.launch()
        app.buttons["workspace-compare"].tap()
        let coverage = app.staticTexts["wake-stage-coverage"]
        reveal(coverage, in: app)
        XCTAssertTrue(coverage.waitForExistence(timeout: 5))
        XCTAssertEqual(coverage.label, "12 with a stage · 2 missing")
        let ring = app.descendants(matching: .any)["wake-stage-ring"].firstMatch
        let dots = app.descendants(matching: .any)["wake-stage-distribution"].firstMatch
        reveal(dots, in: app)
        XCTAssertTrue(ring.exists, "The ring shows how the mornings divide between stages")
        XCTAssertTrue(dots.exists, "The dot rows show the ratings behind each stage")
        bringToTop(coverage, in: app)
        capture("Stage chart (hypothetical mornings)")
        // The numbers behind the drawing stay readable as text, with the count beside each one.
        let core = app.descendants(matching: .any)["wake-stage-group-core"].firstMatch
        let deep = app.descendants(matching: .any)["wake-stage-group-deep"].firstMatch
        let rem = app.descendants(matching: .any)["wake-stage-group-rem"].firstMatch
        reveal(rem, in: app)
        XCTAssertTrue(core.label.contains("Median restedness: 3 / 5 (5 mornings)"), core.label)
        XCTAssertTrue(core.label.contains("Median Sleep Score: 90 / 100 (5 mornings)"), core.label)
        XCTAssertTrue(deep.label.contains("Median restedness: 2.5 / 5 (2 mornings)"), deep.label)
        XCTAssertTrue(rem.label.contains("Median restedness: 4 / 5 (5 mornings)"), rem.label)
        XCTAssertTrue(rem.label.contains("Median Sleep Score: 86.5 / 100 (4 mornings)"), rem.label)
        capture("Stage medians (hypothetical mornings)")

        // The original theme draws the same chart with its own colors.
        app.buttons["Settings"].tap()
        let row = app.buttons["appearance-settings"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let classic = app.buttons["theme-paperAsh"]
        XCTAssertTrue(classic.waitForExistence(timeout: 5))
        classic.tap()
        app.navigationBars["Appearance"].buttons.firstMatch.tap()
        app.buttons["Done"].tap()
        reveal(dots, in: app)
        XCTAssertTrue(ring.exists)
        XCTAssertTrue(dots.exists)
        bringToTop(coverage, in: app)
        capture("Stage chart in Paper & Ash (hypothetical mornings)")
    }

    @MainActor
    func testAppearanceSelectionAndPersistence() {
        let app = XCUIApplication()
        app.launchArguments = ["-isolated-ui-test"]
        app.launchEnvironment["DAYBREAK_TEST_APPEARANCE_SUITE"] = "daybreak-tests-\(UUID().uuidString)"
        app.launch()
        app.buttons["Settings"].tap()
        let row = app.buttons["appearance-settings"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "Thermocline · Crown · System")
        row.tap()

        let classic = app.buttons["theme-paperAsh"]
        let thermocline = app.buttons["theme-thermocline"]
        let dark = app.buttons["mode-dark"]
        let light = app.buttons["mode-light"]
        let system = app.buttons["mode-system"]
        let plum = app.buttons["accent-plum"]
        XCTAssertTrue(thermocline.waitForExistence(timeout: 5))
        XCTAssertTrue(thermocline.isSelected)
        XCTAssertTrue(system.isSelected)
        XCTAssertTrue(app.buttons["accent-crown"].isSelected)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "accent-")).count, 7)

        plum.tap()
        XCTAssertTrue(plum.isSelected)
        classic.tap()
        XCTAssertTrue(classic.isSelected)
        XCTAssertFalse(plum.exists)
        light.tap()
        XCTAssertTrue(light.isSelected)
        XCTAssertTrue(app.staticTexts["Fixed to Paper’s original burnt orange."].exists)
        dark.tap()
        XCTAssertTrue(dark.isSelected)
        XCTAssertTrue(app.staticTexts["Fixed to Ash’s original violet."].exists)
        thermocline.tap()
        XCTAssertTrue(plum.isSelected)
        app.navigationBars["Appearance"].buttons.firstMatch.tap()
        XCTAssertEqual(row.value as? String, "Thermocline · Plum · Dark")

        app.terminate()
        app.launch()
        app.buttons["Settings"].tap()
        XCTAssertEqual(row.value as? String, "Thermocline · Plum · Dark")
        row.tap()
        XCTAssertTrue(plum.isSelected)
        XCTAssertTrue(dark.isSelected)
        system.tap()
        XCTAssertTrue(system.isSelected)
    }

    @MainActor
    func testSettingsFooterIdentifiesInstalledVersionAndBuild() {
        let app = XCUIApplication()
        app.launchArguments = ["-isolated-ui-test"]
        app.launch()
        app.buttons["Settings"].tap()

        let footer = app.staticTexts["daybreak-version"]
        reveal(footer, in: app)
        guard footer.isHittable else { return XCTFail("Settings version footer is not visible") }
        XCTAssertTrue(footer.label.range(of: #"^DayBreak version [0-9]+(?:\.[0-9]+)+, build [0-9]+(?:\.[0-9]+)*$"#,
                                         options: .regularExpression) != nil, footer.label)
    }

    @MainActor
    func testPromptSettingsUseHealthSleepDataWithoutAlertDependency() {
        let app = XCUIApplication()
        app.launchArguments = ["-isolated-ui-test"]
        app.launch()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Prompt source"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["prompt-mode-either"].exists)
        XCTAssertFalse(app.buttons["prompt-mode-appleAlert"].exists)
        let option = app.buttons["prompt-mode-sleepData"]
        XCTAssertTrue(option.waitForExistence(timeout: 3))
        XCTAssertEqual(option.label, "When Watch sleep data arrives")
        let stages = app.switches["log-wake-stage-setting"]
        reveal(stages, in: app)
        XCTAssertTrue(stages.isHittable)
        XCTAssertEqual(stages.value as? String, "0")
    }

    @MainActor
    func testWorkspaceNavigationAndSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-isolated-ui-test"]
        app.launch()
        XCTAssertTrue(app.buttons["workspace-compare"].waitForExistence(timeout: 10))
        app.buttons["workspace-compare"].tap()
        XCTAssertTrue(app.staticTexts["Compare your mornings"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["phone-rating-1"].exists)
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Prompt source"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["workspace-checkIn"].tap()
        XCTAssertTrue(app.staticTexts["How rested do you feel?"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["apple-score-field"].exists)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 where !element.isHittable { app.swipeUp() }
    }

    /// Scrolls so the element sits just under the header, so a screenshot shows what follows it.
    @MainActor
    private func bringToTop(_ element: XCUIElement, in app: XCUIApplication) {
        guard element.exists else { return }
        for _ in 0..<4 where !element.isHittable { app.swipeDown() }
        let from = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        from.press(forDuration: 0.2, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
