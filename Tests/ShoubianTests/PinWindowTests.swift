import AppKit
import XCTest
@testable import Shoubian

final class PinWindowTests: XCTestCase {
    @MainActor func testPinDraftCannotPublishOriginalAndBatchConfirmationKeepsAllWindowsUntilAccepted() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let pins = PinCollection(pasteboard: board, library: folder)
        defer { pins.shutdown(); board.releaseGlobally(); try? FileManager.default.removeItem(at: folder) }
        let context = try XCTUnwrap(CGContext(data: nil, width: 140, height: 96, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let frame = CGRect(x: 80, y: 80, width: 140, height: 96)
        let snapshot = RegionSnapshot(image: try XCTUnwrap(context.makeImage()), frame: frame)
        pins.add(snapshot)
        pins.add(snapshot)
        let pin = pins.pins[0]
        let menu = try XCTUnwrap(pin.picture.menu)
        let originalChange = board.changeCount
        pin.annotate()
        let editor = try XCTUnwrap(pin.editor)
        editor.canvas.redactRegions([CGRect(x: 10, y: 12, width: 45, height: 22)])
        XCTAssertFalse(pins.copy(pin))
        let extracted = await pin.copyRecognizedText()
        XCTAssertEqual(extracted, 0)
        pin.saveToLibrary()
        XCTAssertFalse(pin.writing)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertEqual(board.changeCount, originalChange)
        for title in ["拷贝", "另存为…", "保存至贴图库", "识别并复制文字"] {
            let item = try XCTUnwrap(menu.item(withTitle: title))
            XCTAssertFalse(pin.validateMenuItem(item))
        }
        pin.collapse()
        var prompts = 0
        pins.confirmClosingPins = { total, drafts in
            XCTAssertEqual(total, 2)
            XCTAssertEqual(drafts, 1)
            prompts += 1
            return prompts > 1
        }
        pins.confirmCloseAll(from: pins.pins[1].window)
        XCTAssertEqual(pins.pins.count, 2)
        XCTAssertTrue(editor.window.isVisible)
        XCTAssertEqual(editor.canvas.marks.count, 1)
        XCTAssertTrue(pins.canClosePins())
        XCTAssertEqual(pins.pins.count, 2, "退出前的预检查不能关闭任何窗口")
        let toolbar = try XCTUnwrap(editor.window.contentView?.subviews.compactMap { $0 as? RegionToolbar }.first)
        let finish = try XCTUnwrap(toolbar.subviews.compactMap { $0 as? RegionToolButton }.first { $0.item == .finishAnnotation })
        editor.canvas.recognizeLines = { _ in try await Task.sleep(for: .seconds(5)); return [] }
        editor.canvas.toggleRedaction { _ in XCTFail("取消的打码任务不应回写") }
        XCTAssertFalse(finish.isEnabled)
        XCTAssertNil(editor.canvas.flattened())
        editor.canvas.cancelRedaction()
        XCTAssertTrue(finish.isEnabled)
        finish.performClick(nil)
        XCTAssertNil(pin.editor)
        XCTAssertFalse(pin.bitmap === snapshot.image)
        XCTAssertTrue(pins.copy(pin))
        XCTAssertTrue(pins.canClosePins())
        XCTAssertEqual(prompts, 2)
    }

    @MainActor func testDelayedTextCopyKeepsNewClipboardContentUntilExplicitRetry() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let change = board.changeCount
        board.clearContents()
        board.setString("用户刚复制的内容", forType: .string)
        XCTAssertEqual(CaptureTextCopy.write("截图文字", to: board, ifUnchangedSince: change), .clipboardChanged)
        XCTAssertEqual(board.string(forType: .string), "用户刚复制的内容")
        XCTAssertEqual(CaptureTextCopy.write("截图文字", to: board), .copied(4))
        XCTAssertEqual(board.string(forType: .string), "截图文字")
    }

    @MainActor private func choose(_ title: String, in menu: NSMenu) throws {
        menu.update()
        let item = try XCTUnwrap(menu.item(withTitle: title), title)
        XCTAssertTrue(item.isEnabled)
        menu.performActionForItem(at: menu.index(of: item))
    }

    @MainActor func testPinMenuShadowPixelMovementLibraryAndClipboard() async throws {
        _ = NSApplication.shared
        let domain = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        let board = NSPasteboard.withUniqueName()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
        let pins = PinCollection(pasteboard: board, defaults: defaults, library: folder)
        defer {
            pins.shutdown(); board.releaseGlobally(); defaults.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: folder)
        }
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let frame = CGRect(x: floor(screen.visibleFrame.midX), y: floor(screen.visibleFrame.midY), width: 168, height: 84)
        let context = try XCTUnwrap(CGContext(data: nil, width: 336, height: 168, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.14, green: 0.42, blue: 0.66, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 336, height: 168))
        context.setFillColor(CGColor(gray: 0.9, alpha: 1)); context.fill(CGRect(x: 24, y: 18, width: 64, height: 40))
        let snapshot = RegionSnapshot(image: try XCTUnwrap(context.makeImage()), frame: frame)
        pins.add(snapshot); pins.add(snapshot)
        let pin = pins.pins[0], other = pins.pins[1], menu = try XCTUnwrap(pin.picture.menu)
        XCTAssertEqual(pin.imageFrame, frame)
        let shadow = try XCTUnwrap(pin.window.childWindows?.first)
        XCTAssertTrue(shadow.isVisible && shadow.ignoresMouseEvents)
        let shadowMenu = try XCTUnwrap(menu.item(withTitle: "阴影强度")?.submenu)
        try choose("重", in: shadowMenu)
        XCTAssertEqual(pin.strength, .strong)
        XCTAssertEqual(other.strength, .light)
        let shadowView = try XCTUnwrap(shadow.contentView as? PinShadowView)
        shadow.displayIfNeeded()
        let painted = try XCTUnwrap(shadowView.bitmapImageRepForCachingDisplay(in: shadowView.bounds))
        shadowView.cacheDisplay(in: shadowView.bounds, to: painted)
        let scale = CGFloat(painted.pixelsWide) / shadowView.bounds.width
        let outside = Int((shadowView.silhouette.minX - 2) * scale)
        XCTAssertGreaterThan(try XCTUnwrap(painted.colorAt(x: outside, y: painted.pixelsHigh / 2)).alphaComponent, 0.03)
        XCTAssertEqual(try XCTUnwrap(painted.colorAt(x: painted.pixelsWide / 2, y: painted.pixelsHigh / 2)).alphaComponent, 0)
        try choose("取消阴影", in: menu)
        XCTAssertNil(shadow.parent); XCTAssertFalse(shadow.isVisible)
        XCTAssertTrue(other.shadowEnabled)
        pins.add(snapshot); XCTAssertFalse(pins.pins[2].shadowEnabled)
        try choose("显示阴影", in: menu); XCTAssertTrue(shadow.isVisible)
        try choose("向右位移一个像素", in: menu)
        XCTAssertEqual(pin.imageFrame.minX - frame.minX, 1 / screen.backingScaleFactor, accuracy: 0.0001)
        XCTAssertEqual(pin.imageFrame.size, frame.size)
        try choose("向左位移一个像素", in: menu); XCTAssertEqual(pin.imageFrame, frame)
        pin.surface.setHovered(true); pin.surface.setOpacity(0.5)
        var copies = 0
        pins.didCopy = { copies += 1 }
        try choose("拷贝", in: menu)
        XCTAssertEqual(copies, 1)
        let expected = try CapturePNG.encode(snapshot.image)
        XCTAssertEqual(board.data(forType: .png), expected); XCTAssertNotNil(board.data(forType: .tiff))
        var reportedFile: URL?
        pins.didSave = { url, rect in
            reportedFile = url
            XCTAssertEqual(rect, pin.imageFrame)
        }
        try choose("保存至贴图库", in: menu)
        var files = [URL]()
        for _ in 0..<80 {
            files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            if !files.isEmpty, reportedFile != nil { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        let saved = try XCTUnwrap(files.first)
        XCTAssertEqual(reportedFile?.resolvingSymlinksInPath(), saved.resolvingSymlinksInPath())
        XCTAssertNotNil(saved.lastPathComponent.range(of: #"^Puar 截图_\d{4}-\d\d-\d\d_\d\d-\d\d-\d\d\.png$"#, options: .regularExpression))
        XCTAssertEqual(try Data(contentsOf: saved), expected)
        let loaded = try PinCollection.readImage(saved)
        XCTAssertEqual(loaded.width, snapshot.image.width); XCTAssertEqual(loaded.height, snapshot.image.height)
        try choose("向右旋转", in: menu)
        XCTAssertEqual(pin.bitmap.width, snapshot.image.height); XCTAssertEqual(pin.bitmap.height, snapshot.image.width)
        XCTAssertEqual(pin.imageFrame.width, frame.height)
        other.collapse()
        try choose("隐藏全部贴图", in: menu)
        XCTAssertTrue(pins.pins.allSatisfy { !$0.window.isVisible && $0.window.childWindows?.isEmpty != false })
        pins.setAllHidden(false)
        XCTAssertTrue(pin.window.isVisible && shadow.isVisible && pins.pins[2].window.isVisible)
        XCTAssertTrue(other.collapsed && !other.window.isVisible)
    }

    @MainActor func testPinAnnotationCommitsOnlyOnFinish() throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let frame = CGRect(x: screen.visibleFrame.midX, y: screen.visibleFrame.midY, width: 180, height: 100)
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 360, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let source = try XCTUnwrap(ctx.makeImage()), pins = PinCollection()
        defer { pins.shutdown() }
        pins.add(RegionSnapshot(image: source, frame: frame))
        let pin = pins.pins[0], menu = try XCTUnwrap(pin.picture.menu)
        for commit in [false, true] {
            try choose("标注", in: menu)
            let editor = try XCTUnwrap(NSApp.windows.first { $0.title == "贴图标注" && $0.isVisible })
            let root = try XCTUnwrap(editor.contentView), canvas = try XCTUnwrap(root.subviews.compactMap { $0 as? MarkCanvas }.first)
            let bar = try XCTUnwrap(root.subviews.compactMap { $0 as? RegionToolbar }.first)
            let pen = try XCTUnwrap(bar.subviews.compactMap { $0 as? RegionToolButton }.first { $0.item == .pen })
            pen.performClick(nil)
            for (type, x) in [(NSEvent.EventType.leftMouseDown, canvas.bounds.midX - 25), (.leftMouseUp, canvas.bounds.midX + 25)] {
                let p = canvas.convert(CGPoint(x: x, y: canvas.bounds.midY), to: nil)
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 1,
                    windowNumber: editor.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
                if type == .leftMouseDown { canvas.mouseDown(with: event) } else { canvas.mouseUp(with: event) }
            }
            XCTAssertTrue(canvas.canUndo)
            menu.update()
            XCTAssertFalse(try XCTUnwrap(menu.item(withTitle: "向右旋转")).isEnabled)
            if commit {
                let done = try XCTUnwrap(bar.subviews.compactMap { $0 as? RegionToolButton }.first { $0.item == .finishAnnotation })
                XCTAssertEqual(done.accessibilityLabel(), "完成标注")
                done.performClick(nil)
                XCTAssertNotEqual(try CapturePNG.encode(pin.bitmap), try CapturePNG.encode(source))
            } else { editor.close(); XCTAssertTrue(pin.bitmap === source) }
            XCTAssertFalse(editor.isVisible); XCTAssertTrue(pin.window.isVisible)
            XCTAssertEqual(pin.bitmap.width, 360); XCTAssertEqual(pin.bitmap.height, 200)
        }
    }

    @MainActor func testOpacityMenuChangesRenderedPixelAlphaWithoutFadingWindowControls() throws {
        _ = NSApplication.shared
        let frame = CGRect(x: 100, y: 100, width: 180, height: 90)
        let context = try XCTUnwrap(CGContext(data: nil, width: 120, height: 60,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(origin: .zero, size: frame.size))
        let snapshot = RegionSnapshot(image: try XCTUnwrap(context.makeImage()), frame: frame)
        let pin = PinnedImage(snapshot, index: 1)
        defer { pin.close() }
        XCTAssertFalse(pin.window.isVisible)
        let menu = try XCTUnwrap(pin.picture.menu?.item(withTitle: "更多操作")?.submenu?.item(withTitle: "不透明度")?.submenu)
        let frameView = try XCTUnwrap(pin.picture.superview)
        XCTAssertFalse(pin.window.styleMask.contains(.titled))
        XCTAssertEqual(pin.window.contentLayoutRect.size, frame.size)
        let closeButton = try XCTUnwrap(pin.surface.subviews.first { $0.accessibilityLabel() == "关闭贴图" } as? NSButton)
        let slider = try XCTUnwrap(pin.surface.subviews.compactMap { $0 as? NSSlider }.first)
        XCTAssertTrue(closeButton.isHidden && slider.isHidden)
        pin.surface.setHovered(true)
        XCTAssertFalse(closeButton.isHidden || slider.isHidden)

        for percent in [100, 50, 25, 75, 100] {
            let index = try XCTUnwrap(menu.items.firstIndex { $0.tag == percent })
            menu.performActionForItem(at: index)
            frameView.layoutSubtreeIfNeeded()
            let bounds = frameView.bounds
            let bitmap = try XCTUnwrap(frameView.bitmapImageRepForCachingDisplay(in: bounds))
            frameView.cacheDisplay(in: bounds, to: bitmap)
            // Sample the assembled window frame, including what AppKit paints behind the image.
            let center = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))
            XCTAssertEqual(center.alphaComponent, CGFloat(percent) / 100, accuracy: 1.0 / 255)
            XCTAssertEqual(pin.window.alphaValue, 1)
            XCTAssertFalse(closeButton.isHiddenOrHasHiddenAncestor)
            XCTAssertTrue(closeButton.isEnabled)
            XCTAssertEqual(closeButton.alphaValue, 1)
            XCTAssertEqual(slider.doubleValue, Double(100 - percent), accuracy: 0.01)
            XCTAssertFalse(pin.window.isVisible)
        }
        pin.surface.setHovered(false)
        XCTAssertTrue(closeButton.isHidden && slider.isHidden)
    }

    @MainActor func testIndependentNativePinsOnConnectedScreens() throws {
        _ = NSApplication.shared
        let screens = NSScreen.screens
        let first = try XCTUnwrap(screens.first), second = screens.last ?? first
        let context = try XCTUnwrap(CGContext(data:nil,width:120,height:60,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red:0.12,green:0.35,blue:0.64,alpha:1)); context.fill(CGRect(x:0,y:0,width:120,height:60))
        let image = try XCTUnwrap(context.makeImage())
        let pins = PinCollection()
        defer { pins.shutdown() }
        for screen in [first,second] {
            let box = CGRect(x:screen.visibleFrame.midX,y:screen.visibleFrame.midY,width:120,height:60)
            pins.add(RegionSnapshot(image:image,frame:box))
        }
        XCTAssertEqual(pins.pins.count,2)
        let a = pins.pins[0], b = pins.pins[1]
        XCTAssertEqual(b.window.screen?.captureDisplayID,second.captureDisplayID)
        let menu = try XCTUnwrap(a.picture.menu)
        a.surface.setHovered(true)
        let options = try XCTUnwrap(a.surface.subviews.compactMap { $0 as? NSButton }.first { $0.accessibilityLabel() == "贴图操作" })
        var opened = false
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: menu, queue: .main) { _ in
            MainActor.assumeIsolated { opened = true }
        }
        let dismissMenu = Timer(timeInterval: 0.3, repeats: true) { [weak a] _ in
            MainActor.assumeIsolated { a?.surface.menu?.cancelTracking() }
        }
        RunLoop.main.add(dismissMenu, forMode: .common)
        options.performClick(nil)
        NotificationCenter.default.removeObserver(observer)
        dismissMenu.invalidate()
        XCTAssertTrue(opened, "悬停问号应打开右键使用的同一个菜单")
        let more = try XCTUnwrap(menu.item(withTitle:"更多操作")?.submenu)
        let opacity = try XCTUnwrap(more.item(withTitle:"不透明度")?.submenu)
        opacity.performActionForItem(at:try XCTUnwrap(opacity.items.firstIndex(where: { $0.tag == 50 })))
        XCTAssertEqual(a.picture.alphaValue,0.5)
        XCTAssertEqual(a.window.alphaValue,1)
        let oldWidth = a.window.frame.width
        menu.performActionForItem(at:menu.indexOfItem(withTitle:"200%"))
        XCTAssertGreaterThan(a.window.frame.width,oldWidth)
        menu.performActionForItem(at:menu.indexOfItem(withTitle:"100%"))
        XCTAssertEqual(a.window.frame.width,oldWidth,accuracy:1)
        more.performActionForItem(at:more.indexOfItem(withTitle:"置顶"))
        XCTAssertEqual(a.window.level,.normal)
        a.collapse(); XCTAssertTrue(a.collapsed); XCTAssertFalse(a.window.isVisible); XCTAssertTrue(b.window.isVisible)
        a.reveal(); XCTAssertFalse(a.collapsed); XCTAssertTrue(a.window.isVisible)
        a.window.setFrameOrigin(CGPoint(x:-50000,y:-50000))
        a.screenID = CGDirectDisplayID.max
        pins.screenChanged()
        XCTAssertTrue(screens.contains { $0.visibleFrame.insetBy(dx:-1,dy:-1).contains(a.window.frame) })
        let double = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 60, y: 24),
            modifierFlags: [], timestamp: 1, windowNumber: b.window.windowNumber, context: nil, eventNumber: 2, clickCount: 2, pressure: 1))
        b.window.sendEvent(double)
        XCTAssertEqual(pins.pins.map(\.id),[a.id])
        a.close(); XCTAssertTrue(pins.pins.isEmpty)
    }
    @MainActor func testEdgeStripClickRestoresOnlyCollapsedPins() async throws {
        guard ProcessInfo.processInfo.environment["SHOUBIAN_CAPTURE_LIVE"] == "1" else {
            throw XCTSkip("需独占桌面测试窗口")
        }
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.screens.last)
        let frame = CGRect(x: screen.visibleFrame.midX, y: screen.visibleFrame.midY, width: 120, height: 60)
        let context = try XCTUnwrap(CGContext(data: nil, width: 120, height: 60, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 0.4, alpha: 1)); context.fill(CGRect(origin: .zero, size: frame.size))
        let image = try XCTUnwrap(context.makeImage()), pins = PinCollection()
        defer { pins.shutdown() }
        pins.add(RegionSnapshot(image: image, frame: frame))
        pins.add(RegionSnapshot(image: image, frame: frame.offsetBy(dx: 50, dy: 50)))
        let first = pins.pins[0], second = pins.pins[1]
        let menu = try XCTUnwrap(first.picture.menu?.item(withTitle: "更多操作")?.submenu)
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "折叠到屏幕边缘"))
        XCTAssertTrue(first.collapsed && !first.window.isVisible && second.window.isVisible)
        let strip = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0 is NSPanel && $0.frame.size == CGSize(width: 54, height: 32) && $0.screen == screen })
        let root = try XCTUnwrap(strip.contentView)
        root.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(120))
        func tap(_ window: NSWindow, at point: CGPoint) throws {
            for (i, type) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime + Double(i) * 0.06,
                    windowNumber: window.windowNumber, context: nil, eventNumber: i + 1, clickCount: 1, pressure: 1))
                NSApp.postEvent(event, atStart: false)
            }
            while let event = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseUp], until: Date(), inMode: .default, dequeue: true) {
                guard event.windowNumber == window.windowNumber else { NSApp.postEvent(event, atStart: true); break }
                window.sendEvent(event)
            }
        }
        try tap(strip, at: CGPoint(x: 27, y: 16))
        for _ in 0..<40 where first.collapsed { try await Task.sleep(for: .milliseconds(40)) }
        XCTAssertTrue(!first.collapsed && first.window.isVisible && second.window.isVisible)
        XCTAssertFalse(strip.isVisible)
        if let path = ProcessInfo.processInfo.environment["SHOUBIAN_CAPTURE_ROUND"] {
            let report: [String: Any] = ["version":"1.0.1", "screen": screen.captureDisplayID as Any,
                "scope":"XCTest 宿主，仅投递窗口内鼠标事件", "edgeStripLocalPoint":[27, 16],
                "restoredPinCount":2, "edgeStripVisibleAfterClick":strip.isVisible]
            try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
                .write(to: URL(fileURLWithPath: path).appendingPathComponent("pin-actions.json"))
        }
    }

    @MainActor func testPinMenuShortcutLabelsAndEscRouting() throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let frame = CGRect(x: screen.visibleFrame.midX - 100, y: screen.visibleFrame.midY - 50, width: 140, height: 80)
        let context = try XCTUnwrap(CGContext(data: nil, width: 140, height: 80, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let snapshot = RegionSnapshot(image: try XCTUnwrap(context.makeImage()), frame: frame)
        let pins = PinCollection()
        defer { pins.shutdown() }

        pins.add(snapshot)
        let first = pins.pins[0]
        XCTAssertTrue(first.window.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(first.window.collectionBehavior.contains(.canJoinAllSpaces))

        pins.add(RegionSnapshot(image: snapshot.image, frame: frame.offsetBy(dx: 40, dy: 40)))
        let second = pins.pins[1]
        XCTAssertEqual(pins.pins.count, 2)

        // 菜单项保留 ⌘W / ⇧⌘W 并补充 Esc 提示。
        let menu = try XCTUnwrap(first.picture.menu)
        let closeItem = try XCTUnwrap(menu.item(withTitle: "关闭贴图（Esc）"))
        XCTAssertEqual(closeItem.keyEquivalent, "w")
        XCTAssertEqual(closeItem.keyEquivalentModifierMask, .command)
        let closeAllItem = try XCTUnwrap(menu.item(withTitle: "关闭全部贴图…"))
        XCTAssertEqual(closeAllItem.keyEquivalent, "w")
        XCTAssertEqual(closeAllItem.keyEquivalentModifierMask, [.command, .shift])

        func escapeEvent(for window: NSWindow, mods: NSEvent.ModifierFlags = [], repeated: Bool = false) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: mods,
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}",
                isARepeat: repeated,
                keyCode: 53
            ))
        }

        // 批量恢复普通 reveal 不应抢焦点。
        second.window.makeKey()
        second.window.makeFirstResponder(second.surface)
        let keyBeforeReveal = NSApp.keyWindow
        first.reveal()
        XCTAssertTrue(NSApp.keyWindow === keyBeforeReveal)

        // 非 key / 修饰 Esc / 错窗口 / 重复按键 / 菜单跟踪保护。
        XCTAssertFalse(PinPanel.isPlainEscape(try escapeEvent(for: second.window, mods: .command)))
        XCTAssertFalse(PinPanel.isPlainEscape(try escapeEvent(for: second.window, mods: .option)))
        XCTAssertFalse(PinPanel.isPlainEscape(try escapeEvent(for: second.window, mods: .control)))
        XCTAssertFalse(PinPanel.isPlainEscape(try escapeEvent(for: second.window, mods: .shift)))
        XCTAssertFalse(second.window.handlePlainEscape(try escapeEvent(for: first.window)))
        XCTAssertFalse(second.window.handlePlainEscape(try escapeEvent(for: second.window, mods: .command)))
        XCTAssertEqual(pins.pins.count, 2)

        if NSApp.keyWindow === second.window {
            second.window.isMenuTracking = { true }
            XCTAssertFalse(second.window.handlePlainEscape(try escapeEvent(for: second.window)))
            XCTAssertEqual(pins.pins.count, 2)
            second.window.isMenuTracking = { false }

            // 重复键被消费但不会关闭。
            XCTAssertTrue(second.window.handlePlainEscape(try escapeEvent(for: second.window, repeated: true)))
            XCTAssertEqual(pins.pins.count, 2)

            // 裸 Esc 仅关闭当前 keyWindow 对应的那一张。
            first.window.makeKey()
            first.window.makeFirstResponder(first.surface)
            XCTAssertTrue(first.window.performKeyEquivalent(with: try escapeEvent(for: first.window)))
            XCTAssertEqual(pins.pins.map(\.id), [second.id])
            XCTAssertFalse(first.window.isVisible)
            XCTAssertTrue(second.window.isVisible)

            // 经 PinSurface.keyDown 路由同样仅关闭当前贴图。
            second.window.makeKey()
            second.window.makeFirstResponder(second.surface)
            second.surface.keyDown(with: try escapeEvent(for: second.window))
            XCTAssertTrue(pins.pins.isEmpty)
        }
    }

    @MainActor func testPinEditorEscPriorityStateMachine() async throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let context = try XCTUnwrap(CGContext(data: nil, width: 220, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let snapshot = RegionSnapshot(image: image, frame: CGRect(x: screen.visibleFrame.midX - 110, y: screen.visibleFrame.midY - 60, width: 220, height: 120))
        let pins = PinCollection()
        defer { pins.shutdown() }
        pins.add(snapshot)
        let pin = pins.pins[0]
        pin.annotate()
        let editor = try XCTUnwrap(pin.editor)

        // 取消按钮不应直接绑定 Esc keyEquivalent。
        let toolbar = try XCTUnwrap(editor.window.contentView?.subviews.compactMap { $0 as? RegionToolbar }.first)
        let cancelButton = try XCTUnwrap(toolbar.subviews.compactMap { $0 as? RegionToolButton }.first { $0.item == .cancel })
        XCTAssertEqual(cancelButton.keyEquivalent, "")

        func escEvent(repeated: Bool = false) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: editor.window.windowNumber,
                context: nil,
                characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}",
                isARepeat: repeated,
                keyCode: 53
            ))
        }

        // 优先级 2 & 3：文字编辑中有候选词时交还文本系统；无候选词时完成文字并把焦点交回画布。
        let textButton = try XCTUnwrap(toolbar.subviews.compactMap { $0 as? RegionToolButton }.first { $0.item == .text })
        textButton.performClick(nil)
        let clickPoint = editor.canvas.convert(CGPoint(x: editor.canvas.bounds.midX, y: editor.canvas.bounds.midY), to: nil)
        let down = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: clickPoint, modifierFlags: [],
            timestamp: 0, windowNumber: editor.window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        editor.canvas.mouseDown(with: down)
        let textView = try XCTUnwrap(editor.canvas.subviews.compactMap { $0 as? NSTextView }.first)
        editor.window.makeFirstResponder(textView)
        textView.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(textView.hasMarkedText())
        XCTAssertFalse(editor.window.performKeyEquivalent(with: try escEvent()))
        XCTAssertTrue(editor.canvas.isEditingText)
        XCTAssertTrue(editor.window.isVisible)

        textView.insertText("你好", replacementRange: NSRange(location: 0, length: textView.string.utf16.count))
        XCTAssertFalse(textView.hasMarkedText())
        // 重复按键被消费但不会触发状态前进。
        XCTAssertTrue(editor.window.performKeyEquivalent(with: try escEvent(repeated: true)))
        XCTAssertTrue(editor.canvas.isEditingText)
        XCTAssertTrue(editor.window.performKeyEquivalent(with: try escEvent()))
        XCTAssertFalse(editor.canvas.isEditingText)
        XCTAssertTrue(editor.window.firstResponder === editor.canvas)
        XCTAssertTrue(editor.window.isVisible)

        // 优先级 4：自动打码进行中优先取消打码任务。
        editor.canvas.recognizeLines = { _ in try await Task.sleep(for: .seconds(5)); return [] }
        editor.canvas.toggleRedaction { _ in XCTFail("Esc 应取消打码而不是回调完成") }
        XCTAssertTrue(editor.canvas.isRedacting)
        XCTAssertTrue(editor.window.performKeyEquivalent(with: try escEvent()))
        XCTAssertFalse(editor.canvas.isRedacting)
        XCTAssertTrue(editor.window.isVisible)

        // 优先级 5 & 1：有未保存修改时弹放弃确认 sheet；已有 sheet 时交还 sheet。
        XCTAssertTrue(editor.hasPendingChanges)
        XCTAssertTrue(editor.window.performKeyEquivalent(with: try escEvent()))
        let sheet = try XCTUnwrap(editor.window.attachedSheet)
        XCTAssertFalse(editor.handleEscape())
        XCTAssertFalse(editor.window.performKeyEquivalent(with: try escEvent()))
        XCTAssertTrue(editor.window.isVisible)
        editor.window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        XCTAssertTrue(editor.window.isVisible)
        XCTAssertTrue(pin.window.isVisible)

        // 无修改时 Esc 直接关闭编辑器且原贴图保留。
        editor.canvas.undoMark()
        XCTAssertFalse(editor.hasPendingChanges)
        XCTAssertTrue(editor.window.performKeyEquivalent(with: try escEvent()))
        XCTAssertFalse(editor.window.isVisible)
        XCTAssertTrue(pin.window.isVisible)
    }

}
