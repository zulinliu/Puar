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
