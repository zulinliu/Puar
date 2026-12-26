import Darwin
import os

final class CleanModeEmergencyRelease: @unchecked Sendable {
    static let shared = CleanModeEmergencyRelease()
    private struct State { var installed = false; var actions = [@Sendable () -> Void]() }
    private let state = OSAllocatedUnfairLock(initialState: State())

    func register(_ action: @escaping @Sendable () -> Void) {
        let install = state.withLock { value -> Bool in
            value.actions.append(action)
            guard !value.installed else { return false }
            value.installed = true
            return true
        }
        if install { atexit { CleanModeEmergencyRelease.shared.release() } }
    }

    func release() {
        let actions = state.withLock { $0.actions }
        actions.forEach { $0() }
    }
}
