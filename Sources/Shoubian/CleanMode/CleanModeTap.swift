import AppKit
import ApplicationServices
import Foundation
import os

@MainActor final class CleanModeTap: CleanModeTapping {
    private final class CallbackContext: @unchecked Sendable {
        let lock: OSAllocatedUnfairLock<State>
        var pointer: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }
        init(_ lock: OSAllocatedUnfairLock<State>) { self.lock = lock }
    }
    private struct State {
        var accepting = false
        var tap: CFMachPort?
        var loop: CFRunLoop?
        var send: (@MainActor (CleanModeSignal) -> Void)?
        var reopened = false
        var lastDisabled: TimeInterval?
        var escapeDown = false
        var finished: DispatchSemaphore?
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    init() {
        let state = self.state
        CleanModeEmergencyRelease.shared.register {
            let loop = state.withLock { value -> CFRunLoop? in
                value.accepting = false
                if let tap = value.tap { CGEvent.tapEnable(tap: tap, enable: false) }
                return value.loop
            }
            if let loop { CFRunLoopStop(loop); CFRunLoopWakeUp(loop) }
        }
    }
    var isEnabled: Bool { state.withLock { $0.accepting && $0.tap.map(CGEvent.tapIsEnabled) == true } }
    func start(send: @escaping @MainActor (CleanModeSignal) -> Void) async throws {
        if let finished = state.withLock({ $0.finished }), !(await Self.waitAsync(finished)) { throw CleanModeIssue.tapUnavailable }
        state.withLock { $0.send = send; $0.accepting = false; $0.reopened = false }
        let ready = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let success = OSAllocatedUnfairLock(initialState: false)
        let lock = state
        let contextObject = CallbackContext(lock)
        _ = Unmanaged.passRetained(contextObject)
        let thread = Thread {
            let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue) |
                (CGEventMask(1) << CGEventType.flagsChanged.rawValue) | (CGEventMask(1) << UInt32(NSEvent.EventType.systemDefined.rawValue))
            let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: Self.callback, userInfo: contextObject.pointer) ??
                CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: Self.callback, userInfo: contextObject.pointer)
            guard let tap, let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
                if let tap { CFMachPortInvalidate(tap) }
                Unmanaged<CallbackContext>.fromOpaque(contextObject.pointer).release()
                ready.signal()
                return
            }
            let loop = CFRunLoopGetCurrent()
            lock.withLock { $0.tap = tap; $0.loop = loop; $0.finished = finished }
            CFRunLoopAddSource(loop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: false)
            success.withLock { $0 = true }
            ready.signal()
            CFRunLoopRun()
            CFRunLoopRemoveSource(loop, source, .commonModes)
            CFRunLoopSourceInvalidate(source)
            CFMachPortInvalidate(tap)
            lock.withLock { $0.tap = nil; $0.loop = nil; $0.accepting = false }
            Unmanaged<CallbackContext>.fromOpaque(contextObject.pointer).release()
            finished.signal()
        }
        thread.name = "com.tiwei.puar.clean-mode-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        guard await Self.waitAsync(ready), success.withLock({ $0 }) else { throw CleanModeIssue.tapUnavailable }
    }
    private nonisolated static func waitUntilReady(_ ready: DispatchSemaphore) -> Bool { ready.wait(timeout: .now() + .seconds(2)) == .success }
    private nonisolated static func waitAsync(_ ready: DispatchSemaphore) async -> Bool { await Task.detached { waitUntilReady(ready) }.value }
    func activate() throws {
        let ok = state.withLock { value -> Bool in
            guard let tap = value.tap else { return false }
            CGEvent.tapEnable(tap: tap, enable: true)
            let enabled = CGEvent.tapIsEnabled(tap: tap)
            value.accepting = enabled
            return enabled
        }
        guard ok else { throw CleanModeIssue.tapUnavailable }
    }
    func stop() {
        let loop = state.withLock { value -> CFRunLoop? in
            value.accepting = false
            if let tap = value.tap { CGEvent.tapEnable(tap: tap, enable: false) }
            return value.loop
        }
        if let loop { CFRunLoopStop(loop); CFRunLoopWakeUp(loop) }
    }
    nonisolated private static let callback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let context = Unmanaged<CallbackContext>.fromOpaque(userInfo).takeUnretainedValue()
        let lock = context.lock
        let result = lock.withLock { state -> (Bool, CleanModeSignal?) in
            guard state.accepting else { return (false, nil) }
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                let time = ProcessInfo.processInfo.systemUptime
                guard !state.reopened, state.lastDisabled.map({ time - $0 >= 1 }) ?? true, let tap = state.tap else { state.accepting = false; return (false, .lost) }
                state.reopened = true
                state.lastDisabled = time
                CGEvent.tapEnable(tap: tap, enable: true)
                guard CGEvent.tapIsEnabled(tap: tap) else { state.accepting = false; return (false, .lost) }
                return (false, .interrupt)
            }
            let signal: CleanModeSignal?
            switch type.rawValue {
            case CGEventType.keyDown.rawValue:
                if event.getIntegerValueField(.keyboardEventKeycode) == 53 {
                    guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0, !state.escapeDown else { return (true, nil) }
                    state.escapeDown = true
                    signal = .escapeDown(ProcessInfo.processInfo.systemUptime)
                } else { state.escapeDown = false; signal = .interrupt }
            case CGEventType.keyUp.rawValue:
                if event.getIntegerValueField(.keyboardEventKeycode) == 53 { state.escapeDown = false }
                signal = nil
            case CGEventType.flagsChanged.rawValue, UInt32(NSEvent.EventType.systemDefined.rawValue):
                state.escapeDown = false
                signal = .interrupt
            default: signal = nil
            }
            return (true, signal)
        }
        if let signal = result.1, let send = lock.withLock({ $0.send }) { Task { @MainActor in send(signal) } }
        return result.0 ? nil : Unmanaged.passUnretained(event)
    }
}
