import CoreAudio
import XCTest
@testable import Shoubian

@MainActor
private final class MicPinQAClock {
    private struct Waiter {
        let deadline: ContinuousClock.Instant
        let continuation: CheckedContinuation<Void, Error>
    }

    var now = ContinuousClock().now
    private var waiters: [UUID: Waiter] = [:]

    func sleep(_ duration: Duration) async throws {
        let id = UUID()
        let deadline = now.advanced(by: duration)
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { waiters[id] = Waiter(deadline: deadline, continuation: $0) }
        } onCancel: {
            Task { @MainActor in self.waiters.removeValue(forKey: id)?.continuation.resume(throwing: CancellationError()) }
        }
    }

    func settle() async {
        for _ in 0..<4 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(1))
    }

    func advance(_ milliseconds: Int) async {
        await settle()
        now = now.advanced(by: .milliseconds(milliseconds))
        for (id, waiter) in waiters where waiter.deadline <= now {
            waiters.removeValue(forKey: id)
            waiter.continuation.resume()
        }
        await settle()
    }
}

@MainActor
final class MicPinQATests: XCTestCase {
    private final class QAHAL: MicPinHAL {
        var devices: [MicPinDevice] = []
        var current: AudioDeviceID?
        var writes: [AudioDeviceID] = []
        private(set) var receiver: (@Sendable (MicPinEvent) -> Void)?

        func devices() async throws -> [MicPinDevice] { devices }

        func defaultInput() async throws -> AudioDeviceID? { current }

        func setDefaultInput(_ device: MicPinDevice) async throws {
            writes.append(device.id)
            current = device.id
        }

        func startListening(_ send: @escaping @Sendable (MicPinEvent) -> Void) throws {
            receiver = send
        }

        func stopListening() { receiver = nil }
    }

    @MainActor private final class Fixture {
        let suite = "MicPinQATests." + UUID().uuidString
        let defaults: UserDefaults
        let hal = QAHAL()
        let clock = MicPinQAClock()
        lazy var pin = makePin()

        func makePin() -> MicPin {
            let clock = self.clock
            return MicPin(defaults: defaults, hal: hal, now: { clock.now }, sleep: clock.sleep)
        }

        init() { defaults = UserDefaults(suiteName: suite)! }

        func cleanUp() {
            pin.shutdown()
            defaults.removePersistentDomain(forName: suite)
        }
    }

    private func device(_ id: UInt32, _ uid: String, name: String = "合成麦克风",
                        transport: UInt32 = kAudioDeviceTransportTypeUSB,
                        channels: Int = 1, alive: Bool = true, canBeDefault: Bool = true) -> MicPinDevice {
        MicPinDevice(id: id, uid: uid, name: name, transport: transport,
                     inputChannels: channels, isAlive: alive, canBeDefault: canBeDefault)
    }

    func testUnsafeUIDBlankNamesAndIneligibleDevicesNeverBecomeTargets() async {
        let fixture = Fixture()
        defer { fixture.cleanUp() }
        let unsafeUID = device(1, " \t\r\n", name: "\u{0007}坏名称")
        let ineligible = device(2, "ineligible", name: "\u{001B}失活", alive: false)
        let output = device(3, "output", channels: 0)
        let blankName = device(4, "blank-name", name: "")
        fixture.hal.devices = [unsafeUID, ineligible, output, blankName]
        fixture.hal.current = output.id
        fixture.pin.setEnabled(true)
        await fixture.clock.advance(100)

        XCTAssertEqual(fixture.pin.state.devices, [blankName])
        XCTAssertEqual(blankName.name, "所选麦克风")
        XCTAssertEqual(fixture.pin.state.currentUID, output.uid)
        XCTAssertEqual(fixture.pin.state.phase, .unselected)
        for uid in [unsafeUID.uid, ineligible.uid, output.uid, ""] {
            fixture.pin.selectTarget(uid: uid)
            fixture.pin.setAutoKeep(true)
        }
        XCTAssertNil(fixture.pin.state.targetUID)
        XCTAssertNil(fixture.pin.state.targetName)
        XCTAssertFalse(fixture.pin.state.autoKeep)
        XCTAssertTrue(fixture.hal.writes.isEmpty)
    }

    func testSelectionPersistsOnlyTypedContractKeysAndResetClearsThem() async {
        let fixture = Fixture()
        defer { fixture.cleanUp() }
        let target = device(1, "qa-target", name: "独立\u{0000}补测麦")
        fixture.hal.devices = [target]
        fixture.hal.current = nil
        fixture.pin.setEnabled(true)
        await fixture.clock.advance(100)
        fixture.pin.selectTarget(uid: target.uid)

        XCTAssertEqual(fixture.pin.state.targetUID, "qa-target")
        XCTAssertEqual(fixture.pin.state.targetName, "独立补测麦")
        XCTAssertEqual(fixture.defaults.string(forKey: "micPin.targetUID"), "qa-target")
        XCTAssertEqual(fixture.defaults.string(forKey: "micPin.targetName"), "独立补测麦")
        XCTAssertTrue(fixture.pin.state.autoKeep == false)
        let savedSwitch = fixture.defaults.object(forKey: "micPin.autoKeep") as? NSNumber
        XCTAssertEqual(savedSwitch?.boolValue, false)

        fixture.pin.setAutoKeep(true)
        await fixture.clock.advance(100)
        XCTAssertEqual(fixture.pin.state.phase, .pinned)
        XCTAssertEqual(fixture.pin.state.autoKeep, true)
        XCTAssertEqual(fixture.defaults.object(forKey: "micPin.autoKeep") as? NSNumber, NSNumber(value: true))
        XCTAssertEqual(fixture.defaults.object(forKey: "micPin.targetUID") as? String, "qa-target")

        fixture.pin.reset()
        for key in ["micPin.targetUID", "micPin.targetName", "micPin.autoKeep"] {
            XCTAssertNil(fixture.defaults.object(forKey: key))
        }
        XCTAssertNil(fixture.pin.state.targetUID)
        XCTAssertNil(fixture.pin.state.targetName)
        XCTAssertFalse(fixture.pin.state.autoKeep)
    }

    func testGuardOffKeepsUserInputAndReenableIgnoresOfflineSubstitute() async {
        let fixture = Fixture()
        defer { fixture.cleanUp() }
        let target = device(1, "external")
        let builtIn = device(2, "built-in", transport: kAudioDeviceTransportTypeBuiltIn)
        let disguised = device(3, "bluetooth", name: "内建麦克风", transport: kAudioDeviceTransportTypeBluetooth)
        fixture.hal.devices = [target, builtIn, disguised]
        fixture.hal.current = target.id
        fixture.pin.setEnabled(true)
        await fixture.clock.advance(100)
        fixture.pin.selectTarget(uid: target.uid)
        fixture.pin.setAutoKeep(true)
        await fixture.clock.advance(100)
        XCTAssertEqual(fixture.pin.state.phase, .pinned)
        XCTAssertTrue(fixture.hal.writes.isEmpty)

        fixture.hal.devices = [builtIn, disguised]
        fixture.hal.current = builtIn.id
        fixture.hal.receiver?(.devices)
        await fixture.clock.advance(100)
        XCTAssertEqual(fixture.pin.state.phase, .fallback)
        XCTAssertTrue(fixture.pin.state.targetIsOffline)

        fixture.pin.setAutoKeep(false)
        XCTAssertEqual(fixture.pin.state.phase, .off)
        XCTAssertTrue(fixture.pin.state.targetIsOffline)
        XCTAssertNil(fixture.hal.receiver)
        fixture.hal.current = disguised.id
        fixture.hal.receiver?(.defaultInput)
        fixture.pin.reconcile()
        fixture.pin.refreshDevices()
        XCTAssertEqual(fixture.pin.state.phase, .off)
        XCTAssertEqual(fixture.hal.current, disguised.id)
        XCTAssertTrue(fixture.hal.writes.isEmpty)

        fixture.pin.setAutoKeep(true)
        await fixture.clock.advance(100)
        XCTAssertEqual(fixture.pin.state.phase, .fallback)
        XCTAssertEqual(fixture.hal.current, builtIn.id)
        XCTAssertEqual(fixture.hal.writes, [builtIn.id])
        XCTAssertTrue(fixture.pin.state.targetIsOffline)
        XCTAssertEqual(fixture.pin.state.targetName, "合成麦克风")
    }
}
