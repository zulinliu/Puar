import AppKit
import SwiftUI
import XCTest
@testable import Shoubian

@MainActor
final class CaptureDefaultBoxTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "capture-default-box-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    private func makeSnapshotImage(width: Int = 200, height: Int = 100) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(srgbRed: 0.12, green: 0.52, blue: 0.36, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(CGColor(srgbRed: 0.85, green: 0.25, blue: 0.20, alpha: 0.5))
        context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height / 2))
        return try XCTUnwrap(context.makeImage())
    }

    private func drag(_ view: NSView, in window: NSWindow, from: CGPoint, to: CGPoint) throws {
        for (type, point) in [(NSEvent.EventType.leftMouseDown, from), (.leftMouseDragged, to), (.leftMouseUp, to)] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type,
                location: view.convert(point, to: nil),
                modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 1
            ))
            switch type {
            case .leftMouseDown: view.mouseDown(with: event)
            case .leftMouseDragged: view.mouseDragged(with: event)
            default: view.mouseUp(with: event)
            }
        }
    }

    private func key(_ code: UInt16, in window: NSWindow, shift: Bool = false, repeated: Bool = false) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: shift ? [.shift] : [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: repeated,
            keyCode: code
        ))
    }

    func testSettingsPageAndDualEntryDefaultBoxSync() {
        XCTAssertEqual(PreferencePage.capture.rawValue, "截图")
        XCTAssertEqual(PreferencePage.capture.symbol, "viewfinder")
        XCTAssertEqual(PreferencePage.capture.keywords, "截图 矩形 标注")
        XCTAssertTrue(WorkspaceCommand.settingsPages.contains(.settingsPage("截图")))
        XCTAssertTrue(CapturePreferences.defaultBox(in: defaults))

        // 两处入口均通过同一 UserDefaults 键读取，修改即时互见，移除后回到 true。
        let first = NSHostingView(rootView: CaptureDefaultBoxRow().defaultAppStorage(defaults))
        let second = NSHostingView(rootView: CaptureDefaultBoxRow().defaultAppStorage(defaults))
        first.frame = CGRect(x: 0, y: 0, width: 480, height: 80)
        second.frame = CGRect(x: 0, y: 0, width: 480, height: 80)
        first.layoutSubtreeIfNeeded()
        second.layoutSubtreeIfNeeded()

        defaults.set(false, forKey: CapturePreferences.defaultBoxKey)
        XCTAssertFalse(CapturePreferences.defaultBox(in: defaults))
        first.layoutSubtreeIfNeeded()
        second.layoutSubtreeIfNeeded()

        defaults.removeObject(forKey: CapturePreferences.defaultBoxKey)
        XCTAssertTrue(CapturePreferences.defaultBox(in: defaults))
    }

    func testNormalCaptureDefaultsToBoxWithoutStrokesAndPreservesPixelsAndNudge() throws {
        _ = NSApplication.shared
        let frame = CGRect(x: 0, y: 0, width: 620, height: 340)
        let selector = RegionSelector(frame: frame, backdrop: nil, scale: 2, direct: false, defaults: defaults)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = selector
        defer { window.close() }

        let image = try makeSnapshotImage(width: 200, height: 100)
        selector.snapshotForSelection = { RegionSnapshot(image: image, frame: $0) }

        try drag(selector, in: window, from: CGPoint(x: 40, y: 60), to: CGPoint(x: 140, y: 110))
        let canvas = try XCTUnwrap(selector.canvas)
        XCTAssertEqual(canvas.tool, .box)
        XCTAssertTrue(canvas.marks.isEmpty)
        XCTAssertFalse(canvas.canUndo)
        XCTAssertFalse(canvas.hasPendingChanges)
        XCTAssertFalse(selector.needsPreservation)

        let bar = try XCTUnwrap(selector.subviews.compactMap { $0 as? RegionToolbar }.first)
        let buttons = bar.subviews.compactMap { $0 as? RegionToolButton }
        let boxButton = try XCTUnwrap(buttons.first { $0.item == .annotate })
        XCTAssertEqual(boxButton.state, .on)
        XCTAssertNotNil(selector.subviews.compactMap { $0 as? RegionStylePalette }.first)

        // 空画布直接导出保留原像素（含 Retina 边界与透明区域）。
        let exported = try XCTUnwrap(selector.finalImage())
        XCTAssertTrue(exported === image)
        XCTAssertEqual(try CapturePNG.encode(exported), try CapturePNG.encode(image))

        // 空画布保留方向键微调并同步 recrop。
        let initialOrigin = selector.selection.origin
        selector.keyDown(with: try key(124, in: window))
        selector.keyDown(with: try key(126, in: window, shift: true))
        XCTAssertEqual(selector.selection.origin, CGPoint(x: initialOrigin.x + 0.5, y: initialOrigin.y + 5))
        XCTAssertEqual(canvas.frame, selector.selection)
        XCTAssertEqual(canvas.snapshot.frame, selector.selection)

        // 手动切换工具、重裁、断屏重排和偏好变更均不得重置工具。
        try XCTUnwrap(buttons.first { $0.item == .pen }).performClick(nil)
        XCTAssertEqual(canvas.tool, .pen)
        defaults.set(true, forKey: CapturePreferences.defaultBoxKey)
        let grip = CGPoint(x: selector.selection.maxX, y: selector.selection.maxY)
        try drag(selector, in: window, from: grip, to: CGPoint(x: grip.x + 20, y: grip.y + 10))
        XCTAssertEqual(canvas.tool, .pen)
        XCTAssertEqual(canvas.frame, selector.selection)

        // 重新框选后清空首选标志，按最新偏好（关闭）初始化。
        defaults.set(false, forKey: CapturePreferences.defaultBoxKey)
        selector.escape()
        XCTAssertNil(selector.canvas)
        XCTAssertTrue(selector.selection.isEmpty)
        try drag(selector, in: window, from: CGPoint(x: 40, y: 60), to: CGPoint(x: 140, y: 110))
        XCTAssertNil(selector.canvas)
        let refreshedBar = try XCTUnwrap(selector.subviews.compactMap { $0 as? RegionToolbar }.first)
        let refreshedBox = try XCTUnwrap(refreshedBar.subviews.compactMap { $0 as? RegionToolButton }.first { $0.item == .annotate })
        XCTAssertEqual(refreshedBox.state, .off)
        XCTAssertNil(selector.subviews.compactMap { $0 as? RegionStylePalette }.first)

        // 在同一选区中即便偏好改为开启，重裁也不得自动创建画布。
        defaults.set(true, forKey: CapturePreferences.defaultBoxKey)
        let secondGrip = CGPoint(x: selector.selection.maxX, y: selector.selection.maxY)
        try drag(selector, in: window, from: secondGrip, to: CGPoint(x: secondGrip.x + 10, y: secondGrip.y + 10))
        XCTAssertNil(selector.canvas)

        // 手动点击矩形按钮仍可打开画布。
        refreshedBox.performClick(nil)
        XCTAssertEqual(selector.canvas?.tool, .box)
    }

    func testMissingSnapshotFallsBackWithoutCanvasAndAllowsManualRetry() throws {
        _ = NSApplication.shared
        defaults.set(true, forKey: CapturePreferences.defaultBoxKey)
        let frame = CGRect(x: 0, y: 0, width: 620, height: 340)
        let selector = RegionSelector(frame: frame, backdrop: nil, scale: 2, direct: false, defaults: defaults)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = selector
        defer { window.close() }

        selector.snapshotForSelection = { _ in nil }
        try drag(selector, in: window, from: CGPoint(x: 30, y: 30), to: CGPoint(x: 160, y: 120))
        XCTAssertNil(selector.canvas)
        let bar = try XCTUnwrap(selector.subviews.compactMap { $0 as? RegionToolbar }.first)
        let boxButton = try XCTUnwrap(bar.subviews.compactMap { $0 as? RegionToolButton }.first { $0.item == .annotate })
        XCTAssertEqual(boxButton.state, .off)

        let image = try makeSnapshotImage()
        selector.snapshotForSelection = { RegionSnapshot(image: image, frame: $0) }
        boxButton.performClick(nil)
        XCTAssertEqual(selector.canvas?.tool, .box)
        XCTAssertEqual(boxButton.state, .on)
    }

    func testDirectModeIgnoresDefaultBoxAndPinEditorStaysDefaultBox() throws {
        _ = NSApplication.shared
        defaults.set(true, forKey: CapturePreferences.defaultBoxKey)
        let frame = CGRect(x: 0, y: 0, width: 500, height: 300)
        let selector = RegionSelector(frame: frame, backdrop: nil, scale: 2, direct: true, defaults: defaults)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = selector
        defer { window.close() }

        let image = try makeSnapshotImage()
        selector.snapshotForSelection = { RegionSnapshot(image: image, frame: $0) }
        var selectedRect: CGRect?
        var selectedAction: RegionAction?
        selector.onSelect = { selectedRect = $0; selectedAction = $1 }

        try drag(selector, in: window, from: CGPoint(x: 20, y: 20), to: CGPoint(x: 140, y: 100))
        XCTAssertEqual(selectedRect, CGRect(x: 20, y: 20, width: 120, height: 80))
        XCTAssertNil(selectedAction)
        XCTAssertNil(selector.canvas)

        // PinEditor 不读取 capture.defaultBox，关闭偏好后仍默认矩形。
        defaults.set(false, forKey: CapturePreferences.defaultBoxKey)
        let editor = PinEditor(image: image, size: CGSize(width: 200, height: 100), screen: NSScreen.main) { _ in }
        defer { editor.cancel() }
        XCTAssertEqual(editor.canvas.tool, .box)
    }

    func testFitExistingCaptureDoesNotResetSelectedTool() throws {
        _ = NSApplication.shared
        defaults.set(true, forKey: CapturePreferences.defaultBoxKey)
        let frame = CGRect(x: 0, y: 0, width: 620, height: 340)
        let backdrop = NSImage(size: frame.size)
        let selector = RegionSelector(frame: frame, backdrop: backdrop, scale: 1, direct: false, defaults: defaults)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = selector
        defer { window.close() }

        let image = try makeSnapshotImage()
        selector.snapshotForSelection = { RegionSnapshot(image: image, frame: $0) }
        try drag(selector, in: window, from: CGPoint(x: 40, y: 40), to: CGPoint(x: 220, y: 160))
        let bar = try XCTUnwrap(selector.subviews.compactMap { $0 as? RegionToolbar }.first)
        try XCTUnwrap(bar.subviews.compactMap { $0 as? RegionToolButton }.first { $0.item == .arrow }).performClick(nil)
        XCTAssertEqual(selector.canvas?.tool, .arrow)

        selector.fitExistingCapture(in: CGRect(x: 0, y: 0, width: 500, height: 300))
        XCTAssertEqual(selector.canvas?.tool, .arrow)
    }

    func testCaptureSettingsAndWorkspaceRenderCleanlyAtDesktopAndCompactWidths() async throws {
        _ = NSApplication.shared
        let app = AppDelegate()
        defer { app.clip.shutdown(); app.shortcuts.shutdown() }
        app.settingsPage = PreferencePage.capture.rawValue

        let snapshotDir = ProcessInfo.processInfo.environment["SHOUBIAN_CAPTURE_SNAPSHOT_DIR"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
        if let snapshotDir {
            try FileManager.default.createDirectory(at: snapshotDir, withIntermediateDirectories: true)
        }

        let cases: [(name: String, width: CGFloat, height: CGFloat, theme: NSAppearance.Name, scheme: ColorScheme, makeView: () -> AnyView)] = [
            ("settings-capture-desktop-light", 840, 620, .aqua, .light, {
                AnyView(SettingsView(app: app, keys: app.shortcuts).defaultAppStorage(self.defaults))
            }),
            ("settings-capture-desktop-dark", 840, 620, .darkAqua, .dark, {
                AnyView(SettingsView(app: app, keys: app.shortcuts).defaultAppStorage(self.defaults))
            }),
            ("settings-capture-compact-light", 610, 390, .aqua, .light, {
                AnyView(SettingsView(app: app, keys: app.shortcuts).defaultAppStorage(self.defaults))
            }),
            ("settings-capture-compact-dark", 610, 390, .darkAqua, .dark, {
                AnyView(SettingsView(app: app, keys: app.shortcuts).defaultAppStorage(self.defaults))
            }),
            ("workspace-capture-desktop-light", 780, 560, .aqua, .light, {
                AnyView(WorkspaceCapture(collection: app.capture.pins, keys: app.shortcuts, capture: {}, ocr: {}, customize: {})
                    .padding(18).background(HandworkStyle.canvas).defaultAppStorage(self.defaults))
            }),
            ("workspace-capture-desktop-dark", 780, 560, .darkAqua, .dark, {
                AnyView(WorkspaceCapture(collection: app.capture.pins, keys: app.shortcuts, capture: {}, ocr: {}, customize: {})
                    .padding(18).background(HandworkStyle.canvas).defaultAppStorage(self.defaults))
            }),
            ("workspace-capture-compact-light", 540, 440, .aqua, .light, {
                AnyView(WorkspaceCapture(collection: app.capture.pins, keys: app.shortcuts, capture: {}, ocr: {}, customize: {})
                    .padding(14).background(HandworkStyle.canvas).defaultAppStorage(self.defaults))
            }),
            ("workspace-capture-compact-dark", 540, 440, .darkAqua, .dark, {
                AnyView(WorkspaceCapture(collection: app.capture.pins, keys: app.shortcuts, capture: {}, ocr: {}, customize: {})
                    .padding(14).background(HandworkStyle.canvas).defaultAppStorage(self.defaults))
            }),
        ]

        for item in cases {
            let root = item.makeView().environment(\.colorScheme, item.scheme)
            let hosting = NSHostingView(rootView: root)
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: item.width, height: item.height),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: item.theme)
            window.contentView = hosting
            window.setContentSize(CGSize(width: item.width, height: item.height))
            defer { window.close() }

            hosting.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
            hosting.layoutSubtreeIfNeeded()

            let bounds = hosting.bounds
            XCTAssertEqual(bounds.width, item.width, accuracy: 1, item.name)
            XCTAssertEqual(bounds.height, item.height, accuracy: 1, item.name)
            let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: bounds), item.name)
            hosting.cacheDisplay(in: bounds, to: rep)
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]), item.name)
            XCTAssertGreaterThan(png.count, 512, item.name)
            if let snapshotDir {
                try png.write(to: snapshotDir.appendingPathComponent("\(item.name).png"), options: .atomic)
            }
        }
    }
}
