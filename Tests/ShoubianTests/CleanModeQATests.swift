import XCTest
@testable import Shoubian

@MainActor
final class CleanModeQATests: XCTestCase {
    private final class StubTap: CleanModeTapping {
        var isEnabled = false
        var starts = 0
        var send: (@MainActor (CleanModeSignal) -> Void)?
        func start(send: @escaping @MainActor (CleanModeSignal) -> Void) async throws {
            starts += 1
            self.send = send
        }
        func activate() throws { isEnabled = true }
        func stop() { isEnabled = false }
    }

    private final class StubOverlay: CleanModeCovering {
        var syncs = 0
        var closes = 0
        func sync(mode: CleanMode, unlock: @escaping @MainActor () -> Void) throws { syncs += 1 }
        func closeAll() { closes += 1 }
    }

    func testPermissionRevocationStopsImmediatelyOnTick() async {
        var trusted = true
        let tap = StubTap(), overlay = StubOverlay()
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { trusted })
        var issues = [CleanModeIssue]()
        mode.onIssue = { issues.append($0) }

        mode.start()
        for _ in 0..<4 { await Task.yield() }
        XCTAssertEqual(mode.phase, .locked)

        trusted = false
        mode.tick()
        XCTAssertEqual(mode.phase, .idle)
        XCTAssertEqual(issues, [.permissionRevoked])
        XCTAssertFalse(tap.isEnabled)
        XCTAssertEqual(overlay.closes, 1)

    }

    func testTapLossStopsImmediatelyOnTick() async {
        let tap = StubTap(), overlay = StubOverlay()
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { true })
        var issues = [CleanModeIssue]()
        mode.onIssue = { issues.append($0) }

        mode.start()
        for _ in 0..<4 { await Task.yield() }
        XCTAssertEqual(mode.phase, .locked)

        tap.isEnabled = false
        mode.tick()
        XCTAssertEqual(mode.phase, .idle)
        XCTAssertEqual(issues, [.tapLost])
        XCTAssertFalse(tap.isEnabled)
        XCTAssertEqual(overlay.closes, 1)
    }

    func testStoppedSessionRejectsLateSignalsWithoutNewIssue() async {
        let tap = StubTap(), overlay = StubOverlay()
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { true })
        var issues = [CleanModeIssue]()
        mode.onIssue = { issues.append($0) }

        mode.start()
        for _ in 0..<4 { await Task.yield() }
        guard let send = tap.send else {
            return XCTFail("启动会话应注入信号回调")
        }
        mode.stop()

        send(.escapeDown(1))
        send(.interrupt)
        send(.lost)
        XCTAssertEqual(mode.phase, .idle)
        XCTAssertEqual(mode.escapeCount, 0)
        XCTAssertEqual(issues, [])
        XCTAssertEqual(overlay.closes, 1)
    }

    func testShutdownPreventsRestartAndRemainsIdempotent() async {
        let tap = StubTap(), overlay = StubOverlay()
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { true })

        mode.start()
        for _ in 0..<4 { await Task.yield() }
        mode.shutdown()
        mode.shutdown()
        mode.start()
        await Task.yield()

        XCTAssertEqual(mode.phase, .idle)
        XCTAssertEqual(tap.starts, 1)
        XCTAssertEqual(overlay.closes, 1)
    }
}
