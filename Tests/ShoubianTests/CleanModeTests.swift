import AppKit
import XCTest
@testable import Shoubian

@MainActor final class CleanModeTests: XCTestCase {
    private final class Tap: CleanModeTapping {
        var isEnabled = false
        var activateFails = false
        var starts = 0
        var stops = 0
        var send: (@MainActor (CleanModeSignal) -> Void)?
        func start(send: @escaping @MainActor (CleanModeSignal) -> Void) async throws { starts += 1; self.send = send }
        func activate() throws { if activateFails { throw CleanModeIssue.tapUnavailable }; isEnabled = true }
        func stop() { stops += 1; isEnabled = false }
    }
    private final class Overlay: CleanModeCovering {
        var syncs = 0
        var closes = 0
        var fails = false
        func sync(mode: CleanMode, unlock: @escaping @MainActor () -> Void) throws {
            syncs += 1
            if fails { throw CleanModeIssue.overlayUnavailable }
        }
        func closeAll() { closes += 1 }
    }
    private final class Panel: CapturePanel {
        private(set) var orderCount = 0
        private var shown = false
        override var isVisible: Bool { shown }

        static func make(frame: CGRect) -> Panel {
            let panel = Panel(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
            panel.isReleasedWhenClosed = false
            panel.contentView = NSView(frame: CGRect(origin: .zero, size: frame.size))
            return panel
        }

        override func orderFrontRegardless() { orderCount += 1; shown = true }
        override func orderOut(_ sender: Any?) { shown = false }
    }
    private final class HUD: NSView {
        private(set) var superviewChanges = 0
        override func viewDidMoveToSuperview() { superviewChanges += 1 }
    }

    func testRejectedAuthorizationHasNoSideEffects() {
        let tap = Tap(), overlay = Overlay()
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { false })
        mode.start()
        XCTAssertEqual(mode.phase, .idle)
        XCTAssertEqual(tap.starts, 0)
        XCTAssertEqual(overlay.syncs, 0)
    }

    func testStartEscapeThresholdAndUnlock() async {
        let tap = Tap(), overlay = Overlay()
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { true })
        mode.start()
        for _ in 0..<4 { await Task.yield() }
        XCTAssertEqual(mode.phase, .locked)
        tap.send?(.escapeDown(1))
        tap.send?(.escapeDown(2))
        tap.send?(.escapeDown(3))
        tap.send?(.escapeDown(4))
        tap.send?(.escapeDown(5))
        XCTAssertEqual(mode.phase, .idle)
        XCTAssertEqual(overlay.closes, 1)
    }

    func testOverlayFailureLeavesKeyboardUncaptured() async {
        let tap = Tap(), overlay = Overlay()
        overlay.fails = true
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { true })
        mode.start()
        for _ in 0..<4 { await Task.yield() }
        XCTAssertEqual(mode.phase, .idle)
        XCTAssertFalse(tap.isEnabled)
        XCTAssertGreaterThanOrEqual(tap.stops, 1)
    }

    func testActivationFailureRollsBackPreparedOverlay() async {
        let tap = Tap(), overlay = Overlay()
        tap.activateFails = true
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { true })
        mode.start()
        for _ in 0..<4 { await Task.yield() }
        XCTAssertEqual(mode.phase, .idle)
        XCTAssertEqual(overlay.closes, 1)
        XCTAssertFalse(tap.isEnabled)
    }

    func testProgressExpiresAtOnePointFiveSeconds() async {
        let tap = Tap(), overlay = Overlay()
        var clock = 0.0
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { true }, now: { clock })
        mode.start()
        for _ in 0..<4 { await Task.yield() }
        tap.send?(.escapeDown(10))
        XCTAssertEqual(mode.escapeCount, 1)
        clock = 11.499
        mode.tick()
        XCTAssertEqual(mode.escapeCount, 1)
        clock = 11.5
        mode.tick()
        XCTAssertEqual(mode.escapeCount, 0)
        mode.stop()
    }

    func testTicksKeepHUDMountedAndRestartCreatesNewHUD() async throws {
        let frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        var panels = [Panel]()
        var hudCreations = 0
        var unlock: (@MainActor () -> Void)?
        let overlay = CleanModeOverlay(screens: { [(id: CGDirectDisplayID(1), frame: frame)] }, makePanel: { frame in
            let panel = Panel.make(frame: frame)
            panels.append(panel)
            return panel
        }, makeHUD: { _, action in
            hudCreations += 1
            unlock = action
            return HUD()
        })
        let mode = CleanMode(tap: Tap(), overlays: overlay, trusted: { true })
        defer { mode.shutdown() }

        mode.start()
        for _ in 0..<4 { await Task.yield() }
        XCTAssertEqual(mode.phase, .locked)
        let firstPanel = try XCTUnwrap(panels.first)
        let firstHUD = try XCTUnwrap(firstPanel.contentView?.subviews.first as? HUD)
        let superviewChanges = firstHUD.superviewChanges
        for _ in 0..<3 { mode.tick() }
        XCTAssertEqual(hudCreations, 1)
        XCTAssertTrue(firstPanel.contentView?.subviews.first === firstHUD)
        XCTAssertEqual(firstHUD.superviewChanges, superviewChanges)
        XCTAssertEqual(firstPanel.orderCount, 1)

        let firstUnlock = try XCTUnwrap(unlock)
        firstUnlock()
        XCTAssertEqual(mode.phase, .idle)
        XCTAssertNil(firstPanel.contentView)
        XCTAssertNil(firstHUD.superview)

        mode.start()
        for _ in 0..<4 { await Task.yield() }
        firstUnlock()
        XCTAssertEqual(mode.phase, .locked)
        XCTAssertEqual(hudCreations, 2)
        XCTAssertEqual(panels.count, 2)
        let nextHUD = try XCTUnwrap(panels.last?.contentView?.subviews.first as? HUD)
        XCTAssertFalse(nextHUD === firstHUD)
    }

    func testScreenChangesResizeAndMoveTheExistingHUD() async throws {
        let firstFrame = CGRect(x: 0, y: 0, width: 800, height: 600)
        let secondFrame = CGRect(x: -640, y: 0, width: 640, height: 480)
        let resizedFrame = CGRect(x: -640, y: 0, width: 640, height: 540)
        var screens: [(CGDirectDisplayID?, CGRect)] = [(1, firstFrame)]
        var panels = [Panel]()
        let overlay = CleanModeOverlay(screens: { screens }, makePanel: { frame in
            let panel = Panel.make(frame: frame)
            panels.append(panel)
            return panel
        }, makeHUD: { _, _ in HUD() })
        let mode = CleanMode(tap: Tap(), overlays: overlay, trusted: { true })
        defer { mode.shutdown() }

        mode.start()
        for _ in 0..<4 { await Task.yield() }
        let firstPanel = try XCTUnwrap(panels.first)
        let hud = try XCTUnwrap(firstPanel.contentView?.subviews.first)

        screens = [(2, secondFrame), (1, firstFrame)]
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        XCTAssertEqual(panels.count, 2)
        let secondPanel = try XCTUnwrap(panels.last)
        XCTAssertTrue(secondPanel.contentView?.subviews.first === hud)
        XCTAssertEqual(hud.frame, secondPanel.contentView?.bounds)
        XCTAssertEqual(firstPanel.contentView?.subviews.count, 0)

        screens = [(2, resizedFrame)]
        mode.tick()
        XCTAssertEqual(mode.phase, .locked)
        XCTAssertEqual(panels.count, 2)
        XCTAssertEqual(secondPanel.frame, resizedFrame)
        XCTAssertTrue(secondPanel.contentView?.subviews.first === hud)
        XCTAssertEqual(hud.frame, secondPanel.contentView?.bounds)
        XCTAssertNil(firstPanel.contentView)
        XCTAssertFalse(firstPanel.isVisible)
    }

    func testScreenSyncFailureClosesExistingAndPartiallyPreparedPanels() async throws {
        let frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        var screens: [(CGDirectDisplayID?, CGRect)] = [(1, frame)]
        var panels = [Panel]()
        let overlay = CleanModeOverlay(screens: { screens }, makePanel: { frame in
            let panel = Panel.make(frame: frame)
            panels.append(panel)
            if panels.count == 3 { panel.contentView = nil }
            return panel
        }, makeHUD: { _, _ in HUD() })
        let tap = Tap()
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { true })
        defer { mode.shutdown() }
        var issues = [CleanModeIssue]()
        mode.onIssue = { issues.append($0) }
        mode.start()
        for _ in 0..<4 { await Task.yield() }
        XCTAssertEqual(mode.phase, .locked)
        let hud = try XCTUnwrap(panels.first?.contentView?.subviews.first)

        screens = [(2, frame), (3, frame), (1, frame)]
        mode.tick()
        XCTAssertEqual(mode.phase, .idle)
        XCTAssertEqual(issues, [.overlayUnavailable])
        XCTAssertFalse(tap.isEnabled)
        XCTAssertEqual(panels.count, 3)
        XCTAssertTrue(panels.allSatisfy { !$0.isVisible && $0.contentView == nil })
        XCTAssertNil(hud.superview)
    }

    func testIssueCallbackSetsSettingsMessageForEveryIssue() {
        let mode = CleanMode(tap: Tap(), overlays: Overlay())
        let app = AppDelegate(cleanMode: mode)
        defer { app.shortcuts.shutdown() }
        app.observeCleanModeIssues(present: { _ in })

        let messages: [(CleanModeIssue, String)] = [
            (.accessibilityRequired, "清洁模式需要辅助功能权限"),
            (.permissionRevoked, "清洁模式需要辅助功能权限"),
            (.tapUnavailable, "无法启动清洁模式"),
            (.overlayUnavailable, "无法启动清洁模式"),
            (.tapLost, "清洁模式已退出"),
        ]
        for (issue, message) in messages {
            app.settingMessage = ""
            mode.onIssue?(issue)
            XCTAssertEqual(app.settingMessage, message, "(issue)")
        }
    }

    func testInterruptAndButtonUnlockAreIdempotent() async {
        let tap = Tap(), overlay = Overlay()
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { true })
        mode.start()
        for _ in 0..<4 { await Task.yield() }
        tap.send?(.escapeDown(1))
        tap.send?(.interrupt)
        XCTAssertEqual(mode.escapeCount, 0)
        mode.unlock()
        mode.unlock()
        XCTAssertEqual(mode.phase, .idle)
        XCTAssertEqual(overlay.closes, 1)
    }

    func testDisabledModeCannotStart() async {
        let tap = Tap(), overlay = Overlay()
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { true })
        mode.setEnabled(false)
        mode.start()
        await Task.yield()
        XCTAssertEqual(mode.phase, .idle)
        XCTAssertEqual(tap.starts, 0)
    }

    func testFilterSuppressesKeyboardAndPassesPointer() {
        var filter = CleanModeFilter()
        XCTAssertEqual(filter.handle(.pointer, at: 1).suppress, false)
        XCTAssertEqual(filter.handle(.escapeDown(repeating: false), at: 1).signal, .escapeDown(1))
        XCTAssertNil(filter.handle(.escapeDown(repeating: true), at: 1.1).signal)
        XCTAssertEqual(filter.handle(.otherDown, at: 1.2).signal, .interrupt)
        XCTAssertEqual(filter.handle(.escapeDown(repeating: false), at: 1.3).signal, .escapeDown(1.3))
        XCTAssertEqual(filter.handle(.escapeUp, at: 1.4).suppress, true)
        XCTAssertEqual(filter.handle(.escapeDown(repeating: false), at: 1.5).signal, .escapeDown(1.5))
    }

    func testDeadlineBoundaryAndInterruption() {
        var filter = CleanModeFilter()
        XCTAssertEqual(filter.handle(.escapeDown(repeating: false), at: 0).signal, .escapeDown(0))
        _ = filter.handle(.escapeUp, at: 0.1)
        XCTAssertEqual(filter.handle(.escapeDown(repeating: false), at: 1.499).signal, .escapeDown(1.499))
        _ = filter.handle(.escapeUp, at: 1.5)
        XCTAssertEqual(filter.handle(.escapeDown(repeating: false), at: 3).signal, .escapeDown(3))
    }
}
