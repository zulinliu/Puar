import AppKit
import Carbon
import SwiftUI
import XCTest
@testable import Shoubian

@MainActor
final class KeepAwakeUITests: XCTestCase {
    private final class StubAssertions: KeepAwakeAsserting {
        var nextID: UInt32 = 100
        var activeIDs: [UInt32: KeepAwakeMode] = [:]
        var failCreate = false
        var failRelease = false
        var releaseError: Error = NSError(domain: "Stub", code: 1)
        var createError: Error = NSError(domain: "Stub", code: 2)

        func create(_ mode: KeepAwakeMode) throws -> UInt32 {
            if failCreate { throw createError }
            let id = nextID
            nextID += 1
            activeIDs[id] = mode
            return id
        }

        func release(_ id: UInt32) throws {
            if failRelease { throw releaseError }
            activeIDs.removeValue(forKey: id)
        }

        func isActive(_ id: UInt32, mode: KeepAwakeMode) throws -> Bool {
            activeIDs[id] == mode
        }
    }

    private final class TestClock {
        var current: ContinuousClock.Instant = ContinuousClock().now
        func advance(seconds: Int) {
            current = current.advanced(by: .seconds(seconds))
        }
    }

    private func makeIsolatedApp(
        assertions: StubAssertions? = nil,
        clock: TestClock? = nil
    ) throws -> (app: AppDelegate, suite: String, defaults: UserDefaults) {
        let resolvedAssertions = assertions ?? StubAssertions()
        let resolvedClock = clock ?? TestClock()
        let suite = "KeepAwakeUITests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let controller = KeepAwake(defaults: defaults, assertions: resolvedAssertions, now: { resolvedClock.current }, automaticTicks: false)
        let app = AppDelegate(keepAwake: controller)
        return (app, suite, defaults)
    }

    func testEntriesAreUniqueAndQuickToolsStayAtEight() {
        XCTAssertEqual(WorkspaceCommand.paletteActions.filter { $0 == .tool(.keepAwake) }.count, 1)
        XCTAssertEqual(WorkspaceCommand.quickTools.filter { $0 == .tool(.keepAwake) }.count, 0)
        XCTAssertEqual(WorkspaceCommand.quickTools.count, 8)
        XCTAssertEqual(PreferencePage.allCases.filter { $0 == .keepAwake }.count, 1)
        XCTAssertEqual(WorkspaceCommand.settingsPages.filter { $0 == .settingsPage("阻止休眠") }.count, 1)
        XCTAssertEqual(ToolAction.tools.filter { $0 == .keepAwake }.count, 1)
        XCTAssertEqual(WorkspacePage.allCases.filter { $0 == .keepAwake }.count, 1)
        XCTAssertEqual(WorkspaceCommand.tool(.keepAwake).title, "切换阻止休眠")
        XCTAssertEqual(WorkspaceCommand.page(.keepAwake).title, "阻止休眠")
        XCTAssertEqual(WorkspaceCommand.settingsPage("阻止休眠").title, "阻止休眠设置")
        XCTAssertTrue(WorkspacePage.keepAwake.shortcutKey.isEmpty)
        XCTAssertEqual(WorkspacePage.keepAwake.section, .system)
    }

    func testSearchKeywordsAndDisabledFiltering() throws {
        let (app, suite, defaults) = try makeIsolatedApp()
        defer { app.shortcuts.shutdown(); defaults.removePersistentDomain(forName: suite) }

        let keywords = ["休眠", "常亮", "唤醒", "咖啡因", "Keep Awake"]
        for query in keywords {
            let matches = WorkspaceCommand.results(for: query, in: app)
            XCTAssertTrue(matches.contains(.tool(.keepAwake)), "启用时应可搜索到执行项：\(query)")
            XCTAssertTrue(matches.contains(.page(.keepAwake)), "启用时应可搜索到工作台页面：\(query)")
            XCTAssertTrue(matches.contains(.settingsPage("阻止休眠")), "启用时应可搜索到设置页：\(query)")
            XCTAssertTrue(PreferencePage.matching(query).contains(.keepAwake), "设置侧栏应命中：\(query)")

            let terms = query.split(separator: " ")
            XCTAssertTrue(MenuCommand.tool(.keepAwake).matches(terms), "菜单搜索应命中：\(query)")
        }

        app.disabled = [ToolAction.keepAwake.module]
        app.keepAwake.setEnabled(false)
        XCTAssertFalse(WorkspaceCommand.tool(.keepAwake).isEnabled(in: app))
        XCTAssertFalse(WorkspaceCommand.page(.keepAwake).isEnabled(in: app))
        XCTAssertTrue(WorkspaceCommand.settingsPage("阻止休眠").isEnabled(in: app))

        // 停用后执行命令被守卫拦截，不会创建任何断言。
        WorkspaceCommand.tool(.keepAwake).perform(in: app)
        XCTAssertEqual(app.keepAwake.state.phase, .idle)

        for query in keywords {
            let matches = WorkspaceCommand.results(for: query, in: app)
            XCTAssertFalse(matches.contains(.tool(.keepAwake)), "停用后应过滤执行项：\(query)")
            XCTAssertTrue(matches.contains(.page(.keepAwake)), "停用后页面仍应可发现：\(query)")
            XCTAssertTrue(matches.contains(.settingsPage("阻止休眠")), "停用后设置页仍应可发现：\(query)")
        }
    }

    func testShortcutJumpTargetsKeepAwakeInShortcutsPage() throws {
        let (app, suite, defaults) = try makeIsolatedApp()
        defer {
            app.settingsWindow?.close()
            app.shortcuts.shutdown()
            defaults.removePersistentDomain(forName: suite)
        }

        app.showShortcutSettings(for: .keepAwake)
        XCTAssertEqual(app.settingsPage, PreferencePage.shortcuts.rawValue)
        XCTAssertEqual(app.requestedShortcut, .keepAwake)
    }

    func testCountdownFormattingAndStateSummaries() {
        XCTAssertEqual(KeepAwakePresentation.formatRemaining(0), "0:00")
        XCTAssertEqual(KeepAwakePresentation.formatRemaining(-5), "0:00")
        XCTAssertEqual(KeepAwakePresentation.formatRemaining(5), "0:05")
        XCTAssertEqual(KeepAwakePresentation.formatRemaining(59), "0:59")
        XCTAssertEqual(KeepAwakePresentation.formatRemaining(1799), "29:59")
        XCTAssertEqual(KeepAwakePresentation.formatRemaining(3599), "59:59")
        XCTAssertEqual(KeepAwakePresentation.formatRemaining(3600), "1:00:00")
        XCTAssertEqual(KeepAwakePresentation.formatRemaining(14400), "4:00:00")
        XCTAssertEqual(KeepAwakePresentation.remainingLabel(for: 1799), "剩余 29:59")
        XCTAssertEqual(KeepAwakePresentation.remainingLabel(for: 3600), "剩余 1:00:00")

        let idle = KeepAwakeState(phase: .idle, mode: .system, duration: .continuous, remainingSeconds: nil)
        XCTAssertEqual(KeepAwakePresentation.timingLabel(for: idle), "已关闭")
        XCTAssertEqual(KeepAwakePresentation.statusSummary(for: idle), "已关闭")
        XCTAssertEqual(KeepAwakePresentation.toggleTitle(for: idle), "开启")

        let activeContinuous = KeepAwakeState(phase: .active, mode: .display, duration: .continuous, remainingSeconds: nil)
        XCTAssertEqual(KeepAwakePresentation.timingLabel(for: activeContinuous), "持续开启")
        XCTAssertEqual(KeepAwakePresentation.statusSummary(for: activeContinuous), "同时保持屏幕常亮 · 持续开启")
        XCTAssertEqual(KeepAwakePresentation.compactSummary(for: activeContinuous), "屏幕常亮 · 持续开启")
        XCTAssertEqual(KeepAwakePresentation.toggleTitle(for: activeContinuous), "关闭")

        let activeTimed = KeepAwakeState(phase: .active, mode: .system, duration: .minutes30, remainingSeconds: 1799)
        XCTAssertEqual(KeepAwakePresentation.timingLabel(for: activeTimed), "剩余 29:59")
        XCTAssertEqual(KeepAwakePresentation.statusSummary(for: activeTimed), "仅防系统空闲休眠 · 剩余 29:59")

        let stopping = KeepAwakeState(phase: .stopping, mode: .system, duration: .minutes30, remainingSeconds: nil)
        XCTAssertEqual(KeepAwakePresentation.timingLabel(for: stopping), "正在关闭")
        XCTAssertEqual(KeepAwakePresentation.statusSummary(for: stopping), "正在关闭")
        XCTAssertEqual(KeepAwakePresentation.toggleTitle(for: stopping), "正在关闭")
    }

    func testRunningCountdownExpiryAndStoppingLinkage() throws {
        let assertions = StubAssertions()
        let clock = TestClock()
        let (app, suite, defaults) = try makeIsolatedApp(assertions: assertions, clock: clock)
        defer { app.shortcuts.shutdown(); defaults.removePersistentDomain(forName: suite) }

        app.keepAwake.setDuration(.hour1)
        app.invoke(.keepAwake)
        XCTAssertEqual(app.keepAwake.state.phase, .active)
        XCTAssertEqual(KeepAwakePresentation.timingLabel(for: app.keepAwake.state), "剩余 1:00:00")

        clock.advance(seconds: 1801)
        app.keepAwake.tick()
        XCTAssertEqual(KeepAwakePresentation.timingLabel(for: app.keepAwake.state), "剩余 29:59")

        app.keepAwake.setMode(.display)
        XCTAssertEqual(KeepAwakePresentation.statusSummary(for: app.keepAwake.state), "同时保持屏幕常亮 · 剩余 29:59")

        // 释放失败进入「正在关闭」状态。
        assertions.failRelease = true
        app.invoke(.keepAwake)
        XCTAssertEqual(app.keepAwake.state.phase, .stopping)
        XCTAssertEqual(KeepAwakePresentation.timingLabel(for: app.keepAwake.state), "正在关闭")

        // 恢复释放后重试回到「已关闭」。
        assertions.failRelease = false
        app.keepAwake.tick()
        XCTAssertEqual(app.keepAwake.state.phase, .idle)
        XCTAssertEqual(KeepAwakePresentation.statusSummary(for: app.keepAwake.state), "已关闭")
        XCTAssertTrue(assertions.activeIDs.isEmpty)

        // 自然到期复位。
        app.keepAwake.setDuration(.minutes30)
        app.invoke(.keepAwake)
        clock.advance(seconds: 1800)
        app.keepAwake.tick()
        XCTAssertEqual(app.keepAwake.state.phase, .idle)
        XCTAssertEqual(KeepAwakePresentation.timingLabel(for: app.keepAwake.state), "已关闭")
    }

    func testIssueMessagesExcludeErrorCodesAndDedupePresenter() {
        XCTAssertEqual(KeepAwakePresentation.message(for: .switchFailed), "切换失败，已保留原模式")
        for issue in [KeepAwakeIssue.startFailed, .switchFailed, .assertionLost, .releaseFailed] {
            let text = KeepAwakePresentation.message(for: issue)
            XCTAssertFalse(text.isEmpty)
            XCTAssertNil(text.range(of: "IOPM", options: .caseInsensitive))
            XCTAssertNil(text.range(of: "IOKit", options: .caseInsensitive))
            XCTAssertNil(text.range(of: "error", options: .caseInsensitive))
        }

        let presenter = KeepAwakeToastPresenter()
        defer { presenter.dismiss() }
        presenter.show(issue: .switchFailed, message: KeepAwakePresentation.message(for: .switchFailed))
        XCTAssertEqual(presenter.activeIssue, .switchFailed)
        // 同类提示仍在显示时重复调用保持去重。
        presenter.show(issue: .switchFailed, message: KeepAwakePresentation.message(for: .switchFailed))
        XCTAssertEqual(presenter.activeIssue, .switchFailed)
        presenter.show(issue: .assertionLost, message: KeepAwakePresentation.message(for: .assertionLost))
        XCTAssertEqual(presenter.activeIssue, .assertionLost)
        presenter.dismiss()
        XCTAssertNil(presenter.activeIssue)
    }

    func testHomeRowVisibilityAndMenuLayoutsWithOddAndEvenToolCounts() async throws {
        _ = NSApplication.shared
        let assertions = StubAssertions()
        let clock = TestClock()
        let (app, suite, defaults) = try makeIsolatedApp(assertions: assertions, clock: clock)
        let menu = MenuPanel(defaults: defaults)
        menu.app = app
        defer {
            menu.close(restore: false)
            app.shortcuts.shutdown()
            defaults.removePersistentDomain(forName: suite)
        }

        func renderHome(dark: Bool = true) async throws -> Data {
            let size = CGSize(width: 760, height: 560)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let host = NSHostingView(rootView: WorkspaceHome(app: app, keys: app.shortcuts, desk: app.organizer)
                .environment(\.colorScheme, dark ? .dark : .light))
            window.contentView = host
            defer { window.contentView = nil; window.close() }
            window.setContentSize(size)
            for _ in 0..<3 {
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                try await Task.sleep(for: .milliseconds(25))
            }
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        }

        // 启用 -> 停用 -> 再次启用，确保首页独立行显隐与模块开关严格同步。
        let enabledHome = try await renderHome()
        app.disabled = [ToolAction.keepAwake.module]
        app.keepAwake.setEnabled(false)
        let disabledHome = try await renderHome()
        XCTAssertNotEqual(enabledHome, disabledHome, "停用阻止休眠后首页应隐藏独立行")

        app.disabled = []
        app.keepAwake.setEnabled(true)
        let reenabledHome = try await renderHome()
        XCTAssertEqual(reenabledHome, enabledHome, "重新启用阻止休眠后首页应恢复独立行")

        // 验证菜单工具格在偶数项（默认）与奇数项（停用一项）及停用阻止休眠下均可正常布局且高度正确响应。
        func menuHeight() -> CGFloat {
            let host = NSHostingView(rootView: MenuContent(model: menu, app: app, keys: app.shortcuts, desk: app.organizer, width: MenuPanel.preferredWidth))
            host.layoutSubtreeIfNeeded()
            return ceil(host.fittingSize.height)
        }
        let evenHeight = menuHeight()
        XCTAssertGreaterThan(evenHeight, 0)

        app.disabled = [ToolAction.pins.module]
        let oddHeight = menuHeight()
        XCTAssertGreaterThan(oddHeight, 0)
        XCTAssertLessThan(oddHeight, evenHeight, "停用一项工具后窗口布局并入双列末行，菜单高度应收敛")

        app.disabled = [ToolAction.keepAwake.module]
        let withoutKeepAwakeHeight = menuHeight()
        XCTAssertGreaterThan(withoutKeepAwakeHeight, 0)
        XCTAssertLessThan(withoutKeepAwakeHeight, evenHeight, "停用阻止休眠后菜单应隐藏独立行并收缩高度")
    }

    func testActiveAndCompactStatesRenderDistinctlyAcrossThemes() async throws {
        let outputPath = ProcessInfo.processInfo.environment["KEEP_AWAKE_AUDIT_DIR"]
        let output = outputPath.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
        if let output {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        }

        let assertions = StubAssertions()
        let clock = TestClock()
        let (app, suite, defaults) = try makeIsolatedApp(assertions: assertions, clock: clock)
        let menu = MenuPanel(defaults: defaults)
        menu.app = app
        let chord = KeyChord(code: UInt32(kVK_ANSI_K), modifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey), label: "K")
        defaults.set(try JSONEncoder().encode(chord), forKey: "key.keepAwake")
        let customKeys = Shortcuts(defaults: defaults)
        defer {
            menu.close(restore: false)
            customKeys.shutdown()
            app.shortcuts.shutdown()
            defaults.removePersistentDomain(forName: suite)
        }

        func renderSnapshot<V: View>(_ view: V, width: CGFloat, height: CGFloat? = nil, dark: Bool, name: String) async throws -> Data {
            let size = CGSize(width: width, height: height ?? 400)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light).environment(\.displayScale, 2))
            window.contentView = host
            defer { window.contentView = nil; window.close() }
            let finalSize = CGSize(width: width, height: height ?? ceil(host.fittingSize.height))
            window.setContentSize(finalSize)
            for _ in 0..<3 {
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                try await Task.sleep(for: .milliseconds(20))
            }
            let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(finalSize.width * 2), pixelsHigh: Int(finalSize.height * 2),
                                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            rep.size = finalSize
            host.cacheDisplay(in: host.bounds, to: rep)
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            if let output {
                try png.write(to: output.appendingPathComponent(name))
            }
            return png
        }

        let idleMenu = try await renderSnapshot(MenuContent(model: menu, app: app, keys: customKeys, desk: app.organizer, width: MenuPanel.preferredWidth),
                                                width: MenuPanel.preferredWidth, dark: true, name: "keepawake-idle-menu-dark.png")

        // 切至 1 小时、常亮运行态，检查等宽倒计时及菜单 360 pt 布局。
        app.keepAwake.setMode(.display)
        app.keepAwake.setDuration(.hour1)
        app.invoke(.keepAwake)

        let activeMenu = try await renderSnapshot(MenuContent(model: menu, app: app, keys: customKeys, desk: app.organizer, width: MenuPanel.preferredWidth),
                                                  width: MenuPanel.preferredWidth, dark: true, name: "keepawake-active-menu-dark.png")
        XCTAssertNotEqual(activeMenu, idleMenu, "开启阻止休眠后菜单栏视图应明显变化")

        if output != nil {
            for dark in [false, true] {
                let theme = dark ? "dark" : "light"
                XCTAssertTrue(app.navigate(to: .keepAwake))
                _ = try await renderSnapshot(WorkspaceView(app: app), width: 980, height: 660, dark: dark, name: "keepawake-active-workspace-wide-\(theme).png")
                _ = try await renderSnapshot(WorkspaceView(app: app), width: 760, height: 500, dark: dark, name: "keepawake-active-workspace-compact-\(theme).png")
                app.settingsPage = PreferencePage.keepAwake.rawValue
                _ = try await renderSnapshot(SettingsView(app: app, keys: customKeys), width: 840, height: 620, dark: dark, name: "keepawake-active-settings-wide-\(theme).png")
                _ = try await renderSnapshot(SettingsView(app: app, keys: customKeys), width: 610, height: 390, dark: dark, name: "keepawake-active-settings-compact-\(theme).png")
                if !dark {
                    _ = try await renderSnapshot(MenuContent(model: menu, app: app, keys: customKeys, desk: app.organizer, width: MenuPanel.preferredWidth),
                                                 width: MenuPanel.preferredWidth, dark: false, name: "keepawake-active-menu-light.png")
                }
                XCTAssertTrue(app.navigate(to: .home))
                _ = try await renderSnapshot(WorkspaceView(app: app), width: 760, height: 500, dark: dark, name: "keepawake-active-home-compact-\(theme).png")
            }
        }

        // 停用状态设置页仅保留启用入口。
        app.disabled = [ToolAction.keepAwake.module]
        app.keepAwake.setEnabled(false)
        app.settingsPage = PreferencePage.keepAwake.rawValue
        let disabledSettings = try await renderSnapshot(SettingsView(app: app, keys: customKeys), width: 610, height: 390, dark: true, name: "keepawake-disabled-settings-dark.png")
        XCTAssertGreaterThan(disabledSettings.count, 0)
    }
}
