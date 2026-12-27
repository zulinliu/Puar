import Combine
import CoreAudio
import Foundation

enum MicPinIssue: Error, Equatable, Sendable { case read, write, listener }

enum MicPinPhase: Equatable, Sendable {
    case disabled, unselected, off, switching, pinned, fallback, offline, suppressed
    case failed(MicPinIssue)
}

struct MicPinState: Equatable, Sendable {
    var phase: MicPinPhase
    var devices: [MicPinDevice]
    var currentUID: String?
    var targetUID: String?
    var targetName: String?
    var autoKeep: Bool
    var targetIsOffline = false
}

@MainActor final class MicPin: ObservableObject {
    @Published private(set) var state: MicPinState

    private enum Preference {
        static let uid = "micPin.targetUID"
        static let name = "micPin.targetName"
        static let autoKeep = "micPin.autoKeep"
    }

    private struct Identity: Hashable {
        let id: AudioDeviceID
        let uid: Data

        init(_ device: MicPinDevice) {
            id = device.id
            uid = Data(device.uid.utf8)
        }
    }

    private struct Snapshot {
        let devices: [MicPinDevice]
        let defaultID: AudioDeviceID?
        let current: MicPinDevice?
        let ambiguous: Set<Data>

        init(_ devices: [MicPinDevice], defaultID: AudioDeviceID?) {
            let byUID = Dictionary(grouping: devices, by: { Data($0.uid.utf8) })
            ambiguous = Set(byUID.filter { $0.value.count > 1 }.keys)
            self.devices = devices.filter { $0.isSelectable && byUID[Data($0.uid.utf8)]?.count == 1 }
                .sorted { $0.uid.utf8.lexicographicallyPrecedes($1.uid.utf8) }
            self.defaultID = defaultID
            current = devices.first { $0.id == defaultID && MicPinDevice.validUID($0.uid) }
        }

        func selected(_ uid: String?) -> MicPinDevice? {
            guard let uid else { return nil }
            return devices.first { $0.matches(uid: uid) }
        }

        func effective(_ uid: String?) -> MicPinDevice? {
            if let target = selected(uid) { return target }
            let builtIn = devices.filter(\.isBuiltIn)
            return builtIn.first { $0.id == defaultID } ?? builtIn.first
        }

        func confirms(_ device: MicPinDevice) -> Bool { current.map(Identity.init) == Identity(device) }
    }

    private struct WriteFailure: Equatable {
        let inputs: [Identity]
        let defaultID: AudioDeviceID?
        let current: Identity?

        init(_ snapshot: Snapshot) {
            inputs = snapshot.devices.map(Identity.init)
            defaultID = snapshot.defaultID
            current = snapshot.current.map(Identity.init)
        }
    }

    private struct History {
        var confirmed = false
        var takeovers: [ContinuousClock.Instant] = []
        var suppressed = false

        mutating func observeMismatch(at time: ContinuousClock.Instant) {
            guard confirmed, !suppressed else { return }
            confirmed = false
            takeovers.removeAll { $0.duration(to: time) >= .seconds(10) }
            takeovers.append(time)
            suppressed = takeovers.count >= 4
        }
    }

    private enum Verification: Int {
        case refresh, event, forced
    }

    private let defaults: UserDefaults
    private let hal: MicPinHAL
    private let now: () -> ContinuousClock.Instant
    private let sleep: (Duration) async throws -> Void
    private var enabled = false
    private var permanentlyStopped = false
    private var workGeneration = UUID()
    private var listenerGeneration = UUID()
    private var work: Task<Void, Never>?
    private var debounce: Task<Void, Never>?
    private var retryWait: Task<Void, Error>?
    private var retryDeviceRevision: Int?
    private var debounceVerification: Verification = .event
    private var pendingVerification: Verification?
    private var isListening = false
    private var attemptedListening = false
    private var deviceRevision = 0
    private var primaryIdentity: Identity?
    private var effectiveIdentity: Identity?
    private var histories: [Identity: History] = [:]
    private var failedWrite: WriteFailure?

    init(defaults: UserDefaults = .standard, hal: MicPinHAL? = nil,
         now: @escaping () -> ContinuousClock.Instant = { ContinuousClock().now },
         sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.defaults = defaults
        self.hal = hal ?? CoreAudioMicPinHAL()
        self.now = now
        self.sleep = sleep
        let uid = (defaults.object(forKey: Preference.uid) as? String).flatMap { MicPinDevice.validUID($0) ? $0 : nil }
        let name = uid.map { _ in MicPinDevice.displayName(defaults.object(forKey: Preference.name) as? String ?? "") }
        let savedSwitch = defaults.object(forKey: Preference.autoKeep) as? NSNumber
        let autoKeep = savedSwitch.map { CFGetTypeID($0) == CFBooleanGetTypeID() && $0.boolValue } ?? false
        state = MicPinState(phase: .disabled, devices: [], currentUID: nil, targetUID: uid,
                            targetName: name, autoKeep: uid != nil && autoKeep)
    }

    func setEnabled(_ on: Bool) {
        guard !permanentlyStopped, enabled != on else { return }
        enabled = on
        if on {
            publish(isGuarding ? .switching : idlePhase)
            requestVerification(.forced)
        } else {
            stopWorkAndListening()
            var next = state
            next.phase = .disabled
            next.devices = []
            next.currentUID = nil
            next.targetIsOffline = false
            state = next
        }
    }

    func selectTarget(uid: String?) {
        guard enabled, !permanentlyStopped else { return }
        guard let uid else { clearTarget(); return }
        guard let device = state.devices.first(where: { $0.matches(uid: uid) }) else { return }
        invalidateWork()
        var next = state
        next.targetUID = device.uid
        next.targetName = device.name
        next.targetIsOffline = false
        next.phase = next.autoKeep ? .switching : .off
        persist(next)
        state = next
        if isGuarding { requestVerification(.forced) }
    }

    func setAutoKeep(_ on: Bool) {
        guard enabled, !permanentlyStopped, state.targetUID != nil, state.autoKeep != on else { return }
        if on { invalidateWork() } else { stopWorkAndListening() }
        var next = state
        next.autoKeep = on
        next.phase = on ? .switching : .off
        persist(next)
        state = next
        if on { requestVerification(.forced) }
    }

    func reconcile() { scheduleVerification(.forced) }

    func refreshDevices() {
        guard work == nil, debounce == nil else { return }
        requestVerification(.refresh)
    }

    func reset() {
        guard !permanentlyStopped else { return }
        clearTarget()
    }

    func shutdown() {
        guard !permanentlyStopped else { return }
        permanentlyStopped = true
        enabled = false
        stopWorkAndListening()
        publish(.disabled)
    }

    private var isGuarding: Bool { enabled && state.autoKeep && state.targetUID != nil }
    private var idlePhase: MicPinPhase { state.targetUID == nil ? .unselected : .off }

    private func clearTarget() {
        stopWorkAndListening()
        [Preference.uid, Preference.name, Preference.autoKeep].forEach(defaults.removeObject(forKey:))
        var next = state
        next.targetUID = nil
        next.targetName = nil
        next.targetIsOffline = false
        next.autoKeep = false
        next.phase = enabled ? .unselected : .disabled
        state = next
    }

    private func persist(_ selection: MicPinState) {
        defaults.set(selection.targetUID, forKey: Preference.uid)
        defaults.set(selection.targetName, forKey: Preference.name)
        defaults.set(selection.autoKeep, forKey: Preference.autoKeep)
    }

    private func invalidateWork() {
        workGeneration = UUID()
        work?.cancel()
        retryWait?.cancel()
        debounce?.cancel()
        debounce = nil
        debounceVerification = .event
        pendingVerification = nil
        primaryIdentity = nil
        effectiveIdentity = nil
        histories.removeAll()
        failedWrite = nil
    }

    private func stopWorkAndListening() {
        invalidateWork()
        listenerGeneration = UUID()
        isListening = false
        if attemptedListening { hal.stopListening() }
    }

    private func scheduleVerification(_ reason: Verification) {
        guard enabled, !permanentlyStopped else { return }
        debounce?.cancel()
        if pendingVerification == .event { pendingVerification = nil }
        if reason == .forced { debounceVerification = .forced }
        let deadline = now().advanced(by: .milliseconds(100))
        debounce = Task { [weak self] in
            guard let self else { return }
            do {
                let delay = self.now().duration(to: deadline)
                if delay > .zero { try await self.sleep(delay) }
                try Task.checkCancellation()
                let reason = self.debounceVerification
                self.debounce = nil
                self.debounceVerification = .event
                self.requestVerification(reason)
            } catch { }
        }
    }

    private func requestVerification(_ reason: Verification) {
        guard enabled, !permanentlyStopped else { return }
        guard work == nil else {
            if let revision = retryDeviceRevision, revision != deviceRevision { retryWait?.cancel() }
            if reason.rawValue > (pendingVerification?.rawValue ?? -1) { pendingVerification = reason }
            return
        }
        let generation = workGeneration
        work = Task { [weak self] in
            guard let self else { return }
            await self.verify(reason, generation: generation)
            // 已进入系统的写可能在取消后才返回，后继任务等它离开队列再读取。
            self.work = nil
            if let pending = self.pendingVerification {
                self.pendingVerification = nil
                self.requestVerification(pending)
            }
        }
    }

    private func checkWork(_ generation: UUID) throws {
        try Task.checkCancellation()
        guard enabled, workGeneration == generation else { throw CancellationError() }
    }

    private func attachListener(generation: UUID) async throws -> Bool {
        let retryDelays: [Duration] = [.zero, .milliseconds(300), .seconds(1), .seconds(3)]
        for delay in retryDelays {
            if delay > .zero { try await sleep(delay) }
            try checkWork(generation)
            let listener = UUID()
            listenerGeneration = listener
            attemptedListening = true
            do {
                try hal.startListening { [weak self] event in
                    Task { @MainActor [weak self] in
                        guard let self, self.isListening, self.listenerGeneration == listener else { return }
                        if event == .devices { self.deviceRevision += 1 }
                        self.scheduleVerification(.event)
                    }
                }
                isListening = true
                return true
            } catch { continue }
        }
        return false
    }

    private func readSnapshot(generation: UUID) async throws -> Snapshot {
        while true {
            try checkWork(generation)
            let revision = deviceRevision
            let devices = try await hal.devices()
            try checkWork(generation)
            let defaultID = try await hal.defaultInput()
            try checkWork(generation)
            if revision != deviceRevision { continue }
            guard Set(devices.map(\.id)).count == devices.count else { throw MicPinIssue.read }
            let snapshot = Snapshot(devices, defaultID: defaultID)
            if let uid = state.targetUID, snapshot.ambiguous.contains(Data(uid.utf8)) { throw MicPinIssue.read }
            return snapshot
        }
    }

    private func verify(_ reason: Verification, generation: UUID) async {
        do {
            try checkWork(generation)
            if reason == .refresh {
                let snapshot = try await readSnapshot(generation: generation)
                publish(isGuarding ? state.phase : idlePhase, snapshot: snapshot)
                return
            }
            if isGuarding && !isListening {
                if reason != .forced && state.phase == .failed(.listener) { return }
                if try await !attachListener(generation: generation) {
                    let snapshot = try? await readSnapshot(generation: generation)
                    try checkWork(generation)
                    publish(.failed(.listener), snapshot: snapshot, unknown: snapshot == nil)
                    return
                }
            }
            let snapshot = try await readSnapshot(generation: generation)
            if isGuarding {
                if reason == .forced { failedWrite = nil }
                try await enforce(snapshot, generation: generation)
            } else {
                publish(idlePhase, snapshot: snapshot)
            }
        } catch {
            guard (try? checkWork(generation)) != nil else { return }
            publish(reason == .refresh && isGuarding ? state.phase : .failed(.read), unknown: true)
        }
    }

    private func updateHistory(primary: Identity?, effective: Identity?) {
        if primary != primaryIdentity {
            primaryIdentity = primary
            histories.removeAll()
        } else if effective != effectiveIdentity, let previous = effectiveIdentity {
            histories[previous]?.confirmed = false
        }
        effectiveIdentity = effective
    }

    private func enforce(_ initial: Snapshot, generation: UUID) async throws {
        var snapshot = initial
        var attemptedIdentity: Identity?
        var attempts = 0
        while true {
            let target = snapshot.selected(state.targetUID)
            let effective = snapshot.effective(state.targetUID)
            let identity = effective.map(Identity.init)
            updateHistory(primary: target.map(Identity.init), effective: identity)
            guard let effective, let identity else {
                failedWrite = nil
                histories.removeAll()
                publish(.offline, snapshot: snapshot)
                return
            }
            if identity != attemptedIdentity {
                attemptedIdentity = identity
                attempts = 0
            }
            var history = histories[identity] ?? History()
            let confirmed = snapshot.confirms(effective)
            if !confirmed { history.observeMismatch(at: now()) }
            histories[identity] = history
            if history.suppressed {
                publish(.suppressed, snapshot: snapshot)
                return
            }
            if confirmed {
                histories[identity]?.confirmed = true
                failedWrite = nil
                publish(target == nil ? .fallback : .pinned, snapshot: snapshot)
                return
            }
            if failedWrite == WriteFailure(snapshot) {
                publish(.failed(.write), snapshot: snapshot)
                return
            }
            publish(.switching, snapshot: snapshot)
            try checkWork(generation)
            attempts += 1
            // 驱动可能在报告写入错误前已更改默认输入，仍按读回结果确认。
            try? await hal.setDefaultInput(effective)
            try checkWork(generation)
            let confirmation = try await confirm(effective, generation: generation)
            if let latest = confirmation.snapshot { snapshot = latest }
            if confirmation.resolved { continue }
            if attempts == 3 {
                failedWrite = WriteFailure(snapshot)
                publish(.failed(.write), snapshot: confirmation.currentUnknown ? nil : snapshot,
                        unknown: confirmation.currentUnknown)
                return
            }
            let delay: Duration = attempts == 1 ? .milliseconds(300) : .seconds(1)
            snapshot = try await readForRetry(after: delay, device: effective, generation: generation)
        }
    }

    private func confirm(_ device: MicPinDevice, generation: UUID) async throws
        -> (resolved: Bool, snapshot: Snapshot?, currentUnknown: Bool) {
        var latest: Snapshot?
        var currentUnknown = false
        for delay: Duration in [.milliseconds(100), .milliseconds(200)] {
            try await sleep(delay)
            let snapshot = try? await readSnapshot(generation: generation)
            try checkWork(generation)
            currentUnknown = snapshot == nil
            guard let snapshot else { publish(.switching, unknown: true); continue }
            latest = snapshot
            if snapshot.effective(state.targetUID).map(Identity.init) != Identity(device) || snapshot.confirms(device) {
                return (true, snapshot, false)
            }
            publish(.switching, snapshot: snapshot)
        }
        return (false, latest, currentUnknown)
    }

    private func readForRetry(after delay: Duration, device: MicPinDevice, generation: UUID) async throws -> Snapshot {
        let deadline = now().advanced(by: delay)
        while true {
            let remaining = now().duration(to: deadline)
            if remaining > .zero {
                retryDeviceRevision = deviceRevision
                let wait = Task { try await sleep(remaining) }
                retryWait = wait
                // 设备事件可提前复核，原目标仍有效时继续等到原退避期限。
                let result = await wait.result
                retryWait = nil
                retryDeviceRevision = nil
                try checkWork(generation)
                if !wait.isCancelled { try result.get() }
            }
            let snapshot = try await readSnapshot(generation: generation)
            if now() >= deadline || snapshot.effective(state.targetUID).map(Identity.init) != Identity(device) ||
                snapshot.confirms(device) {
                return snapshot
            }
            publish(.switching, snapshot: snapshot)
        }
    }

    private func publish(_ phase: MicPinPhase, snapshot: Snapshot? = nil, unknown: Bool = false) {
        var next = state
        next.phase = phase
        if let snapshot {
            next.devices = snapshot.devices
            next.currentUID = snapshot.current?.uid
            let target = snapshot.selected(next.targetUID)
            next.targetIsOffline = next.targetUID != nil && target == nil
            if let name = target?.name, name != next.targetName {
                next.targetName = name
                defaults.set(name, forKey: Preference.name)
            }
        } else if unknown {
            next.currentUID = nil
            next.targetIsOffline = false
        }
        if next != state { state = next }
    }
}
