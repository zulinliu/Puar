import AppKit
import XCTest
@testable import Shoubian

final class WindowFullScreenTests: XCTestCase {
    private let avoidKey = "windows.fullScreen.avoidStageManager"
    private let sideKey = "windows.fullScreen.stageManagerSide"
    private let widthKey = "windows.fullScreen.stageManagerWidth"

    @MainActor func testDockDirectionMatrixAndResultingFrames() {
        let orientations: [String?] = ["left", "right", "bottom", nil, "unknown"]
        let choices: [(StageManagerSide, [ResolvedStageManagerSide])] = [
            (.auto, [.right, .left, .left, .left, .left]),
            (.left, [.left, .left, .left, .left, .left]),
            (.right, [.right, .right, .right, .right, .right])
        ]
        let area = CGRect(x: -1440, y: 24, width: 1440, height: 876)
        let left = CGRect(x: -1330, y: 24, width: 1330, height: 876)
        let right = CGRect(x: -1440, y: 24, width: 1330, height: 876)
        for (choice, expectedSides) in choices {
            for (orientation, expectedSide) in zip(orientations, expectedSides) {
                let message = "\(choice) with Dock orientation \(orientation ?? "nil")"
                let side = WindowManager.resolveStageManagerSide(choice, dockOrientation: orientation)
                XCTAssertEqual(side, expectedSide, message)
                XCTAssertEqual(WindowManager.fullScreenFrame(in: area, avoiding: true, width: 110, side: side),
                               expectedSide == .left ? left : right, message)
            }
        }
    }

    @MainActor func testAvoidanceWidthUsesLogicalPointsAndLeavesAtLeastOnePoint() {
        let area = CGRect(x: -2000.5, y: -144.5, width: 1280, height: 800)
        let widths = [(Int.min, 80.0), (80, 80.0), (110, 110.0), (360, 360.0), (Int.max, 360.0)]
        for (width, inset) in widths {
            XCTAssertEqual(WindowManager.fullScreenFrame(in: area, avoiding: true, width: width, side: .left),
                           CGRect(x: -2000.5 + inset, y: -144.5, width: 1280 - inset, height: 800))
            XCTAssertEqual(WindowManager.fullScreenFrame(in: area, avoiding: true, width: width, side: .right),
                           CGRect(x: -2000.5, y: -144.5, width: 1280 - inset, height: 800))
        }
        let narrow = CGRect(x: -40, y: -20, width: 40, height: 50)
        XCTAssertEqual(WindowManager.fullScreenFrame(in: narrow, avoiding: true, width: 360, side: .left),
                       CGRect(x: -1, y: -20, width: 1, height: 50))
        XCTAssertEqual(WindowManager.fullScreenFrame(in: narrow, avoiding: true, width: 360, side: .right),
                       CGRect(x: -40, y: -20, width: 1, height: 50))
        for side in [ResolvedStageManagerSide.left, .right] {
            for width in [0.5, 1] {
                let sliver = CGRect(x: -40, y: -20, width: width, height: 50)
                XCTAssertEqual(WindowManager.fullScreenFrame(in: sliver, avoiding: true, width: 360, side: side), sliver)
            }
            XCTAssertEqual(WindowManager.fullScreenFrame(in: area, avoiding: false, width: 360, side: side), area)
        }
    }

    @MainActor func testFullScreenRejectsInvalidAreasEvenWithAvoidanceOff() {
        let invalid: [CGRect] = [
            .zero, .null, .infinite,
            CGRect(x: 0, y: 0, width: 0, height: 10),
            CGRect(x: 0, y: 0, width: 10, height: 0),
            CGRect(x: 0, y: 0, width: -10, height: 10),
            CGRect(x: 0, y: 0, width: 10, height: -10),
            CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10),
            CGRect(x: 0, y: CGFloat.infinity, width: 10, height: 10),
            CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 10),
            CGRect(x: 0, y: 0, width: 10, height: CGFloat.nan)
        ]
        for area in invalid {
            for avoiding in [true, false] {
                XCTAssertNil(WindowManager.fullScreenFrame(in: area, avoiding: avoiding, width: 110, side: .left), "\(area)")
            }
        }
    }

    func testFullScreenDestinationUsesUnmodifiedSelectedDisplay() {
        let left = CGRect(x: -1440, y: -24, width: 1440, height: 876)
        let right = CGRect(x: 0, y: 37, width: 1600, height: 913)
        let frame = CGRect(x: -440, y: 57, width: 720, height: 560)
        let destination = WindowCommand.windowFullScreen.destination(for: frame, screens: [.zero, left, right], original: nil)
        XCTAssertEqual(destination, left)
        XCTAssertEqual(WindowCommand.windowFullScreen.destination(for: frame, screens: [right], original: nil), right)
        XCTAssertNil(WindowCommand.windowFullScreen.destination(for: frame, screens: [.zero, .infinite], original: nil))
        XCTAssertNil(WindowCommand.windowFullScreen.destination(for: .null, screens: [left], original: nil))
    }

    @MainActor func testPreferencesRoundTripAndReset() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = WindowManager(defaults: defaults)
        XCTAssertFalse(manager.avoidStageManager)
        XCTAssertEqual(manager.stageManagerSide, .auto)
        XCTAssertEqual(manager.stageManagerWidth, 110)
        manager.avoidStageManager = true
        manager.stageManagerSide = .right
        manager.stageManagerWidth = 155
        XCTAssertEqual(defaults.object(forKey: avoidKey) as? Bool, true)
        XCTAssertEqual(defaults.string(forKey: sideKey), "right")
        XCTAssertEqual(defaults.object(forKey: widthKey) as? Int, 155)
        let reloaded = WindowManager(defaults: defaults)
        XCTAssertTrue(reloaded.avoidStageManager)
        XCTAssertEqual(reloaded.stageManagerSide, .right)
        XCTAssertEqual(reloaded.stageManagerWidth, 155)
        reloaded.avoidStageManager = false
        XCTAssertEqual(defaults.string(forKey: sideKey), "right")
        XCTAssertEqual(defaults.integer(forKey: widthKey), 155)
        reloaded.avoidStageManager = true
        reloaded.resetFullScreenPreferences()
        let reset = WindowManager(defaults: defaults)
        XCTAssertFalse(reset.avoidStageManager)
        XCTAssertEqual(reset.stageManagerSide, .auto)
        XCTAssertEqual(reset.stageManagerWidth, 110)
        XCTAssertEqual(defaults.string(forKey: sideKey), "auto")
    }

    @MainActor func testMalformedPreferencesFallbackAndWidthsClampOnReadAndWrite() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for invalid: Any in [1, "true", Data()] {
            defaults.set(invalid, forKey: avoidKey)
            XCTAssertFalse(WindowManager(defaults: defaults).avoidStageManager)
        }
        for invalid: Any in ["null", "future", false, 1, Data("null".utf8)] {
            defaults.set(invalid, forKey: sideKey)
            XCTAssertEqual(WindowManager(defaults: defaults).stageManagerSide, .auto)
        }
        for invalid: Any in [true, false, "140", 140.5, Double.infinity, Data()] {
            defaults.set(invalid, forKey: widthKey)
            XCTAssertEqual(WindowManager(defaults: defaults).stageManagerWidth, 110)
        }
        for (input, expected) in [(Int.min, 80), (80, 80), (360, 360), (Int.max, 360)] {
            defaults.set(input, forKey: widthKey)
            let manager = WindowManager(defaults: defaults)
            XCTAssertEqual(manager.stageManagerWidth, expected)
            manager.stageManagerWidth = input
            XCTAssertEqual(manager.stageManagerWidth, expected)
            XCTAssertEqual(defaults.integer(forKey: widthKey), expected)
        }
        defaults.set(UInt64.max, forKey: widthKey)
        XCTAssertEqual(WindowManager(defaults: defaults).stageManagerWidth, 360)
    }

    @MainActor func testExecuteReadsDockOnlyWhenNeededAndRestoresFirstFrame() throws {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var orientation = "left"
        var reads = 0
        let manager = WindowManager(defaults: defaults, readDockOrientation: {
            reads += 1
            return orientation
        })
        let area = CGRect(x: 0, y: 40, width: 1100, height: 760)
        let original = CGRect(x: 120, y: 120, width: 630, height: 480)
        let owner = NSWindow(contentRect: WindowCoordinates.flip(original), styleMask: [.titled, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
        owner.isReleasedWhenClosed = false
        defer { owner.close() }
        let window = ManagedWindow.local(owner)
        XCTAssertEqual(manager.execute(.windowFullScreen, on: window, screens: [.zero]), .noWindow)
        XCTAssertNil(manager.execute(.windowFullScreen, on: window, screens: [area]))
        XCTAssertEqual(window.frame, area)
        manager.avoidStageManager = true
        manager.stageManagerSide = .left
        XCTAssertNil(manager.execute(.windowFullScreen, on: window, screens: [area]))
        XCTAssertEqual(window.frame, CGRect(x: 110, y: 40, width: 990, height: 760))
        manager.stageManagerSide = .auto
        XCTAssertNil(manager.execute(.maximize, on: window, screens: [area]))
        XCTAssertEqual(window.frame, area)
        XCTAssertEqual(reads, 0)
        XCTAssertNil(manager.execute(.windowFullScreen, on: window, screens: [area]))
        XCTAssertEqual(window.frame, CGRect(x: 0, y: 40, width: 990, height: 760))
        orientation = "right"
        XCTAssertNil(manager.execute(.windowFullScreen, on: window, screens: [area]))
        XCTAssertEqual(window.frame, CGRect(x: 110, y: 40, width: 990, height: 760))
        XCTAssertEqual(reads, 2)
        XCTAssertEqual(defaults.string(forKey: sideKey), "auto")
        XCTAssertEqual(manager.originals[window], original)
        XCTAssertNil(manager.execute(.restore, on: window, screens: [area]))
        XCTAssertEqual(window.frame, original)
        XCTAssertTrue(manager.originals.isEmpty)
    }

    @MainActor func testLocalMinimumWidthCanUsePartOfTheReservedArea() throws {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = WindowManager(defaults: defaults)
        manager.avoidStageManager = true
        manager.stageManagerSide = .left
        manager.stageManagerWidth = 360
        let area = CGRect(x: 0, y: 40, width: 1100, height: 760)
        let original = CGRect(x: 120, y: 120, width: 880, height: 480)
        let owner = NSWindow(contentRect: WindowCoordinates.flip(original), styleMask: [.titled, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
        owner.isReleasedWhenClosed = false
        defer { owner.close() }
        owner.contentMinSize = CGSize(width: 880, height: 400)
        let window = ManagedWindow.local(owner)
        XCTAssertNil(manager.execute(.windowFullScreen, on: window, screens: [area]))
        XCTAssertEqual(window.frame, CGRect(x: 220, y: 40, width: 880, height: 760))
        XCTAssertEqual(manager.originals[window], original)
    }
}
