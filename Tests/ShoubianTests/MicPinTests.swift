import AppKit
import Carbon
import CoreAudio
import XCTest
@testable import Shoubian

@MainActor private final class MicPinTestClock {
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
        try? await Task.sleep(for: .milliseconds(2))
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

@MainActor private final class MicPinTestHAL: MicPinHAL {
    var list: [MicPinDevice] = []
    var current: UInt32?
    var listError = false
    var defaultError = false
    var listenFailures = 0
    var listReads = 0
    var defaultReads = 0
    var starts = 0
    var stops = 0
    var requests: [UInt32] = []
    var writes: [UInt32] = []
    var writeBehavior: ((MicPinDevice) async throws -> Void)?
    var beforeWrite: ((MicPinDevice) -> Void)?
    private(set) var receiver: (@Sendable (MicPinEvent) -> Void)?

    func devices() async throws -> [MicPinDevice] {
        listReads += 1
        if listError { throw MicPinIssue.read }
        return list
    }

    func defaultInput() async throws -> UInt32? {
        defaultReads += 1
        if defaultError { throw MicPinIssue.read }
        return current
    }

    func setDefaultInput(_ device: MicPinDevice) async throws {
        requests.append(device.id)
        beforeWrite?(device)
        let matches = list.filter { $0.matches(uid: device.uid) }
        guard matches.count == 1, matches.first?.id == device.id, matches.first?.isSelectable == true else {
            throw MicPinIssue.write
        }
        writes.append(device.id)
        if let writeBehavior { try await writeBehavior(device) }
        else { current = device.id }
    }

    func startListening(_ send: @escaping @Sendable (MicPinEvent) -> Void) throws {
        starts += 1
        if listenFailures > 0 { listenFailures -= 1; throw MicPinIssue.listener }
        receiver = send
    }

    func stopListening() {
        if receiver != nil { stops += 1 }
        receiver = nil
    }

    func emit(_ event: MicPinEvent) { receiver?(event) }
}

@MainActor private final class MicPinFixture {
    let suite = UUID().uuidString
    let defaults: UserDefaults
    let clock = MicPinTestClock()
    let hal = MicPinTestHAL()
    lazy var pin = makePin()

    init() { defaults = UserDefaults(suiteName: suite)! }

    func makePin() -> MicPin {
        let clock = self.clock
        return MicPin(defaults: defaults, hal: hal, now: { clock.now }, sleep: clock.sleep)
    }

    func cleanUp() {
        pin.shutdown()
        hal.beforeWrite = nil
        hal.writeBehavior = nil
        defaults.removePersistentDomain(forName: suite)
    }

    func start(target: MicPinDevice, list: [MicPinDevice], current: UInt32?) async {
        hal.list = list
        hal.current = current
        pin.setEnabled(true)
        await clock.settle()
        pin.selectTarget(uid: target.uid)
        pin.setAutoKeep(true)
        await clock.settle()
    }

    func event(_ event: MicPinEvent) async {
        hal.emit(event)
        await clock.advance(100)
    }
}

private final class MicPinListenerProbe: @unchecked Sendable {
    private struct Registration {
        let queue: DispatchQueue
        let block: CoreAudioMicPinHAL.ListenerBlock
        var address: AudioObjectPropertyAddress
    }

    private let lock = NSLock()
    private var registrations: [Registration] = []
    private var addCalls: [UInt32] = []
    private var removeCalls: [UInt32] = []
    private var events: [MicPinEvent] = []
    private var failedRemoveCalls: Set<Int>
    private let failedAdd: Int?

    init(failedAdd: Int? = nil, failedRemoves: Set<Int> = []) {
        self.failedAdd = failedAdd
        failedRemoveCalls = failedRemoves
    }

    var added: [UInt32] { lock.withLock { addCalls } }
    var removed: [UInt32] { lock.withLock { removeCalls } }
    var received: [MicPinEvent] { lock.withLock { events } }
    var activeCount: Int { lock.withLock { registrations.count } }

    func add(_ address: AudioObjectPropertyAddress, _ queue: DispatchQueue,
             _ block: @escaping CoreAudioMicPinHAL.ListenerBlock) -> OSStatus {
        lock.withLock {
            addCalls.append(address.mSelector)
            if addCalls.count == failedAdd { return OSStatus(paramErr) }
            XCTAssertEqual(address.mScope, kAudioObjectPropertyScopeGlobal)
            XCTAssertEqual(address.mElement, kAudioObjectPropertyElementMain)
            registrations.append(Registration(queue: queue, block: block, address: address))
            return noErr
        }
    }

    func remove(_ address: AudioObjectPropertyAddress, _ queue: DispatchQueue,
                _ block: @escaping CoreAudioMicPinHAL.ListenerBlock) -> OSStatus {
        lock.withLock {
            removeCalls.append(address.mSelector)
            let identity = unsafeBitCast(block, to: UnsafeRawPointer.self)
            guard let index = registrations.firstIndex(where: {
                $0.address.mSelector == address.mSelector && $0.address.mScope == address.mScope &&
                $0.address.mElement == address.mElement && $0.queue === queue &&
                unsafeBitCast($0.block, to: UnsafeRawPointer.self) == identity
            }) else {
                XCTFail("注销时必须使用原地址、队列及 block")
                return OSStatus(paramErr)
            }
            if failedRemoveCalls.remove(removeCalls.count) != nil { return OSStatus(paramErr) }
            registrations.remove(at: index)
            return noErr
        }
    }

    func deliverRegisteredCallbacks() {
        let current = lock.withLock { registrations }
        for registration in current {
            registration.queue.sync {
                var address = registration.address
                registration.block(1, &address)
            }
        }
    }

    func receive(_ event: MicPinEvent) { lock.withLock { events.append(event) } }

    @MainActor func makeHAL() -> CoreAudioMicPinHAL {
        CoreAudioMicPinHAL(addListener: { self.add($0, $1, $2) }, removeListener: { self.remove($0, $1, $2) })
    }
}

@MainActor final class MicPinTests: XCTestCase {
    private func device(_ id: UInt32, _ uid: String, name: String = "测试麦克风",
                        transport: UInt32 = kAudioDeviceTransportTypeUSB, channels: Int = 1,
                        alive: Bool = true, canBeDefault: Bool = true) -> MicPinDevice {
        MicPinDevice(id: id, uid: uid, name: name, transport: transport, inputChannels: channels,
                     isAlive: alive, canBeDefault: canBeDefault)
    }

    func testInputChannelCountSumsMultipleBuffersAndRejectsTruncation() throws {
        let header = try XCTUnwrap(MemoryLayout<AudioBufferList>.offset(of: \.mBuffers))
        let stride = MemoryLayout<AudioBuffer>.stride
        let size = header + 3 * stride
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { buffer.deallocate() }
        buffer.storeBytes(of: UInt32(3), as: UInt32.self)
        for (index, channels) in [UInt32(2), 0, 3].enumerated() {
            buffer.storeBytes(of: AudioBuffer(mNumberChannels: channels, mDataByteSize: 0, mData: nil),
                              toByteOffset: header + index * stride, as: AudioBuffer.self)
        }
        XCTAssertEqual(try CoreAudioMicPinHAL.inputChannelCount(in: .init(start: buffer, count: size)), 5)
        XCTAssertThrowsError(try CoreAudioMicPinHAL.inputChannelCount(in: .init(start: buffer, count: size - 1)))
        XCTAssertThrowsError(try CoreAudioMicPinHAL.inputChannelCount(in: .init(start: buffer, count: header - 1)))
        buffer.storeBytes(of: UInt32(0), as: UInt32.self)
        XCTAssertEqual(try CoreAudioMicPinHAL.inputChannelCount(in: .init(start: buffer, count: header)), 0)
    }

    func testEnumerationFiltersAndFirstSelectionOnlyWritesWhileGuarding() async {
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let a = device(1, "a", name: "同名\u{001b}")
        let b = device(2, "b", name: "同名")
        f.hal.list = [b, a, device(3, "output", channels: 0), device(4, "hdmi", transport: kAudioDeviceTransportTypeHDMI),
                      device(5, "stale", alive: false), device(6, "ineligible", canBeDefault: false),
                      device(7, " "), device(8, "duplicate"), device(9, "duplicate")]
        f.hal.current = b.id
        XCTAssertEqual(f.pin.state.phase, .disabled)
        XCTAssertEqual(f.hal.listReads, 0)
        f.pin.setEnabled(true)
        await f.clock.settle()
        XCTAssertEqual(f.pin.state.phase, .unselected)
        XCTAssertEqual(f.pin.state.devices, [a, b])
        XCTAssertEqual(f.pin.state.currentUID, b.uid)
        XCTAssertEqual(a.name, b.name)
        for uid in ["output", "hdmi", "stale", "ineligible", " ", "duplicate"] { f.pin.selectTarget(uid: uid) }
        f.pin.setAutoKeep(true)
        XCTAssertNil(f.pin.state.targetUID)
        f.pin.selectTarget(uid: a.uid)
        XCTAssertEqual(f.pin.state.phase, .off)
        XCTAssertEqual(f.hal.starts, 0)
        XCTAssertTrue(f.hal.writes.isEmpty)
        f.pin.setAutoKeep(true)
        await f.clock.settle()
        XCTAssertEqual(f.pin.state.phase, .switching)
        XCTAssertEqual(f.hal.writes, [a.id])
        await f.clock.advance(100)
        XCTAssertEqual(f.pin.state.phase, .pinned)
        XCTAssertEqual(f.pin.state.currentUID, a.uid)
        f.pin.selectTarget(uid: a.uid)
        await f.clock.settle()
        XCTAssertEqual(f.hal.writes, [a.id])
        XCTAssertEqual(f.hal.starts, 1)
    }

    func testUIDMatchingIsExactAndDuplicateTargetDoesNotTriggerFallback() async {
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let a = device(1, "\u{00E9}")
        let b = device(2, "e\u{0301}")
        let builtIn = device(3, "built-in", transport: kAudioDeviceTransportTypeBuiltIn)
        await f.start(target: b, list: [a, b, builtIn], current: a.id)
        await f.clock.advance(100)
        XCTAssertEqual(f.hal.writes, [b.id])
        f.hal.list.append(device(4, b.uid))
        f.hal.current = a.id
        await f.event(.devices)
        XCTAssertEqual(f.pin.state.phase, .failed(.read))
        XCTAssertFalse(f.pin.state.targetIsOffline)
        XCTAssertEqual(f.hal.writes, [b.id])
    }

    func testBothEventsUseTrailing100MillisecondsAndEchoDoesNotCount() async {
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let a = device(1, "a")
        let bluetooth = device(2, "bluetooth", transport: kAudioDeviceTransportTypeBluetooth)
        await f.start(target: a, list: [a, bluetooth], current: a.id)
        let before = f.hal.listReads
        f.hal.current = bluetooth.id
        f.hal.emit(.defaultInput)
        await f.clock.advance(80)
        f.hal.emit(.devices)
        await f.clock.advance(99)
        XCTAssertEqual(f.hal.listReads, before)
        XCTAssertTrue(f.hal.writes.isEmpty)
        await f.clock.advance(1)
        XCTAssertEqual(f.hal.listReads, before + 1)
        XCTAssertEqual(f.hal.writes, [a.id])
        f.hal.emit(.defaultInput)
        await f.clock.advance(100)
        XCTAssertEqual(f.pin.state.phase, .pinned)
        let idleReads = f.hal.listReads
        await f.clock.advance(20_000)
        XCTAssertEqual(f.hal.listReads, idleReads)
        XCTAssertEqual(f.hal.writes, [a.id])
    }

    func testWriteErrorIsAcceptedAfterConfirmedReadBack() async {
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let a = device(1, "a")
        f.hal.writeBehavior = { f.hal.current = $0.id; throw MicPinIssue.write }
        await f.start(target: a, list: [a], current: nil)
        await f.clock.advance(100)
        XCTAssertEqual(f.pin.state.phase, .pinned)
        XCTAssertEqual(f.hal.writes, [a.id])
    }

    func testDelayedReadBackUsesSecondReadWithoutRepeatingWrite() async {
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let a = device(1, "a")
        f.hal.writeBehavior = { _ in }
        await f.start(target: a, list: [a], current: nil)
        f.hal.defaultError = true
        await f.clock.advance(100)
        XCTAssertEqual(f.pin.state.phase, .switching)
        XCTAssertNil(f.pin.state.currentUID)
        f.hal.defaultError = false
        f.hal.current = a.id
        await f.clock.advance(199)
        XCTAssertEqual(f.pin.state.phase, .switching)
        await f.clock.advance(1)
        XCTAssertEqual(f.pin.state.phase, .pinned)
        XCTAssertEqual(f.hal.writes, [a.id])
    }

    func testThreeWritesExhaustBudgetAndLateConfirmationClearsFailure() async {
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let a = device(1, "a")
        f.hal.writeBehavior = { _ in }
        await f.start(target: a, list: [a], current: nil)
        await f.clock.advance(100)
        await f.clock.advance(200)
        await f.clock.advance(299)
        XCTAssertEqual(f.hal.writes, [a.id])
        await f.clock.advance(1)
        XCTAssertEqual(f.hal.writes, [a.id, a.id])
        await f.clock.advance(100)
        await f.clock.advance(200)
        await f.clock.advance(999)
        XCTAssertEqual(f.hal.writes.count, 2)
        await f.clock.advance(1)
        XCTAssertEqual(f.hal.writes.count, 3)
        await f.clock.advance(100)
        await f.clock.advance(200)
        XCTAssertEqual(f.pin.state.phase, .failed(.write))
        await f.event(.defaultInput)
        await f.event(.devices)
        XCTAssertEqual(f.hal.writes.count, 3)
        f.hal.current = a.id
        await f.event(.defaultInput)
        XCTAssertEqual(f.pin.state.phase, .pinned)
        XCTAssertEqual(f.hal.writes.count, 3)
    }

    func testListAndDefaultReadErrorsKeepLastTrustedListAndDoNotWrite() async {
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let a = device(1, "a")
        let builtIn = device(2, "built-in", transport: kAudioDeviceTransportTypeBuiltIn)
        await f.start(target: a, list: [a, builtIn], current: a.id)
        f.hal.list = [builtIn]
        f.hal.current = nil
        f.hal.listError = true
        await f.event(.devices)
        XCTAssertEqual(f.pin.state.phase, .failed(.read))
        XCTAssertEqual(f.pin.state.devices, [a, builtIn])
        XCTAssertFalse(f.pin.state.targetIsOffline)
        XCTAssertNil(f.pin.state.currentUID)
        f.hal.listError = false
        f.hal.defaultError = true
        await f.event(.defaultInput)
        XCTAssertEqual(f.pin.state.phase, .failed(.read))
        XCTAssertEqual(f.pin.state.devices, [a, builtIn])
        XCTAssertTrue(f.hal.writes.isEmpty)
        f.hal.defaultError = false
        await f.event(.defaultInput)
        await f.clock.advance(100)
        XCTAssertEqual(f.pin.state.phase, .fallback)
        XCTAssertEqual(f.hal.writes, [builtIn.id])
    }

    func testStaleDeviceIDIsRejectedAndRefreshedBeforeWriting() async {
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let a = device(1, "a")
        let reconnected = device(3, "a")
        f.hal.beforeWrite = { device in
            if device.id == a.id { f.hal.list = [reconnected]; f.hal.emit(.devices) }
        }
        await f.start(target: a, list: [a], current: nil)
        XCTAssertEqual(f.hal.requests, [a.id])
        XCTAssertTrue(f.hal.writes.isEmpty)
        await f.clock.advance(100)
        XCTAssertEqual(f.hal.requests, [a.id, reconnected.id])
        await f.clock.advance(100)
        XCTAssertEqual(f.pin.state.phase, .pinned)
        XCTAssertEqual(f.hal.writes, [reconnected.id])
    }

    func testDeviceChangeDuringWriteBackoffRechecksWithoutRetryingOldInput() async {
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let a = device(1, "a")
        let builtIn = device(2, "built-in", transport: kAudioDeviceTransportTypeBuiltIn)
        f.hal.writeBehavior = { device in
            if device.id == a.id { throw MicPinIssue.write }
            f.hal.current = device.id
        }
        await f.start(target: a, list: [a, builtIn], current: nil)
        await f.clock.advance(100)
        await f.clock.advance(200)
        f.hal.list.append(device(3, "unrelated"))
        await f.event(.devices)
        XCTAssertEqual(f.hal.requests, [a.id])
        f.hal.list.removeAll { $0.id == a.id }
        await f.event(.devices)
        XCTAssertEqual(f.hal.requests, [a.id, builtIn.id])
        await f.clock.advance(100)
        XCTAssertEqual(f.pin.state.phase, .fallback)
        XCTAssertEqual(f.hal.requests, [a.id, builtIn.id])
    }

    func testChangingSelectionWhileWriteIsInFlightDiscardsOldResultAndKeepsListener() async {
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let a = device(1, "a"), b = device(2, "b")
        var oldWrite: CheckedContinuation<Void, Never>?
        f.hal.writeBehavior = { device in
            if device.id == a.id { await withCheckedContinuation { oldWrite = $0 } }
            f.hal.current = device.id
        }
        await f.start(target: a, list: [a, b], current: nil)
        f.pin.selectTarget(uid: b.uid)
        await f.clock.settle()
        XCTAssertEqual(f.hal.writes, [a.id])
        XCTAssertEqual(f.pin.state.targetUID, b.uid)
        oldWrite?.resume()
        await f.clock.settle()
        XCTAssertEqual(f.hal.writes, [a.id, b.id])
        await f.clock.advance(100)
        XCTAssertEqual(f.pin.state.phase, .pinned)
        XCTAssertEqual(f.pin.state.currentUID, b.uid)
        XCTAssertEqual(f.hal.starts, 1)
    }

    func testClosingResettingAndShuttingDownCancelInFlightWritesAndLateCallbacks() async {
        for stop in ["off", "reset", "shutdown"] {
            let f = MicPinFixture()
            defer { f.cleanUp() }
            let a = device(1, "a")
            var oldWrite: CheckedContinuation<Void, Never>?
            f.hal.writeBehavior = { _ in await withCheckedContinuation { oldWrite = $0 }; throw MicPinIssue.write }
            await f.start(target: a, list: [a], current: nil)
            let callback = f.hal.receiver
            switch stop {
            case "off": f.pin.setAutoKeep(false)
            case "reset": f.pin.reset()
            default: f.pin.shutdown()
            }
            let settled = f.pin.state
            let reads = f.hal.listReads
            oldWrite?.resume()
            callback?(.devices)
            await f.clock.advance(20_000)
            XCTAssertEqual(f.pin.state, settled, stop)
            XCTAssertEqual(f.hal.listReads, reads, stop)
            XCTAssertEqual(f.hal.writes, [a.id], stop)
            XCTAssertEqual(f.hal.stops, 1, stop)
            if stop == "reset" {
                for key in ["micPin.targetUID", "micPin.targetName", "micPin.autoKeep"] {
                    XCTAssertNil(f.defaults.object(forKey: key))
                }
            }
            if stop == "shutdown" {
                f.pin.setEnabled(true)
                f.pin.reconcile()
                await f.clock.advance(100)
                XCTAssertEqual(f.pin.state, settled)
            }
        }
    }

    private func takeOver(_ f: MicPinFixture, with device: MicPinDevice) async {
        f.hal.current = device.id
        await f.event(.defaultInput)
        await f.clock.advance(100)
    }

    func testFourthTakeoverPausesUntilReconnectReselectOrReopen() async {
        for restart in ["reconnect", "same selection", "different selection", "reopen"] {
            let f = MicPinFixture()
            defer { f.cleanUp() }
            let a = device(1, "a"), b = device(2, "b"), c = device(3, "c")
            await f.start(target: a, list: [a, b, c], current: a.id)
            for count in 1...3 {
                await takeOver(f, with: b)
                XCTAssertEqual(f.pin.state.phase, .pinned)
                XCTAssertEqual(f.hal.writes.count, count)
            }
            await takeOver(f, with: b)
            XCTAssertEqual(f.pin.state.phase, .suppressed)
            XCTAssertEqual(f.pin.state.currentUID, b.uid)
            XCTAssertTrue(f.pin.state.autoKeep)
            XCTAssertEqual(f.hal.writes, [a.id, a.id, a.id])
            await f.clock.advance(10_000)
            f.hal.list.append(device(4, "unrelated"))
            await f.event(.devices)
            f.pin.reconcile()
            await f.clock.advance(100)
            XCTAssertEqual(f.pin.state.phase, .suppressed, restart)
            XCTAssertEqual(f.hal.writes.count, 3, restart)
            let expected: MicPinDevice
            switch restart {
            case "reconnect":
                expected = device(11, a.uid)
                f.hal.list = [expected, b, c]
                await f.event(.devices)
            case "same selection":
                expected = a
                f.pin.selectTarget(uid: a.uid)
            case "different selection":
                expected = c
                f.pin.selectTarget(uid: c.uid)
            default:
                expected = a
                f.pin.setAutoKeep(false)
                f.pin.setAutoKeep(true)
            }
            await f.clock.advance(100)
            XCTAssertEqual(f.pin.state.phase, .pinned, restart)
            XCTAssertEqual(f.hal.writes, [a.id, a.id, a.id, expected.id], restart)
        }
    }

    func testSlidingWindowExcludesTakeoverExactlyTenSecondsOld() async {
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let a = device(1, "a"), b = device(2, "b")
        await f.start(target: a, list: [a, b], current: a.id)
        await takeOver(f, with: b)
        await takeOver(f, with: b)
        await takeOver(f, with: b)
        await f.clock.advance(9_400)
        await takeOver(f, with: b)
        XCTAssertEqual(f.hal.writes.count, 4)
        XCTAssertEqual(f.pin.state.phase, .pinned)
        await takeOver(f, with: b)
        XCTAssertEqual(f.hal.writes.count, 5)
        XCTAssertEqual(f.pin.state.phase, .pinned)
        await takeOver(f, with: b)
        await takeOver(f, with: b)
        XCTAssertEqual(f.hal.writes.count, 6)
        XCTAssertEqual(f.pin.state.phase, .suppressed)
    }

    func testDeviceLossPrefersCurrentBuiltInAndOtherwiseUsesStableUIDOrder() async {
        for loss in ["unplugged", "inactive", "no channels"] {
            let f = MicPinFixture()
            defer { f.cleanUp() }
            let a = device(1, "a", name: "目标麦克风")
            let builtIn = device(2, "internal-a", transport: kAudioDeviceTransportTypeBuiltIn)
            let otherBuiltIn = device(3, "internal-b", transport: kAudioDeviceTransportTypeBuiltIn)
            let disguised = device(4, "bluetooth", name: "内建麦克风", transport: kAudioDeviceTransportTypeBluetooth)
            await f.start(target: a, list: [a, builtIn, otherBuiltIn, disguised], current: a.id)
            f.hal.list = [otherBuiltIn, disguised, builtIn]
            if loss == "inactive" { f.hal.list.append(device(a.id, a.uid, alive: false)) }
            if loss == "no channels" { f.hal.list.append(device(a.id, a.uid, channels: 0)) }
            f.hal.current = otherBuiltIn.id
            await f.event(.devices)
            XCTAssertEqual(f.pin.state.phase, .fallback, loss)
            XCTAssertTrue(f.pin.state.targetIsOffline, loss)
            XCTAssertTrue(f.hal.writes.isEmpty, loss)
            f.hal.current = disguised.id
            await f.event(.defaultInput)
            await f.clock.advance(100)
            XCTAssertEqual(f.hal.writes, [builtIn.id], loss)
            XCTAssertEqual(f.pin.state.currentUID, builtIn.uid, loss)
            XCTAssertEqual(f.pin.state.targetName, a.name, loss)
            let reconnected = device(11, a.uid, name: "重连的目标")
            f.hal.list = [reconnected, otherBuiltIn, disguised, builtIn]
            await f.event(.devices)
            await f.clock.advance(100)
            XCTAssertEqual(f.hal.writes, [builtIn.id, reconnected.id], loss)
            XCTAssertEqual(f.pin.state.phase, .pinned, loss)
            XCTAssertFalse(f.pin.state.targetIsOffline, loss)
            XCTAssertEqual(f.defaults.string(forKey: "micPin.targetName"), reconnected.name, loss)
        }
    }

    func testOfflineMemorySurvivesRestartAndNeverFallsBackToDisguisedBluetooth() async {
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let a = device(1, "external", name: "离线目标")
        let bluetooth = device(2, "bluetooth", name: "内建麦克风", transport: kAudioDeviceTransportTypeBluetooth)
        await f.start(target: a, list: [a, bluetooth], current: a.id)
        f.pin.shutdown()
        let relaunched = f.makePin()
        defer { relaunched.shutdown() }
        XCTAssertEqual(relaunched.state.targetUID, a.uid)
        XCTAssertEqual(relaunched.state.targetName, a.name)
        XCTAssertTrue(relaunched.state.autoKeep)
        XCTAssertFalse(relaunched.state.targetIsOffline)
        f.hal.list = [bluetooth]
        f.hal.current = bluetooth.id
        relaunched.setEnabled(true)
        await f.clock.settle()
        XCTAssertEqual(relaunched.state.phase, .offline)
        XCTAssertEqual(relaunched.state.currentUID, bluetooth.uid)
        XCTAssertTrue(relaunched.state.targetIsOffline)
        f.hal.list = []
        f.hal.current = nil
        await f.event(.devices)
        XCTAssertEqual(relaunched.state.phase, .offline)
        XCTAssertTrue(f.hal.writes.isEmpty)
        let reconnected = device(11, a.uid)
        f.hal.list = [bluetooth, reconnected]
        await f.event(.devices)
        await f.clock.advance(100)
        XCTAssertEqual(relaunched.state.phase, .pinned)
        XCTAssertEqual(f.hal.writes, [reconnected.id])
    }

    func testClearingOrReplacingOfflineTargetIgnoresOldReconnect() async {
        for replace in [false, true] {
            let f = MicPinFixture()
            defer { f.cleanUp() }
            let a = device(1, "a"), b = device(2, "b")
            await f.start(target: a, list: [a, b], current: a.id)
            f.hal.list = [b]
            f.hal.current = b.id
            await f.event(.devices)
            XCTAssertEqual(f.pin.state.phase, .offline)
            f.pin.selectTarget(uid: replace ? b.uid : nil)
            await f.clock.settle()
            f.hal.list.append(device(11, a.uid))
            await f.event(.devices)
            XCTAssertEqual(f.pin.state.phase, replace ? .pinned : .unselected)
            XCTAssertEqual(f.pin.state.targetUID, replace ? b.uid : nil)
            XCTAssertTrue(f.hal.writes.isEmpty)
        }
    }

    func testListenerBackoffRecoversOrStopsAfterFourAttemptsAndWakeRetries() async {
        for failures in [3, 4] {
            let f = MicPinFixture()
            defer { f.cleanUp() }
            let a = device(1, "a")
            f.hal.listenFailures = failures
            await f.start(target: a, list: [a], current: nil)
            XCTAssertEqual(f.hal.starts, 1)
            for (index, delay) in [300, 1_000, 3_000].enumerated() {
                await f.clock.advance(delay - 1)
                XCTAssertEqual(f.hal.starts, index + 1)
                XCTAssertTrue(f.hal.writes.isEmpty)
                await f.clock.advance(1)
                XCTAssertEqual(f.hal.starts, index + 2)
            }
            if failures == 4 {
                XCTAssertEqual(f.pin.state.phase, .failed(.listener))
                XCTAssertTrue(f.hal.writes.isEmpty)
                await f.clock.advance(10_000)
                XCTAssertEqual(f.hal.starts, 4)
                f.pin.reconcile()
                await f.clock.advance(100)
                XCTAssertEqual(f.hal.starts, 5)
            }
            await f.clock.advance(100)
            XCTAssertEqual(f.pin.state.phase, .pinned)
            XCTAssertEqual(f.hal.writes, [a.id])
        }
    }

    func testCoreAudioListenerPairRollsBackOnEitherRegistrationFailure() throws {
        let devices = kAudioHardwarePropertyDevices
        let input = kAudioHardwarePropertyDefaultInputDevice
        for failed in [1, 2] {
            let probe = MicPinListenerProbe(failedAdd: failed)
            let hal = probe.makeHAL()
            let receive: @Sendable (MicPinEvent) -> Void = { probe.receive($0) }
            XCTAssertThrowsError(try hal.startListening(receive))
            XCTAssertEqual(probe.added, failed == 1 ? [devices] : [devices, input])
            XCTAssertEqual(probe.removed, failed == 1 ? [] : [devices])
            XCTAssertEqual(probe.activeCount, 0)
            try hal.startListening(receive)
            try hal.startListening(receive)
            XCTAssertEqual(probe.added.count, failed + 2)
            probe.deliverRegisteredCallbacks()
            XCTAssertEqual(probe.received, [.devices, .defaultInput])
            hal.stopListening()
            hal.stopListening()
            XCTAssertEqual(probe.activeCount, 0)
            XCTAssertEqual(probe.removed.suffix(2), [devices, input])
        }
    }

    func testCoreAudioRetainsFailedUnregisterAndBlocksDuplicateListenersUntilCleanup() throws {
        let probe = MicPinListenerProbe(failedRemoves: [1, 3])
        let hal = probe.makeHAL()
        let receive: @Sendable (MicPinEvent) -> Void = { probe.receive($0) }
        let devices = kAudioHardwarePropertyDevices
        let input = kAudioHardwarePropertyDefaultInputDevice
        try hal.startListening(receive)
        hal.stopListening()
        XCTAssertEqual(probe.activeCount, 1)
        XCTAssertEqual(probe.removed, [devices, input])
        probe.deliverRegisteredCallbacks()
        XCTAssertTrue(probe.received.isEmpty)
        XCTAssertThrowsError(try hal.startListening(receive))
        XCTAssertEqual(probe.added, [devices, input])
        XCTAssertEqual(probe.removed, [devices, input, devices])
        hal.stopListening()
        XCTAssertEqual(probe.removed, [devices, input, devices, devices])
        XCTAssertEqual(probe.activeCount, 0)
        try hal.startListening(receive)
        probe.deliverRegisteredCallbacks()
        XCTAssertEqual(probe.received, [.devices, .defaultInput])
        hal.stopListening()
        XCTAssertEqual(probe.activeCount, 0)
    }

    func testCorruptPreferencesAndRepeatedLifecycleOperations() async {
        for uid: Any in [" \n", 42] {
            let f = MicPinFixture()
            defer { f.cleanUp() }
            f.defaults.set(uid, forKey: "micPin.targetUID")
            f.defaults.set("孤立的名称", forKey: "micPin.targetName")
            f.defaults.set(true, forKey: "micPin.autoKeep")
            XCTAssertNil(f.pin.state.targetUID)
            XCTAssertNil(f.pin.state.targetName)
            XCTAssertFalse(f.pin.state.autoKeep)
        }

        let f = MicPinFixture()
        defer { f.cleanUp() }
        f.defaults.set("a", forKey: "micPin.targetUID")
        f.defaults.set(23, forKey: "micPin.targetName")
        f.defaults.set(1, forKey: "micPin.autoKeep")
        XCTAssertEqual(f.pin.state.targetName, "所选麦克风")
        XCTAssertFalse(f.pin.state.autoKeep)
        let a = device(1, "a"), b = device(2, "b")
        await f.start(target: a, list: [a, b], current: a.id)
        f.pin.setAutoKeep(true)
        f.pin.setEnabled(true)
        XCTAssertEqual(f.hal.starts, 1)
        let late = f.hal.receiver
        f.pin.setEnabled(false)
        f.pin.setEnabled(false)
        f.pin.selectTarget(uid: b.uid)
        f.pin.setAutoKeep(false)
        XCTAssertEqual(f.hal.stops, 1)
        XCTAssertEqual(f.pin.state.phase, .disabled)
        XCTAssertTrue(f.pin.state.autoKeep)
        XCTAssertEqual(f.pin.state.targetUID, a.uid)
        f.pin.setEnabled(true)
        await f.clock.settle()
        let reads = f.hal.listReads
        late?(.defaultInput)
        await f.clock.advance(100)
        XCTAssertEqual(f.hal.listReads, reads)
        XCTAssertEqual(f.hal.starts, 2)
        f.pin.setAutoKeep(false)
        f.pin.setAutoKeep(false)
        XCTAssertEqual(f.hal.stops, 2)
        XCTAssertTrue(f.hal.writes.isEmpty)
    }

    func testWakeNotificationsRecoverMissedChangesAndPageRefreshDoesNotWrite() async {
        _ = NSApplication.shared
        let f = MicPinFixture()
        let app = AppDelegate(micPin: f.pin)
        defer { f.cleanUp(); app.shortcuts.shutdown() }
        let a = device(1, "a"), b = device(2, "b")
        await f.start(target: a, list: [a, b], current: a.id)
        f.hal.current = b.id
        f.pin.refreshDevices()
        await f.clock.settle()
        XCTAssertEqual(f.pin.state.currentUID, b.uid)
        XCTAssertTrue(f.hal.writes.isEmpty)
        for (selector, name) in [("systemDidWake:", NSWorkspace.didWakeNotification),
                                 ("screensDidWake:", NSWorkspace.screensDidWakeNotification)] {
            f.hal.current = b.id
            let reads = f.hal.listReads
            let note = Notification(name: name)
            _ = app.perform(NSSelectorFromString(selector), with: note)
            _ = app.perform(NSSelectorFromString(selector), with: note)
            await f.clock.advance(99)
            XCTAssertEqual(f.hal.listReads, reads)
            await f.clock.advance(1)
            XCTAssertEqual(f.hal.listReads, reads + 1)
            await f.clock.advance(100)
            XCTAssertEqual(f.pin.state.phase, .pinned)
        }
        XCTAssertEqual(f.hal.writes, [a.id, a.id])
        XCTAssertEqual(f.hal.starts, 1)
    }

    func testAppInvocationAndCancelledResetOrQuitKeepGuardUntilTermination() async throws {
        _ = NSApplication.shared
        let f = MicPinFixture()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let organizer = OrganizerController(database: root.appendingPathComponent("organizer.sqlite"))
        let app = AppDelegate(organizer: organizer, micPin: f.pin)
        defer { f.cleanUp(); app.workspaceWindow?.close(); app.shortcuts.shutdown() }
        let a = device(1, "a"), b = device(2, "b")
        await f.start(target: a, list: [a, b], current: a.id)
        app.invoke(.micPin)
        XCTAssertFalse(f.pin.state.autoKeep)
        app.disabled.insert(ToolAction.micPin.module)
        app.invoke(.micPin)
        XCTAssertFalse(f.pin.state.autoKeep)
        app.disabled.remove(ToolAction.micPin.module)
        app.invoke(.micPin)
        await f.clock.settle()
        XCTAssertEqual(f.pin.state.phase, .pinned)

        func cancelAlert() -> Timer {
            let timer = Timer(timeInterval: 0.01, repeats: true) { timer in
                MainActor.assumeIsolated {
                    guard NSApp.modalWindow != nil else { return }
                    timer.invalidate()
                    NSApp.stopModal(withCode: .alertFirstButtonReturn)
                }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            return timer
        }

        let resetAlert = cancelAlert()
        app.reset()
        resetAlert.invalidate()
        XCTAssertEqual(f.pin.state.phase, .pinned)
        XCTAssertEqual(f.defaults.string(forKey: "micPin.targetUID"), a.uid)
        organizer.quickTodo = "未保存的待办"
        let quitAlert = cancelAlert()
        XCTAssertEqual(app.applicationShouldTerminate(NSApp), .terminateCancel)
        quitAlert.invalidate()
        XCTAssertEqual(f.pin.state.phase, .pinned)
        await takeOver(f, with: b)
        XCTAssertEqual(f.hal.writes, [a.id])
        organizer.quickTodo = ""
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        XCTAssertEqual(f.pin.state.phase, .disabled)
        XCTAssertNil(f.hal.receiver)
        XCTAssertEqual(f.defaults.string(forKey: "micPin.targetUID"), a.uid)
    }

    func testCarbonIDsAndDispatchKeepEveryOldPositionAndUse37ForMicPin() throws {
        _ = NSApplication.shared
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let oldTools: [ToolAction] = [.menu, .clipboard, .capture, .regionTranslation, .regionOCR, .selectionTranslation,
                                      .translate, .pins, .todo, .notes, .recording, .audioRecording, .proxy, .brightness,
                                      .transfer, .cleanMode, .keepAwake]
        let oldWindows: [WindowCommand] = [.left, .right, .top, .bottom, .topLeft, .topRight, .bottomLeft, .bottomRight,
                                           .leftThird, .leftTwoThirds, .middleThird, .rightTwoThirds, .rightThird,
                                           .nextDisplay, .previousDisplay, .maximize, .windowFullScreen, .center, .restore]
        let expected = oldTools + oldWindows.map(ToolAction.window) + [.micPin]
        XCTAssertEqual(ToolAction.allCases, expected)
        XCTAssertEqual(ToolAction.tools, oldTools + [.micPin])
        XCTAssertEqual(WorkspacePage.allCases.prefix(9), [.home, .capture, .translation, .recording, .clipboard,
                                                         .organizer, .windows, .brightness, .proxy])
        XCTAssertEqual(WorkspacePage.allCases.map(\.shortcutKey).filter { !$0.isEmpty }, (1...9).map(String.init))

        var IDs: [UInt32] = []
        let keys = Shortcuts(defaults: f.defaults, registerHotKey: { _, _, id, _, flags, result in
            XCTAssertEqual(flags, OptionBits(kEventHotKeyExclusive))
            IDs.append(id.id)
            result?.pointee = OpaquePointer(bitPattern: Int(id.id))
            return noErr
        }, unregisterHotKey: { _ in noErr })
        defer { keys.shutdown() }
        for (index, action) in expected.enumerated() {
            XCTAssertTrue(keys.set(action, KeyChord(code: UInt32(100 + index), modifiers: UInt32(cmdKey), label: "键")))
        }
        XCTAssertEqual(IDs, Array(1...37))
        var invoked: [ToolAction] = []
        var recorded: [KeyChord] = []
        keys.invoke = { invoked.append($0) }
        func send(_ number: Int, down: Bool) throws {
            var event: EventRef?
            let kind = down ? kEventHotKeyPressed : kEventHotKeyReleased
            XCTAssertEqual(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), 0, 0, &event), noErr)
            let press = try XCTUnwrap(event)
            defer { ReleaseEvent(press) }
            var id = EventHotKeyID(signature: 0x53424b59, id: UInt32(number))
            XCTAssertEqual(SetEventParameter(press, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                             MemoryLayout<EventHotKeyID>.size, &id), noErr)
            XCTAssertEqual(SendEventToEventTarget(press, GetApplicationEventTarget()), noErr)
        }
        for number in 1...37 {
            try send(number, down: true)
            try send(number, down: false)
        }
        XCTAssertEqual(invoked, expected)
        try send(37, down: true)
        try send(37, down: true)
        keys.unregister(.micPin)
        try send(37, down: true)
        try send(37, down: false)
        XCTAssertEqual(invoked, expected + [.micPin, .micPin])
        keys.recordBinding = { recorded.append($0) }
        try send(37, down: true)
        XCTAssertEqual(recorded, [try XCTUnwrap(keys.chords[.micPin])])
        XCTAssertEqual(invoked, expected + [.micPin, .micPin])
    }

    func testCustomClearedConflictAndDisabledMicPinBindingsSurviveUpgrade() throws {
        _ = NSApplication.shared
        let f = MicPinFixture()
        defer { f.cleanUp() }
        let action = ToolAction.micPin
        let key = "key.micPin"
        let custom = KeyChord(code: 17, modifiers: UInt32(cmdKey), label: "T")
        var failRegistration = false
        let register: Shortcuts.RegisterHotKey = { _, _, id, _, _, result in
            XCTAssertEqual(id.id, 37)
            if failRegistration { return OSStatus(eventHotKeyExistsErr) }
            result?.pointee = OpaquePointer(bitPattern: Int(id.id))
            return noErr
        }
        let keys = Shortcuts(defaults: f.defaults, registerHotKey: register, unregisterHotKey: { _ in noErr })
        defer { keys.shutdown() }
        XCTAssertNil(keys.chords[action])
        XCTAssertTrue(keys.set(action, custom))
        keys.sync { _ in false }
        XCTAssertFalse(keys.isRegistered(action))
        XCTAssertEqual(keys.chords[action], custom)
        keys.sync { $0 == action }
        XCTAssertTrue(keys.isRegistered(action))
        XCTAssertFalse(keys.set(action, ToolAction.capture.initial))
        failRegistration = true
        XCTAssertFalse(keys.set(action, KeyChord(code: 18, modifiers: UInt32(cmdKey), label: "1")))
        XCTAssertEqual(keys.chords[action], custom)
        XCTAssertTrue(keys.isRegistered(action))
        let saved = Shortcuts(defaults: f.defaults)
        XCTAssertEqual(saved.chords[action], custom)
        saved.shutdown()
        XCTAssertTrue(keys.set(action, nil))
        XCTAssertEqual(f.defaults.data(forKey: key), Data())
        let cleared = Shortcuts(defaults: f.defaults)
        defer { cleared.shutdown() }
        XCTAssertNil(cleared.chords[action])
        XCTAssertTrue(keys.restoreDefault(for: action))
        XCTAssertNil(f.defaults.object(forKey: key))
    }
}
