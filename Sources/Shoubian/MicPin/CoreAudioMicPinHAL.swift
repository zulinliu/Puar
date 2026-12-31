import CoreAudio
import AudioToolbox

@MainActor final class CoreAudioMicPinHAL: MicPinHAL {
    typealias ListenerBlock = @convention(block) (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void
    typealias ListenerOperation = @Sendable (AudioObjectPropertyAddress, DispatchQueue, @escaping ListenerBlock) -> OSStatus

    private let audio: AudioQueue

    init(addListener: @escaping ListenerOperation = AudioQueue.addListener,
         removeListener: @escaping ListenerOperation = AudioQueue.removeListener) {
        audio = AudioQueue(addListener: addListener, removeListener: removeListener)
    }

    func devices() async throws -> [MicPinDevice] { try await audio.run { _ in try AudioQueue.devices() } }

    func defaultInput() async throws -> AudioDeviceID? {
        try await audio.run { _ in
            let id = try AudioQueue.number(AudioQueue.system, AudioQueue.defaultInputAddress)
            return id == kAudioObjectUnknown ? nil : id
        }
    }

    func setDefaultInput(_ device: MicPinDevice) async throws {
        try await audio.run { cancellation in
            let matches = try AudioQueue.devices().filter { $0.matches(uid: device.uid) }
            guard matches.count == 1, matches[0].id == device.id, matches[0].isSelectable else {
                throw MicPinIssue.write
            }
            var address = AudioQueue.defaultInputAddress
            var settable = DarwinBoolean(false)
            guard AudioObjectIsPropertySettable(AudioQueue.system, &address, &settable) == noErr, settable.boolValue else {
                throw MicPinIssue.write
            }
            var id = device.id
            try cancellation.check()
            guard AudioObjectSetPropertyData(AudioQueue.system, &address, 0, nil,
                                             UInt32(MemoryLayout.size(ofValue: id)), &id) == noErr else {
                throw MicPinIssue.write
            }
        }
    }

    func startListening(_ send: @escaping @Sendable (MicPinEvent) -> Void) throws { try audio.startListening(send) }
    func stopListening() { audio.stopListening() }

    // 缓冲区包含可变数量的 AudioBuffer，校验 HAL 实际填写的字节后再访问各项。
    nonisolated static func inputChannelCount(in bytes: UnsafeRawBufferPointer) throws -> Int {
        let header = MemoryLayout<AudioBufferList>.offset(of: \.mBuffers)!
        guard bytes.count >= header, let base = bytes.baseAddress else { throw MicPinIssue.read }
        let count = Int(base.load(as: UInt32.self))
        let stride = MemoryLayout<AudioBuffer>.stride
        guard count <= (bytes.count - header) / stride else { throw MicPinIssue.read }
        return (0..<count).reduce(0) { total, index in
            total + Int(base.load(fromByteOffset: header + index * stride, as: AudioBuffer.self).mNumberChannels)
        }
    }

    private final class Cancellation: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false

        func cancel() { lock.withLock { cancelled = true } }
        func check() throws {
            if lock.withLock({ cancelled }) { throw CancellationError() }
        }
    }

    // CoreAudio 的读写、监听句柄和回调仅在这条队列上访问。
    private final class AudioQueue: @unchecked Sendable {
        private typealias PropertyListenerOperation = @convention(c) (
            AudioObjectID, UnsafePointer<AudioObjectPropertyAddress>, DispatchQueue?, @escaping ListenerBlock
        ) -> OSStatus

        static let system = AudioObjectID(kAudioObjectSystemObject)
        static let defaultInputAddress = address(kAudioHardwarePropertyDefaultInputDevice)
        static let devicesAddress = address(kAudioHardwarePropertyDevices)

        private struct Listener {
            let address: AudioObjectPropertyAddress
            let block: ListenerBlock
        }

        private let queue = DispatchQueue(label: "com.tiwei.puar.mic-pin")
        private let add: ListenerOperation
        private let remove: ListenerOperation
        private var listeners: [Listener] = []
        private var activeRegistration: UUID?

        init(addListener: @escaping ListenerOperation, removeListener: @escaping ListenerOperation) {
            add = addListener
            remove = removeListener
        }

        func run<T: Sendable>(_ operation: @escaping @Sendable (Cancellation) throws -> T) async throws -> T {
            let cancellation = Cancellation()
            return try await withTaskCancellationHandler {
                try Task.checkCancellation()
                return try await withCheckedThrowingContinuation { continuation in
                    queue.async {
                        continuation.resume(with: Result {
                            try cancellation.check()
                            return try operation(cancellation)
                        })
                    }
                }
            } onCancel: {
                cancellation.cancel()
            }
        }

        func startListening(_ send: @escaping @Sendable (MicPinEvent) -> Void) throws {
            try queue.sync {
                guard activeRegistration == nil else { return }
                guard removeListeners() else { throw MicPinIssue.listener }
                let registration = UUID()
                let properties: [(MicPinEvent, AudioObjectPropertyAddress)] = [
                    (.devices, Self.devicesAddress), (.defaultInput, Self.defaultInputAddress)
                ]
                for (event, address) in properties {
                    let block: ListenerBlock = { [weak self] _, _ in
                        guard self?.activeRegistration == registration else { return }
                        send(event)
                    }
                    guard add(address, queue, block) == noErr else {
                        _ = removeListeners()
                        throw MicPinIssue.listener
                    }
                    listeners.append(Listener(address: address, block: block))
                }
                activeRegistration = registration
            }
        }

        func stopListening() {
            queue.sync { _ = removeListeners() }
        }

        private func removeListeners() -> Bool {
            activeRegistration = nil
            listeners = listeners.filter { remove($0.address, queue, $0.block) != noErr }
            return listeners.isEmpty
        }

        // 直接使用 C 函数类型，避免 Swift 为每次传入的闭包创建不同的 block。
        private static let addPropertyListener: PropertyListenerOperation = AudioObjectAddPropertyListenerBlock
        private static let removePropertyListener: PropertyListenerOperation = AudioObjectRemovePropertyListenerBlock

        static let addListener: ListenerOperation = { address, queue, block in
            var address = address
            return addPropertyListener(system, &address, queue, block)
        }

        static let removeListener: ListenerOperation = { address, queue, block in
            var address = address
            return removePropertyListener(system, &address, queue, block)
        }

        static func devices() throws -> [MicPinDevice] {
            let ids = try deviceIDs()
            let devices = try ids.map { id in
                let alive = try number(id, address(kAudioDevicePropertyDeviceIsAlive)) != 0
                let transport = try number(id, address(kAudioDevicePropertyTransportType))
                let uid = try string(id, address(kAudioDevicePropertyDeviceUID))
                let channels = alive && transport != kAudioDeviceTransportTypeHDMI ? try inputChannels(id) : 0
                guard channels > 0, MicPinDevice.validUID(uid) else {
                    return MicPinDevice(id: id, uid: uid, name: "", transport: transport,
                                        inputChannels: channels, isAlive: alive, canBeDefault: false)
                }
                let name = try string(id, address(kAudioObjectPropertyName))
                let canBeDefault = try number(id, address(kAudioDevicePropertyDeviceCanBeDefaultDevice,
                                                          scope: kAudioObjectPropertyScopeInput)) != 0
                return MicPinDevice(id: id, uid: uid, name: name, transport: transport,
                                    inputChannels: channels, isAlive: alive, canBeDefault: canBeDefault)
            }
            guard try ids == deviceIDs() else { throw MicPinIssue.read }
            return devices
        }

        private static func deviceIDs() throws -> [AudioDeviceID] {
            var address = devicesAddress
            var size: UInt32 = 0
            let stride = MemoryLayout<AudioDeviceID>.stride
            guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr,
                  Int(size).isMultiple(of: stride) else { throw MicPinIssue.read }
            guard size > 0 else { return [] }
            var ids = [AudioDeviceID](repeating: 0, count: Int(size) / stride)
            let expectedSize = size
            let status = ids.withUnsafeMutableBytes { buffer in
                AudioObjectGetPropertyData(system, &address, 0, nil, &size, buffer.baseAddress!)
            }
            guard status == noErr, size == expectedSize, !ids.contains(kAudioObjectUnknown), Set(ids).count == ids.count else {
                throw MicPinIssue.read
            }
            return ids.sorted()
        }

        private static func inputChannels(_ id: AudioDeviceID) throws -> Int {
            var address = address(kAudioDevicePropertyStreamConfiguration, scope: kAudioObjectPropertyScopeInput)
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr else { throw MicPinIssue.read }
            let capacity = Int(size)
            let header = MemoryLayout<AudioBufferList>.offset(of: \.mBuffers)!
            guard capacity >= header else { throw MicPinIssue.read }
            let storage = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: MemoryLayout<AudioBufferList>.alignment)
            defer { storage.deallocate() }
            guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, storage) == noErr,
                  size <= capacity else { throw MicPinIssue.read }
            return try inputChannelCount(in: UnsafeRawBufferPointer(start: storage, count: Int(size)))
        }

        static func number(_ id: AudioDeviceID, _ property: AudioObjectPropertyAddress) throws -> UInt32 {
            var address = property
            var number: UInt32 = 0
            var size = UInt32(MemoryLayout.size(ofValue: number))
            guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &number) == noErr,
                  size == MemoryLayout.size(ofValue: number) else { throw MicPinIssue.read }
            return number
        }

        private static func string(_ id: AudioDeviceID, _ property: AudioObjectPropertyAddress) throws -> String {
            var address = property
            var reference: Unmanaged<CFString>?
            var size = UInt32(MemoryLayout.size(ofValue: reference))
            guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &reference) == noErr,
                  let value = reference?.takeRetainedValue(),
                  size == MemoryLayout.size(ofValue: reference) else { throw MicPinIssue.read }
            return value as String
        }

        private static func address(_ selector: AudioObjectPropertySelector,
                                    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        }
    }
}
