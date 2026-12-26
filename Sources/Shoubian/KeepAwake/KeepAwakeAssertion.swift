import Foundation
import IOKit.pwr_mgt

@MainActor
protocol KeepAwakeAsserting {
    func create(_ mode: KeepAwakeMode) throws -> UInt32
    func release(_ id: UInt32) throws
    func isActive(_ id: UInt32, mode: KeepAwakeMode) throws -> Bool
}

@MainActor
final class IOKeepAwakeAsserting: KeepAwakeAsserting {
    private let name = "Puar Keep Awake" as CFString

    func create(_ mode: KeepAwakeMode) throws -> UInt32 {
        let type = (mode == .system ? kIOPMAssertionTypePreventUserIdleSystemSleep : kIOPMAssertionTypePreventUserIdleDisplaySleep) as CFString
        var identifier = IOPMAssertionID(kIOPMNullAssertionID)
        let result = IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn), name, &identifier)
        guard result == kIOReturnSuccess, identifier != kIOPMNullAssertionID else { throw KeepAwakeIssue.startFailed }
        return identifier
    }

    func release(_ id: UInt32) throws {
        let result = IOPMAssertionRelease(IOPMAssertionID(id))
        guard result == kIOReturnSuccess || result == kIOReturnNotFound else { throw KeepAwakeIssue.releaseFailed }
    }

    func isActive(_ id: UInt32, mode: KeepAwakeMode) throws -> Bool {
        guard let properties = IOPMAssertionCopyProperties(IOPMAssertionID(id)) else { return false }
        let values = properties.takeRetainedValue() as NSDictionary
        let type = (mode == .system ? kIOPMAssertionTypePreventUserIdleSystemSleep : kIOPMAssertionTypePreventUserIdleDisplaySleep) as String
        guard let actualType = values[kIOPMAssertionTypeKey as String] as? String else { return false }
        let level = values[kIOPMAssertionLevelKey as String] as? NSNumber
        return actualType == type && level?.intValue == Int(kIOPMAssertionLevelOn)
    }
}
