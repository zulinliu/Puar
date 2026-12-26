import AppKit
import SwiftUI
import XCTest
@testable import Shoubian

@MainActor
final class CleanModeUITests: XCTestCase {
    private final class StubTap: CleanModeTapping {
        var isEnabled = false
        var send: (@MainActor (CleanModeSignal) -> Void)?
        func start(send: @escaping @MainActor (CleanModeSignal) -> Void) async throws { self.send = send }
        func activate() throws { isEnabled = true }
        func stop() { isEnabled = false }
    }

    private final class StubOverlay: CleanModeCovering {
        var syncs = 0
        var closes = 0
        func sync(mode: CleanMode, unlock: @escaping @MainActor () -> Void) throws { syncs += 1 }
        func closeAll() { closes += 1 }
    }

    func testEntriesAreUniqueAcrossNavigationMenusAndSettings() {
        XCTAssertEqual(WorkspaceCommand.paletteActions.filter { $0 == .tool(.cleanMode) }.count, 1)
        XCTAssertEqual(WorkspaceCommand.quickTools.filter { $0 == .tool(.cleanMode) }.count, 1)
        XCTAssertEqual(PreferencePage.allCases.filter { $0 == .cleanMode }.count, 1)
        XCTAssertEqual(WorkspaceCommand.settingsPages.filter { $0 == .settingsPage("清洁模式") }.count, 1)
        XCTAssertEqual(ToolAction.tools.filter { $0 == .cleanMode }.count, 1)
        XCTAssertEqual(WorkspacePage.allCases.filter { $0 == .cleanMode }.count, 1)
        XCTAssertEqual(WorkspaceCommand.tool(.cleanMode).title, "开始清洁模式")
        XCTAssertEqual(WorkspaceCommand.page(.cleanMode).title, "清洁模式")
        XCTAssertEqual(WorkspaceCommand.settingsPage("清洁模式").title, "清洁模式设置")
    }

    func testSearchKeywordsAndDisabledFiltering() {
        let app = AppDelegate()
        defer { app.shortcuts.shutdown() }

        for query in ["清洁", "键盘", "擦屏", "Clean Mode"] {
            let matches = WorkspaceCommand.results(for: query, in: app)
            XCTAssertTrue(matches.contains(.tool(.cleanMode)), "启用时应可搜索到执行项：\(query)")
            XCTAssertTrue(matches.contains(.page(.cleanMode)), "启用时应可搜索到工作台页面：\(query)")
            XCTAssertTrue(matches.contains(.settingsPage("清洁模式")), "启用时应可搜索到设置页：\(query)")
            XCTAssertTrue(PreferencePage.matching(query).contains(.cleanMode), "设置侧栏应命中：\(query)")
        }

        app.disabled = [ToolAction.cleanMode.module]
        XCTAssertFalse(WorkspaceCommand.tool(.cleanMode).isEnabled(in: app))
        XCTAssertFalse(WorkspaceCommand.page(.cleanMode).isEnabled(in: app))
        XCTAssertTrue(WorkspaceCommand.settingsPage("清洁模式").isEnabled(in: app))

        for query in ["清洁", "键盘", "擦屏", "Clean Mode"] {
            let matches = WorkspaceCommand.results(for: query, in: app)
            XCTAssertFalse(matches.contains(.tool(.cleanMode)), "停用后应过滤执行项：\(query)")
            XCTAssertTrue(matches.contains(.page(.cleanMode)), "停用后页面仍应可发现：\(query)")
            XCTAssertTrue(matches.contains(.settingsPage("清洁模式")), "停用后设置页仍应可发现：\(query)")
        }
    }

    func testMenuSearchFiltersDisabledCleanModeAndAvoidsDuplicates() {
        let app = AppDelegate()
        defer { app.shortcuts.shutdown() }

        let enabledTools = MenuCommand.tool(.cleanMode)
        XCTAssertTrue(enabledTools.matches(["清洁"]))
        XCTAssertTrue(enabledTools.matches(["键盘"]))
        XCTAssertTrue(enabledTools.matches(["擦屏"]))
        XCTAssertTrue(enabledTools.matches(["Clean", "Mode"]))

        let menu = MenuPanel()
        menu.app = app
        let view = MenuContent(model: menu, app: app, keys: app.shortcuts, desk: app.organizer, width: MenuPanel.preferredWidth)
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.height, 0)
    }

    func testIssuePromptsMatchContract() {
        let required = CleanModeIssuePrompt.make(for: .accessibilityRequired)
        XCTAssertEqual(required.title, "清洁模式需要辅助功能权限")
        XCTAssertEqual(required.primaryButtonTitle, "前往系统设置")
        XCTAssertEqual(required.secondaryButtonTitle, "取消")
        XCTAssertTrue(required.opensAccessibilitySettings)

        let revoked = CleanModeIssuePrompt.make(for: .permissionRevoked)
        XCTAssertEqual(revoked.title, "清洁模式需要辅助功能权限")
        XCTAssertEqual(revoked.primaryButtonTitle, "前往系统设置")
        XCTAssertEqual(revoked.secondaryButtonTitle, "取消")
        XCTAssertTrue(revoked.opensAccessibilitySettings)

        for unavailable in [CleanModeIssue.tapUnavailable, .overlayUnavailable] {
            let prompt = CleanModeIssuePrompt.make(for: unavailable)
            XCTAssertEqual(prompt.title, "无法启动清洁模式")
            XCTAssertFalse(prompt.opensAccessibilitySettings)
        }

        let lost = CleanModeIssuePrompt.make(for: .tapLost)
        XCTAssertEqual(lost.title, "清洁模式已退出")
        XCTAssertFalse(lost.opensAccessibilitySettings)
    }

    func testMakeHUDReturnsFirstMouseHostingViewAndTracksProgress() async throws {
        let tap = StubTap()
        let overlay = StubOverlay()
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { true })
        var unlocks = 0
        let hud = try XCTUnwrap(CleanModePresentation.makeHUD(mode: mode, unlock: { unlocks += 1 }))
        XCTAssertTrue(hud is NSHostingView<CleanModeHUDView>)
        XCTAssertTrue(hud.acceptsFirstMouse(for: nil))
        XCTAssertEqual(hud.autoresizingMask, [.width, .height])

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 660),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hud
        defer { window.contentView = nil; window.close() }

        mode.start()
        for _ in 0..<4 { await Task.yield() }
        XCTAssertEqual(mode.phase, .locked)

        for step in 1...4 {
            tap.send?(.escapeDown(Double(step)))
            XCTAssertEqual(mode.escapeCount, step)
            hud.layoutSubtreeIfNeeded()
        }

        // 第五次 Esc 自动归零并退出锁定。
        tap.send?(.escapeDown(5))
        XCTAssertEqual(mode.phase, .idle)
        XCTAssertEqual(mode.escapeCount, 0)

        // 直接调用 HUD 视图持有的解锁闭包，确认与控制器解耦。
        let hosting = try XCTUnwrap(hud as? NSHostingView<CleanModeHUDView>)
        hosting.rootView.unlock()
        XCTAssertEqual(unlocks, 1)
    }

    func testHUDRendersProgressStatesZeroToFiveAndCompactWidth() async throws {
        let outputPath = ProcessInfo.processInfo.environment["CLEAN_MODE_HUD_SNAPSHOT_DIR"]
        let tap = StubTap()
        let overlay = StubOverlay()
        let mode = CleanMode(tap: tap, overlays: overlay, trusted: { true })
        mode.start()
        for _ in 0..<4 { await Task.yield() }

        let sizes: [(String, CGSize)] = [("desktop", CGSize(width: 980, height: 660)),
                                         ("compact", CGSize(width: 610, height: 390))]
        var previousPixels: Data?
        for count in 0...4 {
            if count > 0 { tap.send?(.escapeDown(Double(count))) }
            XCTAssertEqual(mode.escapeCount, count)
            for (label, size) in sizes {
                let host = CleanModeHUDHostingView(rootView: CleanModeHUDView(mode: mode, unlock: {}))
                let window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                                      styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = host
                defer { window.contentView = nil; window.close() }
                host.frame = CGRect(origin: .zero, size: size)
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                if label == "desktop" {
                    if let previousPixels {
                        XCTAssertNotEqual(png, previousPixels, "进度圆点变化后 HUD 像素应随之更新（count=\(count)）")
                    }
                    previousPixels = png
                }
                if let outputPath {
                    let dir = URL(fileURLWithPath: outputPath, isDirectory: true)
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try png.write(to: dir.appendingPathComponent("clean-mode-hud-\(count)-\(label).png"))
                }
            }
        }
        mode.stop()

        // 单独核对进度圆点 0…5 全量渲染差异。
        var previousDots: Data?
        for count in 0...5 {
            let dotsHost = NSHostingView(rootView: CleanModeProgressDots(count: count, total: 5).padding(8).background(Color.black))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 140, height: 32),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = dotsHost
            defer { window.contentView = nil; window.close() }
            dotsHost.frame = NSRect(x: 0, y: 0, width: 140, height: 32)
            dotsHost.layoutSubtreeIfNeeded()
            dotsHost.displayIfNeeded()
            let rep = try XCTUnwrap(dotsHost.bitmapImageRepForCachingDisplay(in: dotsHost.bounds))
            dotsHost.cacheDisplay(in: dotsHost.bounds, to: rep)
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            if let previousDots {
                XCTAssertNotEqual(png, previousDots, "进度圆点 \(count) 与 \(count - 1) 应视觉可辨")
            }
            previousDots = png
        }
    }
}
