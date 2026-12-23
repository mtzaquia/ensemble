//
//  Copyright (c) 2026 @mtzaquia
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import XCTest

nonisolated final class SampleAppUITests: XCTestCase {
    private var app: XCUIApplication!

    override func tearDown() {
        app = nil
        super.tearDown()
    }

    @MainActor
    func testObservedSourceChangeAndModelOwnedActivation() {
        launch(.sourceLifecycle)
        XCTAssertTrue(element("sample.source-lifecycle.screen").waitForExistence(timeout: 3))
        XCTAssertTrue(element(A11y.entry(10)).waitForExistence(timeout: 2))

        let swap = app.buttons["sample.source-lifecycle.swap"]
        scrollUntilHittable(swap, direction: .up)
        swap.tap()
        XCTAssertTrue(waitForLabelContaining("Second", on: element("sample.source-lifecycle.current")))
        XCTAssertTrue(waitForLabelContaining("yes", on: element("sample.source-lifecycle.model-value")))
        XCTAssertTrue(waitForLabelContaining("Latest", on: element("sample.source-lifecycle.origin")))
        let reload = app.buttons["sample.source-lifecycle.reload"]
        scrollUntilHittable(reload, direction: .up)
        reload.tap()
        scrollUntilHittable(element("sample.source-lifecycle.origin"), direction: .down)
        XCTAssertTrue(waitForLabelContaining("Retained", on: element("sample.source-lifecycle.origin")))
        scrollUntilHittable(element(A11y.entry(10)), direction: .down)
        XCTAssertTrue(element(A11y.entry(10)).exists, app.debugDescription)
        XCTAssertFalse(element(A11y.entry(0)).exists)

        let deliver = app.buttons["sample.source-lifecycle.deliver"]
        scrollUntilHittable(deliver, direction: .up)
        deliver.tap()
        scrollUntilHittable(element(A11y.entry(20)), direction: .down)
        XCTAssertTrue(element(A11y.entry(20)).waitForExistence(timeout: 3))

        let connections = element("sample.source-lifecycle.connections")
        scrollUntilHittable(connections, direction: .up)
        XCTAssertTrue(waitForLabelContaining("0", on: connections))
        let readBadge = app.buttons["sample.source-lifecycle.read-badge"]
        scrollUntilHittable(readBadge, direction: .down)
        readBadge.tap()
        XCTAssertTrue(waitForLabelContaining("0", on: element("sample.source-lifecycle.badge")))
        scrollUntilHittable(connections, direction: .up)
        XCTAssertTrue(waitForLabelContaining("0", on: connections))
        let showMacro = app.buttons["sample.source-lifecycle.show-macro"]
        scrollUntilHittable(showMacro, direction: .up)
        showMacro.tap()
        XCTAssertTrue(element("sample.source-lifecycle.gate").waitForExistence(timeout: 3))
        XCTAssertTrue(waitForLabelContaining("0", on: connections))
        let connectMacro = app.buttons["sample.source-lifecycle.connect-macro"]
        scrollUntilHittable(connectMacro, direction: .up)
        connectMacro.tap()
        XCTAssertTrue(waitForLabelContaining("1", on: connections))
        let deliverMacro = app.buttons["sample.source-lifecycle.deliver-macro"]
        scrollUntilHittable(deliverMacro, direction: .up)
        deliverMacro.tap()
        XCTAssertTrue(waitForLabelContaining("3", on: element("sample.source-lifecycle.badge")))
        scrollUntilHittable(showMacro, direction: .down)
        showMacro.tap()
        XCTAssertTrue(waitForLabelContaining("1", on: connections))
        let releaseModel = app.buttons["sample.source-lifecycle.release-model"]
        scrollUntilHittable(releaseModel, direction: .up)
        releaseModel.tap()
        XCTAssertTrue(waitForLabelContaining("0", on: element("sample.source-lifecycle.previous-connections")))
        XCTAssertTrue(waitForLabelContaining("0", on: connections))
    }

    @MainActor
    func testLoadableSourceStartsWhenEntriesAppearAndRetriesOnTheSameProducer() {
        launch(.loadableSources)

        let snapshot = element(A11y.loadableSnapshot)
        XCTAssertTrue(waitForLabelContaining("Cached personal entries", on: snapshot))
        app.buttons[A11y.loadableShow].tap()
        XCTAssertTrue(waitForLabelContaining("Loaded personal entries", on: snapshot))

        app.buttons[A11y.loadableReload].tap()
        let retry = app.buttons[A11y.loadableRetry]
        XCTAssertTrue(retry.waitForExistence(timeout: 3))
        XCTAssertTrue(waitForLabelContaining("Loaded personal entries", on: snapshot))
        retry.tap()
        XCTAssertTrue(waitForLabelContaining("Refreshed personal entries", on: snapshot))

        app.buttons[A11y.loadableSwitch].tap()
        XCTAssertTrue(waitForLabelContaining("Loaded work entries", on: snapshot))
    }

    @MainActor
    func testLoadingLabCanDeleteCacheAndFinishRequest() {
        launch(.loadingLab)

        XCTAssertTrue(element(A11y.loadingLabScreen).waitForExistence(timeout: 3))
        XCTAssertTrue(element(A11y.entry(10)).waitForExistence(timeout: 2))

        let deleteCache = app.buttons[A11y.loadingLabDeleteCache]
        scrollUntilHittable(deleteCache, direction: .up)
        deleteCache.tap()
        XCTAssertFalse(element(A11y.entry(10)).exists)

        let requestStage = app.segmentedControls[A11y.loadingLabStage]
        scrollUntilHittable(requestStage, direction: .down)
        requestStage.buttons["In-flight"].tap()
        XCTAssertTrue(element(A11y.entry(0)).waitForExistence(timeout: 2))

        requestStage.buttons["Finished"].tap()
        XCTAssertTrue(element(A11y.entry(101)).waitForExistence(timeout: 3))

        let succeededEvent = app.staticTexts["Request succeeded"]
        scrollUntilHittable(succeededEvent, direction: .up, attempts: 10)
        XCTAssertTrue(succeededEvent.exists)

        let clearHistory = app.buttons["Clear history"]
        scrollUntilHittable(clearHistory, direction: .up, attempts: 10)
        clearHistory.tap()
        XCTAssertFalse(succeededEvent.exists)

        let noContent = app.switches[A11y.loadingLabNoContent]
        scrollUntilHittable(noContent, direction: .down, attempts: 10)
        noContent.tap()

        scrollUntilHittable(deleteCache, direction: .up)
        deleteCache.tap()

        scrollUntilHittable(requestStage, direction: .down)
        requestStage.buttons["In-flight"].tap()
        XCTAssertTrue(element(A11y.entry(0)).waitForExistence(timeout: 2))

        requestStage.buttons["Finished"].tap()
        XCTAssertTrue(waitForNonExistence(element(A11y.entry(0))))
    }

    @MainActor
    func testLoadingLabRetryDoesNotClaimToRenderPlaceholders() {
        launch(.loadingLab)
        XCTAssertTrue(element(A11y.entry(10)).waitForExistence(timeout: 3))

        let deleteCache = app.buttons[A11y.loadingLabDeleteCache]
        scrollUntilHittable(deleteCache, direction: .up)
        deleteCache.tap()

        let failureToggle = app.switches[A11y.loadingLabFailsWhenComplete].switches.firstMatch
        scrollUntilHittable(failureToggle, direction: .down)
        failureToggle.tap()
        XCTAssertEqual(failureToggle.value as? String, "1")

        let requestStage = app.segmentedControls[A11y.loadingLabStage]
        scrollUntilHittable(requestStage, direction: .down)
        requestStage.buttons["Finished"].tap()
        let failure = app.staticTexts.matching(identifier: A11y.loadingLabFailure).firstMatch
        XCTAssertTrue(failure.waitForExistence(timeout: 3))

        requestStage.buttons["In-flight"].tap()
        XCTAssertTrue(waitForLabelContaining(
            "previously visible failure remains",
            on: element(A11y.loadingLabPhase)
        ))
        XCTAssertTrue(failure.exists)
        XCTAssertFalse(element(A11y.placeholderSource).exists)
        XCTAssertFalse(element(A11y.entry(0)).exists)

        requestStage.buttons["Idle"].tap()
        XCTAssertTrue(element(A11y.placeholderSource).waitForExistence(timeout: 2))
        XCTAssertTrue(element(A11y.entry(0)).exists)
    }

    @MainActor
    func testScreenReplacementRetriesWithFreshSource() {
        launch(.screenReplacement)

        XCTAssertTrue(element(A11y.screenReplacementFailure).waitForExistence(timeout: 3))

        let retry = app.buttons[A11y.screenReplacementRetry]
        XCTAssertTrue(retry.waitForExistence(timeout: 2))
        retry.tap()

        XCTAssertFalse(
            element(A11y.entry(0)).waitForExistence(timeout: 0.4),
            "Placeholder content replaced the failure while retrying"
        )
        XCTAssertTrue(
            element(A11y.screenReplacementFailure).exists,
            "Failure content disappeared before the retry produced a result"
        )
        XCTAssertTrue(element(A11y.entry(30)).waitForExistence(timeout: 3))
        XCTAssertFalse(element(A11y.screenReplacementFailure).exists)
    }

    @MainActor
    func testSeededValueSurvivesFailedRefreshAndCanBeReplaced() {
        launch(.cachedRefresh)

        XCTAssertTrue(element(A11y.cachedRefreshScreen).waitForExistence(timeout: 3))
        XCTAssertTrue(element(A11y.entry(10)).waitForExistence(timeout: 2))
        XCTAssertTrue(element(A11y.latestSource).exists)
        app.segmentedControls[A11y.cachedRefreshTiming].buttons["Manual"].tap()

        tapCachedRefreshControl(A11y.cachedRefreshFailure)
        revealCachedRefreshEntries()
        XCTAssertTrue(element(A11y.retainedSource).exists)
        XCTAssertFalse(element(A11y.placeholderSource).exists)
        let retainedRow = app.buttons[A11y.cachedRefreshSelect(10)]
        XCTAssertTrue(retainedRow.isEnabled, "Retained rows must stay interactive throughout refresh")
        retainedRow.tap()
        XCTAssertTrue(waitForLabelContaining("Row taps: 1", on: element(A11y.cachedRefreshRowTaps)))

        tapCachedRefreshControl(A11y.cachedRefreshDeliver)
        revealCachedRefreshEntries()
        XCTAssertTrue(waitForLabelContaining("refresh failed", on: app.staticTexts[A11y.cachedRefreshPhase]))
        XCTAssertTrue(element(A11y.entry(10)).exists, "Seeded content disappeared after failure")
        XCTAssertTrue(element(A11y.retainedSource).exists)
        XCTAssertTrue(retainedRow.isEnabled)

        let retry = app.buttons[A11y.failureRetry("refresh")]
        XCTAssertTrue(retry.waitForExistence(timeout: 3))
        retry.tap()
        XCTAssertTrue(waitForLabelContaining("Refreshing", on: element(A11y.cachedRefreshPhase)))
        XCTAssertTrue(retry.exists)
        XCTAssertFalse(retry.isEnabled)
        XCTAssertTrue(retainedRow.isEnabled)
        tapCachedRefreshControl(A11y.cachedRefreshDeliver)
        revealCachedRefreshEntries()
        XCTAssertTrue(waitForNonExistence(retry))
        XCTAssertTrue(element(A11y.entry(20)).waitForExistence(timeout: 3))
        XCTAssertTrue(element(A11y.latestSource).exists)

        tapCachedRefreshControl(A11y.cachedRefreshDirect)
        revealCachedRefreshEntries()
        XCTAssertTrue(element(A11y.entry(200)).waitForExistence(timeout: 2))
    }

    @MainActor
    func testConfirmedEmptySurvivesRefreshAndFailureUntilExplicitInvalidation() {
        launch(.cachedRefresh)
        XCTAssertTrue(element(A11y.entry(10)).waitForExistence(timeout: 3))
        app.segmentedControls[A11y.cachedRefreshTiming].buttons["Manual"].tap()

        tapCachedRefreshControl(A11y.cachedRefreshEmpty)
        tapCachedRefreshControl(A11y.cachedRefreshDeliver)
        revealCachedRefreshEntries()
        XCTAssertTrue(element(A11y.cachedRefreshEmptyState).waitForExistence(timeout: 3))

        tapCachedRefreshControl(A11y.cachedRefreshFailure)
        revealCachedRefreshEntries()
        XCTAssertTrue(element(A11y.cachedRefreshEmptyState).exists)
        XCTAssertTrue(element(A11y.retainedSource).exists)
        XCTAssertFalse(element(A11y.placeholderSource).exists)
        tapCachedRefreshControl(A11y.cachedRefreshDeliver)
        revealCachedRefreshEntries()
        XCTAssertTrue(waitForLabelContaining("refresh failed", on: element(A11y.cachedRefreshPhase)))
        XCTAssertTrue(element(A11y.cachedRefreshEmptyState).exists)

        tapCachedRefreshControl(A11y.cachedRefreshSuccess)
        revealCachedRefreshEntries()
        XCTAssertTrue(element(A11y.cachedRefreshEmptyState).exists)
        XCTAssertTrue(element(A11y.retainedSource).exists)
        XCTAssertFalse(element(A11y.placeholderSource).exists)
        tapCachedRefreshControl(A11y.cachedRefreshDeliver)
        revealCachedRefreshEntries()
        XCTAssertTrue(element(A11y.entry(20)).waitForExistence(timeout: 3))

        tapCachedRefreshControl(A11y.cachedRefreshInvalidate)
        revealCachedRefreshEntries()
        XCTAssertTrue(element(A11y.placeholderSource).waitForExistence(timeout: 2))
        XCTAssertFalse(element(A11y.entry(20)).exists)
        // XCTest can still discover accessibility-hidden SwiftUI views. Verify the interaction contract directly.
        XCTAssertFalse(app.buttons[A11y.cachedRefreshSelect(0)].isEnabled, "Skeleton rows must not be interactive")
        tapCachedRefreshControl(A11y.cachedRefreshDeliver)
        revealCachedRefreshEntries()
        XCTAssertTrue(element(A11y.entry(20)).waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons[A11y.cachedRefreshSelect(20)].isEnabled)
        XCTAssertFalse(element(A11y.placeholderSource).exists)
    }

    @MainActor
    func testImmediateRefreshPublishesPopulatedAndEmptyResults() {
        launch(.cachedRefresh)
        XCTAssertTrue(element(A11y.entry(10)).waitForExistence(timeout: 3))
        app.segmentedControls[A11y.cachedRefreshTiming].buttons["Fast"].tap()

        tapCachedRefreshControl(A11y.cachedRefreshSuccess)
        revealCachedRefreshEntries()
        XCTAssertTrue(element(A11y.entry(20)).waitForExistence(timeout: 3))
        XCTAssertFalse(element(A11y.placeholderSource).exists)

        tapCachedRefreshControl(A11y.cachedRefreshEmpty)
        revealCachedRefreshEntries()
        XCTAssertTrue(element(A11y.cachedRefreshEmptyState).waitForExistence(timeout: 3))
        XCTAssertFalse(element(A11y.placeholderSource).exists)

        tapCachedRefreshControl(A11y.cachedRefreshSuccess)
        revealCachedRefreshEntries()
        XCTAssertTrue(element(A11y.entry(20)).waitForExistence(timeout: 3))
        XCTAssertFalse(element(A11y.placeholderSource).exists)
    }

    @MainActor
    func testSectionsResolveAndRetryIndependently() {
        launch(.independentSections)

        XCTAssertTrue(element(A11y.independentSectionsScreen).waitForExistence(timeout: 3))
        XCTAssertTrue(element(A11y.entry(10)).waitForExistence(timeout: 2))
        XCTAssertTrue(element(A11y.entry(300)).waitForExistence(timeout: 3))
        XCTAssertTrue(element(A11y.failure("tip")).waitForExistence(timeout: 3))
        XCTAssertTrue(element(A11y.entry(10)).exists, "Retained account content disappeared after failure")

        let retryTip = app.buttons[A11y.failureRetry("tip")]
        XCTAssertTrue(retryTip.waitForExistence(timeout: 2))
        retryTip.tap()
        XCTAssertTrue(element(A11y.independentSectionsTip).waitForExistence(timeout: 3))
        XCTAssertTrue(element(A11y.entry(300)).exists, "Retrying the tip disturbed successful activity")
        XCTAssertTrue(element(A11y.entry(10)).exists, "Retrying the tip disturbed retained account content")

        let reload = app.buttons[A11y.independentSectionsReload]
        XCTAssertTrue(reload.waitForExistence(timeout: 2))
        reload.tap()
        XCTAssertTrue(element(A11y.entry(400)).waitForExistence(timeout: 4))
    }

    @MainActor
    func testPresentationAndConsumerAnimationsUpdateAlongsideSibling() {
        launch(.animatedReordering)

        XCTAssertTrue(element(A11y.animatedReorderingScreen).waitForExistence(timeout: 3))
        let placeholder = app.staticTexts.matching(identifier: A11y.entry(0)).firstMatch
        XCTAssertTrue(placeholder.waitForExistence(timeout: 3))
        XCTAssertTrue(waitForNonExistence(placeholder, timeout: 10))

        XCTAssertEqual(element(A11y.animatedReorderingSibling).label, "Sibling update 0")
        let first = app.staticTexts.matching(identifier: A11y.entry(501)).firstMatch
        let third = app.staticTexts.matching(identifier: A11y.entry(503)).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 2))
        XCTAssertTrue(third.exists)
        XCTAssertLessThan(first.frame.minY, third.frame.minY)

        let update = app.buttons[A11y.animatedReorderingReverse]
        scrollUntilHittable(update, direction: .up)
        update.tap()

        XCTAssertTrue(waitForLabelContaining(
            "Sibling update 1",
            on: element(A11y.animatedReorderingSibling)
        ))
        scrollUntilHittable(third, direction: .down)
        XCTAssertLessThan(third.frame.minY, first.frame.minY)

        scrollUntilHittable(update, direction: .up)
        update.tap()
        XCTAssertTrue(waitForLabelContaining(
            "Sibling update 2",
            on: element(A11y.animatedReorderingSibling)
        ))
        scrollUntilHittable(first, direction: .down)
        XCTAssertLessThan(first.frame.minY, third.frame.minY)

        let hide = element(A11y.animatedReorderingHide)
        scrollUntilHittable(hide, direction: .up)
        hide.tap()
        XCTAssertTrue(waitForNonExistence(first))

        let restore = element(A11y.animatedReorderingRestore)
        scrollUntilHittable(restore, direction: .up)
        restore.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 3))

        let phaseAnimation = app.switches[A11y.animatedReorderingPhaseAnimation].switches.firstMatch
        scrollUntilHittable(phaseAnimation, direction: .up)
        phaseAnimation.tap()
        scrollUntilHittable(hide, direction: .up)
        hide.tap()
        XCTAssertTrue(waitForNonExistence(first))
        scrollUntilHittable(restore, direction: .up)
        restore.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 3))

        let animation = app.switches[A11y.animatedReorderingAnimation]
        scrollUntilHittable(animation, direction: .up)
        animation.tap()
        scrollUntilHittable(update, direction: .up)
        update.tap()

        XCTAssertTrue(waitForLabelContaining(
            "Sibling update 3",
            on: element(A11y.animatedReorderingSibling)
        ))
        scrollUntilHittable(third, direction: .down)
        XCTAssertLessThan(third.frame.minY, first.frame.minY)
    }

    @MainActor
    func testPhaseAnimationCanBeEnabledAndDisabledWhileReplayingPlaceholders() {
        launch(.animatedReordering)
        let first = app.staticTexts.matching(identifier: A11y.entry(501)).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 12))

        let phaseAnimation = app.switches[A11y.animatedReorderingPhaseAnimation].switches.firstMatch
        scrollUntilHittable(phaseAnimation, direction: .up)
        XCTAssertEqual(phaseAnimation.value as? String, "0")

        let replay = app.buttons[A11y.animatedReorderingReplay]
        let placeholder = app.staticTexts.matching(identifier: A11y.entry(0)).firstMatch
        for expectedSibling in 1...2 {
            scrollUntilHittable(phaseAnimation, direction: .up)
            phaseAnimation.tap()
            scrollUntilHittable(replay, direction: .up)
            replay.tap()
            // List can unmount the sibling row while the replay controls are onscreen.
            // Reveal the placeholder and the adjacent counter before querying either one.
            app.swipeDown()
            app.swipeDown()
            XCTAssertTrue(placeholder.waitForExistence(timeout: 2))
            XCTAssertTrue(waitForLabelContaining(
                "Sibling update \(expectedSibling)",
                on: element(A11y.animatedReorderingSibling)
            ))
            XCTAssertTrue(waitForNonExistence(placeholder, timeout: 10))
            XCTAssertTrue(first.waitForExistence(timeout: 3))
        }
    }

    @MainActor
    private func launch(_ scenario: Scenario) {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["UI_TESTING", "--scenario=\(scenario.rawValue)"]
        app.launch()
    }

    @MainActor
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func revealCachedRefreshEntries() {
        app.swipeDown()
        app.swipeDown()
    }

    @MainActor
    private func tapCachedRefreshControl(_ identifier: String) {
        let control = app.buttons[identifier]
        scrollUntilHittable(control, direction: .up)
        XCTAssertTrue(control.isEnabled)
        control.tap()
    }

    @MainActor
    private func waitForLabelContaining(_ text: String, on element: XCUIElement) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        return XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: predicate, object: element)],
            timeout: 3
        ) == .completed
    }

    @MainActor
    private func waitForNonExistence(
        _ element: XCUIElement,
        timeout: TimeInterval = 3
    ) -> Bool {
        XCTWaiter.wait(
            for: [
                XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "exists == false"),
                    object: element
                ),
            ],
            timeout: timeout
        ) == .completed
    }

    @MainActor
    private func scrollUntilHittable(
        _ element: XCUIElement,
        direction: SwipeDirection,
        attempts: Int = 5
    ) {
        for _ in 0..<attempts where element.isHittable == false {
            switch direction {
            case .up:
                app.swipeUp()
            case .down:
                app.swipeDown()
            }
        }
        XCTAssertTrue(element.isHittable)
    }
}

private enum Scenario: String {
    case sourceLifecycle = "source-lifecycle"
    case loadableSources = "loadable-sources"
    case loadingLab = "loading-lab"
    case screenReplacement = "screen-replacement"
    case cachedRefresh = "cached-refresh"
    case animatedReordering = "animated-reordering"
    case independentSections = "independent-sections"
}

private enum A11y {
    static let loadableSnapshot = "sample.loadable-sources.snapshot"
    static let loadableShow = "sample.loadable-sources.show"
    static let loadableSwitch = "sample.loadable-sources.switch"
    static let loadableReload = "sample.loadable-sources.reload"
    static let loadableRetry = "sample.loadable-sources.retry"

    static let loadingLabScreen = "sample.loading-lab.screen"
    static let loadingLabStage = "sample.loading-lab.stage"
    static let loadingLabDeleteCache = "sample.loading-lab.delete-cache"
    static let loadingLabNoContent = "sample.loading-lab.no-content"
    static let loadingLabFailure = "sample.loading-lab.failure"
    static let loadingLabFailsWhenComplete = "sample.loading-lab.fails-when-complete"
    static let loadingLabPhase = "sample.loading-lab.phase"
    static let placeholderSource = "sample.source.placeholder"
    static let latestSource = "sample.source.latest"
    static let retainedSource = "sample.source.retained"

    static let screenReplacementFailure = "sample.screen-replacement.failure"
    static let screenReplacementRetry = "sample.screen-replacement.retry"

    static let cachedRefreshScreen = "sample.cached-refresh.screen"
    static let cachedRefreshPhase = "sample.cached-refresh.phase"
    static let cachedRefreshSuccess = "sample.cached-refresh.success"
    static let cachedRefreshFailure = "sample.cached-refresh.failure"
    static let cachedRefreshDirect = "sample.cached-refresh.direct"
    static let cachedRefreshTiming = "sample.cached-refresh.timing"
    static let cachedRefreshEmpty = "sample.cached-refresh.empty"
    static let cachedRefreshEmptyState = "sample.cached-refresh.empty-state"
    static let cachedRefreshInvalidate = "sample.cached-refresh.invalidate"
    static let cachedRefreshDeliver = "sample.cached-refresh.deliver"
    static let cachedRefreshRowTaps = "sample.cached-refresh.row-taps"
    static func cachedRefreshSelect(_ id: Int) -> String { "sample.cached-refresh.select.\(id)" }

    static let animatedReorderingScreen = "sample.animated-reordering.screen"
    static let animatedReorderingReverse = "sample.animated-reordering.reverse"
    static let animatedReorderingSibling = "sample.animated-reordering.sibling"
    static let animatedReorderingAnimation = "sample.animated-reordering.animation"
    static let animatedReorderingPhaseAnimation = "sample.animated-reordering.phase-animation"
    static let animatedReorderingReplay = "sample.animated-reordering.replay"
    static let animatedReorderingHide = "sample.animated-reordering.hide"
    static let animatedReorderingRestore = "sample.animated-reordering.restore"

    static let independentSectionsScreen = "sample.independent-sections.screen"
    static let independentSectionsReload = "sample.independent-sections.reload"
    static let independentSectionsTip = "sample.independent-sections.tip"

    static func entry(_ id: Int) -> String { "sample.entry.\(id)" }
    static func failure(_ name: String) -> String { "sample.failure.\(name)" }
    static func failureRetry(_ name: String) -> String { "sample.failure.\(name).retry" }
}

private enum SwipeDirection {
    case up
    case down
}
