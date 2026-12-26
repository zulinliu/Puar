import AppKit
import Combine
import Foundation

enum CleanModePhase: Equatable { case idle, starting, locked, stopping }
enum CleanModeIssue: Error, Equatable { case accessibilityRequired, permissionRevoked, tapUnavailable, tapLost, overlayUnavailable }
enum CleanModeSignal: Equatable, Sendable { case escapeDown(TimeInterval), interrupt, lost }
enum CleanModeInput: Equatable, Sendable { case escapeDown(repeating: Bool), escapeUp, otherDown, otherUp, flagsChanged, systemDefined, pointer, other }

struct CleanModeFilter {
    private(set) var escapeIsDown = false
    private(set) var lastEscapeAt: TimeInterval?
    mutating func handle(_ input: CleanModeInput, at time: TimeInterval) -> (suppress: Bool, signal: CleanModeSignal?) {
        switch input {
        case .escapeDown(let repeating):
            guard !repeating, !escapeIsDown else { return (true, nil) }
            escapeIsDown = true
            lastEscapeAt = time
            return (true, .escapeDown(time))
        case .escapeUp: escapeIsDown = false; return (true, nil)
        case .otherDown, .flagsChanged, .systemDefined: escapeIsDown = false; lastEscapeAt = nil; return (true, .interrupt)
        case .otherUp: return (true, nil)
        case .pointer, .other: return (false, nil)
        }
    }
}

@MainActor protocol CleanModeTapping: AnyObject {
    func start(send: @escaping @MainActor (CleanModeSignal) -> Void) async throws
    var isEnabled: Bool { get }
    func activate() throws
    func stop()
}
@MainActor protocol CleanModeCovering: AnyObject {
    func sync(mode: CleanMode, unlock: @escaping @MainActor () -> Void) throws
    func closeAll()
}

@MainActor final class CleanMode: ObservableObject {
    @Published private(set) var phase: CleanModePhase = .idle
    @Published private(set) var escapeCount = 0
    var onIssue: (@MainActor (CleanModeIssue) -> Void)?
    private let tap: CleanModeTapping
    private let overlays: CleanModeCovering
    private let trusted: () -> Bool
    private let now: () -> TimeInterval
    private var session = UUID()
    private var enabled = true
    private var shutDown = false
    private var lastEscape: TimeInterval?
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var operation: Task<Void, Never>?

    init(tap: CleanModeTapping? = nil, overlays: CleanModeCovering? = nil, trusted: @escaping () -> Bool = { PermissionState.current().accessibility }, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.tap = tap ?? CleanModeTap(); self.overlays = overlays ?? CleanModeOverlay(); self.trusted = trusted; self.now = now
    }
    func setEnabled(_ value: Bool) { enabled = value; if !value { stop() } }
    func start() {
        guard enabled, !shutDown, phase == .idle else { return }
        guard trusted() else { onIssue?(.accessibilityRequired); return }
        session = UUID(); let activeSession = session; phase = .starting
        operation = Task { [weak self] in
            guard let self else { return }
            do {
                try await tap.start { [weak self] signal in self?.receive(signal, session: activeSession) }
                guard session == activeSession, phase == .starting else { tap.stop(); return }
                guard trusted() else { fail(.permissionRevoked, session: activeSession); return }
                do { try overlays.sync(mode: self) { [weak self] in guard let self, self.session == activeSession else { return }; self.unlock() } }
                catch { fail(.overlayUnavailable, session: activeSession); return }
                do { try tap.activate() }
                catch { fail(.tapUnavailable, session: activeSession); return }
                guard tap.isEnabled else { fail(.tapUnavailable, session: activeSession); return }
                phase = .locked; installObservers(session: activeSession)
            } catch { fail(.tapUnavailable, session: activeSession) }
        }
    }
    func unlock() { stop() }
    func stop() {
        guard phase != .idle, phase != .stopping else { return }
        phase = .stopping; session = UUID(); operation?.cancel(); operation = nil
        tap.stop(); removeObservers(); overlays.closeAll(); escapeCount = 0; lastEscape = nil; phase = .idle
    }
    func shutdown() { guard !shutDown else { return }; shutDown = true; stop() }
    func tick() {
        guard phase == .locked else { return }
        guard trusted() else { fail(.permissionRevoked, session: session); return }
        guard tap.isEnabled else { fail(.tapLost, session: session); return }
        if let lastEscape, now() - lastEscape >= 1.5 { self.lastEscape = nil; escapeCount = 0 }
        do { try overlays.sync(mode: self) { [weak self] in self?.unlock() } }
        catch { fail(.overlayUnavailable, session: session) }
    }
    private func receive(_ signal: CleanModeSignal, session activeSession: UUID) {
        guard session == activeSession, phase == .locked else { return }
        switch signal {
        case .escapeDown(let time):
            if let lastEscape, time - lastEscape >= 1.5 { escapeCount = 0 }
            escapeCount = min(5, escapeCount + 1); lastEscape = time
            if escapeCount == 5 { unlock() }
        case .interrupt: escapeCount = 0; lastEscape = nil
        case .lost: fail(.tapLost, session: activeSession)
        }
    }
    private func fail(_ issue: CleanModeIssue, session activeSession: UUID) {
        guard session == activeSession, phase != .idle, phase != .stopping else { return }
        stop(); onIssue?(issue)
    }
    private func installObservers(session activeSession: UUID) {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { guard let self, self.session == activeSession else { return }; self.syncScreens(session: activeSession) }
        })
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { guard let self, self.session == activeSession else { return }; self.tick() }
        })
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { guard let self, self.session == activeSession else { return }; self.tick() }
        }
    }
    private func syncScreens(session activeSession: UUID) {
        guard session == activeSession, phase == .locked else { return }
        do { try overlays.sync(mode: self) { [weak self] in self?.unlock() } }
        catch { fail(.overlayUnavailable, session: activeSession) }
    }
    private func removeObservers() { timer?.invalidate(); timer = nil; observers.forEach(NotificationCenter.default.removeObserver); observers.removeAll() }
}
