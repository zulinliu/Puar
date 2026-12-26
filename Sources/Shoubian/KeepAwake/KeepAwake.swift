import Combine
import Foundation

enum KeepAwakeMode: String, CaseIterable { case system, display }
enum KeepAwakeDuration: Int, CaseIterable { case continuous = 0, minutes30 = 1800, hour1 = 3600, hours2 = 7200, hours4 = 14400 }
enum KeepAwakePhase { case idle, active, stopping }

struct KeepAwakeState: Equatable {
    var phase: KeepAwakePhase
    var mode: KeepAwakeMode
    var duration: KeepAwakeDuration
    var remainingSeconds: Int?
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.phase == rhs.phase && lhs.mode == rhs.mode && lhs.duration == rhs.duration && lhs.remainingSeconds == rhs.remainingSeconds
    }
}

enum KeepAwakeIssue: Error, Equatable { case startFailed, switchFailed, assertionLost, releaseFailed }

@MainActor
final class KeepAwake: ObservableObject {
    @Published private(set) var state: KeepAwakeState
    var onIssue: (@MainActor (KeepAwakeIssue) -> Void)?
    private let defaults: UserDefaults
    private let assertions: KeepAwakeAsserting
    private let now: () -> ContinuousClock.Instant
    private let automaticTicks: Bool
    private var held: [UInt32] = []
    private var deadline: ContinuousClock.Instant?
    private var timer: Timer?
    private var generation = UUID()
    private var enabled = true
    private var shutDown = false
    private var releaseIssueReported = false

    init(defaults: UserDefaults = .standard, assertions: KeepAwakeAsserting? = nil,
         now: @escaping () -> ContinuousClock.Instant = { ContinuousClock().now }, automaticTicks: Bool = true) {
        self.defaults = defaults
        self.assertions = assertions ?? IOKeepAwakeAsserting()
        self.now = now
        self.automaticTicks = automaticTicks
        let savedMode = defaults.object(forKey: "keepAwake.mode") as? String
        let savedDuration = defaults.object(forKey: "keepAwake.duration") as? Int
        state = KeepAwakeState(phase: .idle, mode: savedMode.flatMap(KeepAwakeMode.init(rawValue:)) ?? .system,
                               duration: savedDuration.flatMap(KeepAwakeDuration.init(rawValue:)) ?? .continuous,
                               remainingSeconds: nil)
    }

    func toggle() { if state.phase == .active { stop() } else { start() } }
    func setEnabled(_ value: Bool) { enabled = value; if !value { stop() } }
    func stop() { guard state.phase != .idle, state.phase != .stopping else { return }; beginStopping(issue: nil) }
    func reset() {
        stop()
        defaults.removeObject(forKey: "keepAwake.mode")
        defaults.removeObject(forKey: "keepAwake.duration")
        update(phase: state.phase == .stopping ? .stopping : .idle, mode: .system, duration: .continuous, remaining: .some(nil))
    }
    func shutdown() { guard !shutDown else { return }; shutDown = true; enabled = false; beginStopping(issue: nil) }

    func setMode(_ mode: KeepAwakeMode) {
        settleExpiration()
        guard mode != state.mode else { return }
        guard state.phase == .active else {
            persist(mode: mode, duration: state.duration)
            update(mode: mode)
            return
        }
        guard let oldID = held.last else { return }
        let oldMode = state.mode
        let newID: UInt32
        do { newID = try assertions.create(mode) }
        catch { onIssue?(.switchFailed); return }
        guard !isExpired else { rollback(newID); beginStopping(issue: nil); return }
        do { try assertions.release(oldID) }
        catch {
            rollback(newID)
            guard state.phase != .stopping else { return }
            if (try? assertions.isActive(oldID, mode: oldMode)) != true { beginStopping(issue: .assertionLost) }
            else { onIssue?(.switchFailed) }
            return
        }
        held.removeAll { $0 == oldID }
        held.append(newID)
        guard !isExpired else { beginStopping(issue: nil); return }
        persist(mode: mode, duration: state.duration)
        update(mode: mode)
        publishActive()
        scheduleTick()
    }

    func setDuration(_ duration: KeepAwakeDuration) {
        settleExpiration()
        guard duration != state.duration else { return }
        if state.phase == .active { deadline = duration == .continuous ? nil : now().advanced(by: .seconds(duration.rawValue)) }
        persist(mode: state.mode, duration: duration)
        if state.phase == .active { update(duration: duration); publishActive(); scheduleTick() }
        else { update(duration: duration, remaining: .some(nil)) }
    }

    func tick() {
        guard state.phase != .idle else { return }
        if state.phase == .stopping { releaseHeld(); return }
        settleExpiration()
    }

    func reconcile() {
        settleExpiration()
        guard state.phase == .active, let id = held.last else { return }
        do {
            guard try assertions.isActive(id, mode: state.mode) else { beginStopping(issue: .assertionLost); return }
        } catch { beginStopping(issue: .assertionLost) }
    }

    private var isExpired: Bool { deadline.map { $0 <= now() } ?? false }

    private func start() {
        guard enabled, !shutDown, state.phase == .idle else { return }
        let id: UInt32
        do { id = try assertions.create(state.mode) }
        catch { onIssue?(.startFailed); return }
        held = [id]
        deadline = state.duration == .continuous ? nil : now().advanced(by: .seconds(state.duration.rawValue))
        generation = UUID()
        publishActive()
        scheduleTick()
    }

    private func settleExpiration() {
        guard state.phase == .active else { return }
        if isExpired { beginStopping(issue: nil) }
        else { publishActive(); scheduleTick() }
    }

    private func beginStopping(issue: KeepAwakeIssue?) {
        generation = UUID()
        timer?.invalidate()
        timer = nil
        deadline = nil
        if held.isEmpty { update(phase: .idle, remaining: .some(nil)) }
        else { update(phase: .stopping, remaining: .some(nil)); releaseHeld() }
        if let issue { onIssue?(issue) }
    }

    private func releaseHeld() {
        let pending = held
        for id in pending {
            do { try assertions.release(id); held.removeAll { $0 == id } }
            catch { }
        }
        if held.isEmpty {
            releaseIssueReported = false
            timer?.invalidate()
            timer = nil
            update(phase: .idle, remaining: .some(nil))
        } else {
            update(phase: .stopping, remaining: .some(nil))
            if !releaseIssueReported { releaseIssueReported = true; onIssue?(.releaseFailed) }
            scheduleTick()
        }
    }

    private func rollback(_ id: UInt32) {
        do { try assertions.release(id) }
        catch {
            held.append(id)
            generation = UUID()
            timer?.invalidate()
            deadline = nil
            update(phase: .stopping, remaining: .some(nil))
            if !releaseIssueReported { releaseIssueReported = true; onIssue?(.releaseFailed) }
            scheduleTick()
        }
    }

    private func publishActive() {
        let remaining: Int? = deadline.map { max(1, Int(ceil(now().duration(to: $0).secondsDouble))) }
        update(phase: .active, remaining: remaining.map(Optional.some) ?? .some(nil))
    }

    private func scheduleTick() {
        guard automaticTicks else { return }
        timer?.invalidate()
        let token = generation
        let interval = deadline.map { min(1, max(0.01, now().duration(to: $0).secondsDouble)) } ?? 1
        let next = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { guard let self, self.generation == token else { return }; self.tick() }
        }
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }

    private func persist(mode: KeepAwakeMode, duration: KeepAwakeDuration) {
        defaults.set(mode.rawValue, forKey: "keepAwake.mode")
        defaults.set(duration.rawValue, forKey: "keepAwake.duration")
    }

    private func update(phase: KeepAwakePhase? = nil, mode: KeepAwakeMode? = nil,
                        duration: KeepAwakeDuration? = nil, remaining: Int?? = nil) {
        state = KeepAwakeState(phase: phase ?? state.phase, mode: mode ?? state.mode,
                               duration: duration ?? state.duration, remainingSeconds: remaining ?? state.remainingSeconds)
    }
}

private extension Duration {
    var secondsDouble: Double {
        let value = components
        return Double(value.seconds) + Double(value.attoseconds) / 1e18
    }
}
