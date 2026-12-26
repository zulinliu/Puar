import XCTest
@testable import Shoubian

@MainActor
final class KeepAwakeTests: XCTestCase {
    private final class Assertions: KeepAwakeAsserting {
        var nextID: UInt32 = 1
        var active: [UInt32: KeepAwakeMode] = [:]
        var createFailures = 0
        var releaseFailures = 0
        var creates: [KeepAwakeMode] = []
        var releases: [UInt32] = []

        func create(_ mode: KeepAwakeMode) throws -> UInt32 {
            creates.append(mode)
            if createFailures > 0 { createFailures -= 1; throw KeepAwakeIssue.startFailed }
            let id = nextID
            nextID += 1
            active[id] = mode
            return id
        }

        func release(_ id: UInt32) throws {
            releases.append(id)
            if releaseFailures > 0 { releaseFailures -= 1; throw KeepAwakeIssue.releaseFailed }
            active.removeValue(forKey: id)
        }

        func isActive(_ id: UInt32, mode: KeepAwakeMode) throws -> Bool { active[id] == mode }
    }

    func testDefaultsPersistSelectionsButEveryControllerStartsIdle() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("invalid", forKey: "keepAwake.mode")
        defaults.set(33, forKey: "keepAwake.duration")
        let first = KeepAwake(defaults: defaults, assertions: Assertions(), automaticTicks: false)
        XCTAssertEqual(first.state, KeepAwakeState(phase: .idle, mode: .system, duration: .continuous, remainingSeconds: nil))
        first.setMode(.display)
        first.setDuration(.hours4)
        let relaunched = KeepAwake(defaults: defaults, assertions: Assertions(), automaticTicks: false)
        XCTAssertEqual(relaunched.state.phase, .idle)
        XCTAssertEqual(relaunched.state.mode, .display)
        XCTAssertEqual(relaunched.state.duration, .hours4)
    }

    func testStartsStopsAndUsesBothModesAndAllDurations() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let assertions = Assertions()
        let awake = KeepAwake(defaults: defaults, assertions: assertions, automaticTicks: false)
        for mode in KeepAwakeMode.allCases {
            awake.setMode(mode)
            for duration in KeepAwakeDuration.allCases {
                awake.setDuration(duration)
                awake.toggle()
                XCTAssertEqual(awake.state.phase, .active)
                XCTAssertEqual(awake.state.mode, mode)
                XCTAssertEqual(awake.state.duration, duration)
                XCTAssertEqual(awake.state.remainingSeconds == nil, duration == .continuous)
                XCTAssertEqual(assertions.active.count, 1)
                awake.stop()
                awake.stop()
                XCTAssertEqual(awake.state.phase, .idle)
                XCTAssertTrue(assertions.active.isEmpty)
            }
        }
    }

    func testStartFailureAndAtomicModeSwitchRollback() {
        let assertions = Assertions()
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var now = ContinuousClock().now
        let awake = KeepAwake(defaults: defaults, assertions: assertions, now: { now }, automaticTicks: false)
        var issues: [KeepAwakeIssue] = []
        awake.onIssue = { issues.append($0) }
        assertions.createFailures = 1
        awake.toggle()
        XCTAssertEqual(awake.state.phase, .idle)
        XCTAssertEqual(issues, [.startFailed])
        awake.setDuration(.hour1)
        awake.toggle()
        let previous = awake.state
        let priorID = try! XCTUnwrap(assertions.active.keys.first)
        assertions.createFailures = 1
        awake.setMode(.display)
        XCTAssertEqual(awake.state, previous)
        XCTAssertEqual(assertions.active.keys.first, priorID)
        XCTAssertEqual(defaults.string(forKey: "keepAwake.mode"), "system")
        XCTAssertEqual(issues.last, .switchFailed)
        now = now.advanced(by: .seconds(10))
        assertions.releaseFailures = 1
        awake.setMode(.display)
        XCTAssertEqual(awake.state.phase, .active)
        XCTAssertEqual(awake.state.mode, .system)
        XCTAssertEqual(assertions.active.count, 1)
        XCTAssertEqual(issues.last, .switchFailed)
    }

    func testSuccessfulModeSwitchKeepsOriginalDeadlineAndSingleAssertion() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var now = ContinuousClock().now
        let assertions = Assertions()
        let awake = KeepAwake(defaults: defaults, assertions: assertions, now: { now }, automaticTicks: false)
        awake.setDuration(.minutes30)
        awake.toggle()
        now = now.advanced(by: .seconds(5))
        awake.setMode(.display)
        XCTAssertEqual(awake.state.phase, .active)
        XCTAssertEqual(awake.state.mode, .display)
        XCTAssertEqual(awake.state.remainingSeconds, 1795)
        XCTAssertEqual(assertions.active.count, 1)
        XCTAssertEqual(defaults.string(forKey: "keepAwake.mode"), "display")
    }

    func testDoubleRollbackFailureStopsAndRetriesOnlyHeldIDs() {
        let assertions = Assertions()
        let awake = KeepAwake(assertions: assertions, automaticTicks: false)
        var issues: [KeepAwakeIssue] = []
        awake.onIssue = { issues.append($0) }
        awake.toggle()
        assertions.releaseFailures = 2
        awake.setMode(.display)
        XCTAssertEqual(awake.state.phase, .stopping)
        XCTAssertEqual(assertions.active.count, 2)
        let attempted = assertions.releases.count
        awake.stop()
        XCTAssertEqual(assertions.releases.count, attempted)
        awake.tick()
        XCTAssertEqual(awake.state.phase, .idle)
        XCTAssertTrue(assertions.active.isEmpty)
        XCTAssertEqual(issues.filter { $0 == .releaseFailed }.count, 1)
    }

    func testDeadlineDurationChangeReconcileLossDisableResetAndShutdown() {
        let assertions = Assertions()
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var now = ContinuousClock().now
        let awake = KeepAwake(defaults: defaults, assertions: assertions, now: { now }, automaticTicks: false)
        awake.setDuration(.minutes30)
        awake.toggle()
        now = now.advanced(by: .seconds(1799.2))
        awake.tick()
        XCTAssertEqual(awake.state.remainingSeconds, 1)
        now = now.advanced(by: .seconds(2))
        awake.reconcile()
        XCTAssertEqual(awake.state.phase, .idle)
        awake.toggle()
        awake.setDuration(.hour1)
        XCTAssertEqual(awake.state.remainingSeconds, 3600)
        assertions.active.removeAll()
        awake.reconcile()
        XCTAssertEqual(awake.state.phase, .idle)
        awake.toggle()
        awake.setEnabled(false)
        XCTAssertEqual(awake.state.phase, .idle)
        awake.setEnabled(true)
        awake.toggle()
        awake.reset()
        XCTAssertEqual(awake.state.mode, .system)
        XCTAssertEqual(awake.state.duration, .continuous)
        awake.toggle()
        awake.shutdown()
        awake.toggle()
        XCTAssertEqual(awake.state.phase, .idle)
    }

    func testShortcutPressIsDeduplicatedUntilReleaseAndUnregisterClearsPress() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let shortcuts = Shortcuts(defaults: defaults)
        var invocations = 0
        shortcuts.invoke = { if $0 == .keepAwake { invocations += 1 } }
        shortcuts.handle(.keepAwake, isDown: true)
        shortcuts.handle(.keepAwake, isDown: true)
        shortcuts.handle(.keepAwake, isDown: false)
        shortcuts.handle(.keepAwake, isDown: true)
        XCTAssertEqual(invocations, 2)
        shortcuts.handle(.keepAwake, isDown: false)
        shortcuts.handle(.keepAwake, isDown: true)
        shortcuts.unregister(.keepAwake)
        shortcuts.handle(.keepAwake, isDown: true)
        XCTAssertEqual(invocations, 4)
        shortcuts.shutdown()
    }

    func testCustomAndClearedKeepAwakeBindingsSurviveUpgrade() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let custom = KeyChord(code: 17, modifiers: 256, label: "T")
        defaults.set(try JSONEncoder().encode(custom), forKey: "key.keepAwake")
        let first = Shortcuts(defaults: defaults)
        XCTAssertEqual(first.chords[.keepAwake], custom)
        first.shutdown()
        defaults.set(Data(), forKey: "key.keepAwake")
        let relaunched = Shortcuts(defaults: defaults)
        XCTAssertNil(relaunched.chords[.keepAwake])
        relaunched.shutdown()
    }
}
