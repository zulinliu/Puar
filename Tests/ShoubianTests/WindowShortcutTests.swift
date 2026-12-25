import AppKit
import Carbon
import XCTest
@testable import Shoubian

final class WindowShortcutTests: XCTestCase {
    private let action = ToolAction.window(.windowFullScreen)
    private let key = "key.window.windowFullScreen"

    private func symbolicRow(code: UInt32 = 49, modifiers: UInt32 = 6144, enabled: Bool = true) -> [String: Any] {
        [kHISymbolicHotKeyEnabled as String: enabled, kHISymbolicHotKeyCode as String: code,
         kHISymbolicHotKeyModifiers as String: modifiers]
    }

    private func systemBindings(_ rows: [Any], status: OSStatus = noErr) -> [KeyChord] {
        Shortcuts.systemBindings { result in
            result?.pointee = Unmanaged.passRetained(rows as CFArray)
            return status
        }
    }

    private func spaceEvent(_ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                      windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ",
                                      isARepeat: false, keyCode: UInt16(kVK_Space)))
    }

    @MainActor func testRecordingSpaceUsesExactBindingAndHasNoDefault() throws {
        _ = NSApplication.shared
        let event = try spaceEvent([.control, .option])
        let chord = try XCTUnwrap(KeyChord(event: event))
        XCTAssertEqual(chord, WindowCommand.windowFullScreen.chord)
        XCTAssertGreaterThan(ToolAction.allCases.firstIndex(of: action) ?? -1, 0)
        XCTAssertEqual("key." + action.rawValue, key)
        XCTAssertNil(action.initial)
        let plain = try spaceEvent([])
        let shiftOnly = try spaceEvent([.shift])
        XCTAssertNil(KeyChord(event: plain))
        XCTAssertNil(KeyChord(event: shiftOnly))
        XCTAssertTrue(chord.sameBinding(KeyChord(code: 49, modifiers: 6144, label: "Space")))
        XCTAssertFalse(chord.sameBinding(KeyChord(code: 50, modifiers: 6144, label: "空格")))
        XCTAssertFalse(chord.sameBinding(KeyChord(code: 49, modifiers: 6656, label: "空格")))
    }

    func testSystemHotKeySamplesMatchOnlyAnExactEnabledRow() {
        let chord = WindowCommand.windowFullScreen.chord
        let samples: [(UInt32, UInt32, Bool, Bool)] = [
            (49, 4096, true, false), (49, 6144, true, true), (49, 6144, false, false),
            (49, 256, true, false), (49, 2304, true, false), (49, 4352, true, false),
            (49, 4608, false, false), (50, 6144, true, false), (49, 6656, true, false)
        ]
        for (code, modifiers, enabled, matches) in samples {
            let bindings = systemBindings([symbolicRow(code: code, modifiers: modifiers, enabled: enabled)])
            XCTAssertEqual(bindings.count, enabled ? 1 : 0)
            XCTAssertEqual(bindings.contains(where: { $0.sameBinding(chord) }), matches, "\(code)/\(modifiers), \(enabled)")
        }
        var rows = [symbolicRow(enabled: false), symbolicRow(modifiers: 256), symbolicRow(code: 50)]
        XCTAssertFalse(systemBindings(rows).contains { $0.sameBinding(chord) })
        var match = symbolicRow()
        match["label"] = "修改后的标签"
        rows.append(match)
        XCTAssertEqual(systemBindings(rows).filter { $0.sameBinding(chord) }.count, 1)
        XCTAssertTrue(systemBindings(rows, status: OSStatus(paramErr)).isEmpty)
        XCTAssertTrue(Shortcuts.systemBindings { _ in noErr }.isEmpty)
    }

    func testSystemHotKeyListSkipsMalformedRowsWithoutDiscardingValidRows() {
        let fields = [kHISymbolicHotKeyEnabled as String, kHISymbolicHotKeyCode as String,
                      kHISymbolicHotKeyModifiers as String]
        var malformed: [Any] = fields.map { field in
            var row = symbolicRow()
            row.removeValue(forKey: field)
            return row
        }
        for (field, invalid): (String, Any) in [(fields[0], 1), (fields[1], "49"), (fields[2], true),
                                               (fields[2], UInt64(UInt32.max) + 6145)] {
            var row = symbolicRow()
            row[field] = invalid
            malformed.append(row)
        }
        malformed.append("bad row")
        XCTAssertTrue(systemBindings(malformed).isEmpty)
        XCTAssertEqual(systemBindings(malformed + [symbolicRow()]).map(\.code), [49])
    }

    @MainActor func testRecordingConflictAndRegistrationFailuresPreservePriorBinding() throws {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let initial = KeyChord(code: 8, modifiers: 6400, label: "C")
        let oldData = try JSONEncoder().encode(initial)
        defaults.set(oldData, forKey: key)
        let oldRef = try XCTUnwrap(OpaquePointer(bitPattern: 1))
        let newRef = try XCTUnwrap(OpaquePointer(bitPattern: 2))
        let expectedID = try XCTUnwrap(ToolAction.allCases.firstIndex(of: action)) + 1
        var status: OSStatus = noErr
        var nextRef: EventHotKeyRef? = oldRef
        var rows: [[String: Any]] = []
        var readStatus: OSStatus = noErr
        var registrations: [KeyChord] = []
        var unregistered: [EventHotKeyRef?] = []
        let keys = Shortcuts(defaults: defaults, readSystemBindings: { self.systemBindings(rows, status: readStatus) },
                             registerHotKey: { code, mask, eventID, _, flags, ref in
            XCTAssertEqual(eventID.id, UInt32(expectedID))
            XCTAssertEqual(flags, OptionBits(kEventHotKeyExclusive))
            registrations.append(KeyChord(code: code, modifiers: mask, label: ""))
            ref?.pointee = nextRef
            return status
        }, unregisterHotKey: { ref in
            unregistered.append(ref)
            return noErr
        })
        defer { keys.shutdown() }
        keys.sync { $0 == action }
        XCTAssertTrue(keys.isRegistered(action))
        XCTAssertEqual(defaults.data(forKey: key), oldData)

        let chord = try XCTUnwrap(KeyChord(event: spaceEvent([.control, .option])))
        var accepted: Bool?
        keys.recordBinding = { accepted = keys.set(self.action, $0) }
        defer { keys.recordBinding = nil }
        func verifyPriorBinding() {
            XCTAssertTrue(keys.isRegistered(action))
            XCTAssertTrue(unregistered.isEmpty)
            XCTAssertEqual(keys.chords[action], initial)
            XCTAssertEqual(defaults.data(forKey: key), oldData)
        }
        rows = [symbolicRow()]
        keys.recordBinding?(chord)
        XCTAssertEqual(accepted, false)
        XCTAssertEqual(keys.errors[action], "此组合键已用于系统快捷键")
        XCTAssertEqual(registrations.count, 1)
        verifyPriorBinding()

        readStatus = OSStatus(paramErr)
        status = OSStatus(eventHotKeyExistsErr)
        nextRef = nil
        keys.recordBinding?(chord)
        XCTAssertEqual(accepted, false)
        XCTAssertEqual(keys.errors[action], "系统或其他应用已使用此组合键")
        XCTAssertEqual(registrations.count, 2)
        verifyPriorBinding()

        rows = [symbolicRow(enabled: false)]
        readStatus = noErr
        status = noErr
        keys.recordBinding?(chord)
        XCTAssertEqual(accepted, false)
        XCTAssertEqual(keys.errors[action], "系统或其他应用已使用此组合键")
        XCTAssertEqual(registrations.count, 3)
        verifyPriorBinding()

        nextRef = newRef
        keys.recordBinding?(chord)
        XCTAssertEqual(accepted, true)
        XCTAssertEqual(registrations.count, 4)
        XCTAssertTrue(registrations.last?.sameBinding(chord) == true)
        XCTAssertEqual(unregistered, [oldRef])
        XCTAssertTrue(keys.isRegistered(action))
        XCTAssertNil(keys.errors[action])
        let renamed = KeyChord(code: chord.code, modifiers: chord.modifiers, label: "Space")
        XCTAssertTrue(keys.set(action, renamed))
        XCTAssertEqual(registrations.count, 4)
        XCTAssertEqual(try JSONDecoder().decode(KeyChord.self, from: XCTUnwrap(defaults.data(forKey: key))), renamed)
        XCTAssertTrue(keys.restoreDefault(for: action))
        XCTAssertEqual(unregistered, [oldRef, newRef])
        XCTAssertNil(keys.chords[action])
        XCTAssertNil(defaults.object(forKey: key))
    }

    @MainActor func testSyncRetriesSavedHotKeyAfterConflictClearsAndRestoresDefaults() throws {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let saved = Data("{\"label\": \"Space\", \"code\": 49, \"modifiers\": 6144}".utf8)
        defaults.set(saved, forKey: key)
        let ref = try XCTUnwrap(OpaquePointer(bitPattern: 1))
        var occupied = true
        let keys = Shortcuts(defaults: defaults, readSystemBindings: { [] }, registerHotKey: { _, _, _, _, _, result in
            guard !occupied else { return OSStatus(eventHotKeyExistsErr) }
            result?.pointee = ref
            return noErr
        }, unregisterHotKey: { _ in noErr })
        defer { keys.shutdown() }
        keys.sync { $0 == action }
        XCTAssertFalse(keys.isRegistered(action))
        XCTAssertEqual(keys.errors[action], "系统或其他应用已使用此组合键")
        XCTAssertEqual(keys.chords[action]?.label, "Space")
        XCTAssertEqual(defaults.data(forKey: key), saved)
        occupied = false
        keys.sync { $0 == action }
        XCTAssertTrue(keys.isRegistered(action))
        XCTAssertNil(keys.errors[action])
        XCTAssertEqual(defaults.data(forKey: key), saved)
        keys.sync { _ in false }
        XCTAssertFalse(keys.isRegistered(action))
        XCTAssertEqual(defaults.data(forKey: key), saved)
        XCTAssertTrue(keys.restoreDefaults())
        XCTAssertNil(defaults.object(forKey: key))
        XCTAssertNil(keys.chords[action])
        keys.shutdown()
        XCTAssertFalse(keys.set(action, WindowCommand.windowFullScreen.chord))
        XCTAssertEqual(keys.errors[action], "快捷键监听未启动，请重新打开 Puar")
    }
}
