import AppKit
import Carbon
import CoreAudio
import SwiftUI
import XCTest
@testable import Shoubian

@MainActor
final class MicPinUITests: XCTestCase {
    private final class StubClock {
        private struct Waiter {
            let deadline: ContinuousClock.Instant
            let continuation: CheckedContinuation<Void, Error>
        }

        var now = ContinuousClock().now
        private var waiters: [UUID: Waiter] = [:]

        func sleep(_ duration: Duration) async throws {
            let id = UUID()
            let deadline = now.advanced(by: duration)
            try await withTaskCancellationHandler {
                try Task.checkCancellation()
                try await withCheckedThrowingContinuation { waiters[id] = Waiter(deadline: deadline, continuation: $0) }
            } onCancel: {
                Task { @MainActor in self.waiters.removeValue(forKey: id)?.continuation.resume(throwing: CancellationError()) }
            }
        }

        func settle() async {
            for _ in 0..<6 { await Task.yield() }
            try? await Task.sleep(for: .milliseconds(10))
        }

        func waitUntil(_ condition: () -> Bool) async {
            let limit = ContinuousClock.now.advanced(by: .seconds(2))
            while !condition() && ContinuousClock.now < limit {
                await settle()
            }
        }

        func pumpUntil(_ condition: () -> Bool, timeout: Duration = .seconds(3)) async {
            let limit = ContinuousClock.now.advanced(by: timeout)
            await settle()
            while !condition() && ContinuousClock.now < limit {
                if let nextDeadline = waiters.values.map(\.deadline).min() {
                    now = max(now, nextDeadline)
                    for (id, waiter) in waiters where waiter.deadline <= now {
                        waiters.removeValue(forKey: id)
                        waiter.continuation.resume()
                    }
                }
                await settle()
            }
        }

        func advance(_ milliseconds: Int) async {
            await settle()
            now = now.advanced(by: .milliseconds(milliseconds))
            for (id, waiter) in waiters where waiter.deadline <= now {
                waiters.removeValue(forKey: id)
                waiter.continuation.resume()
            }
            await settle()
        }

        var hasWaiters: Bool { !waiters.isEmpty }
    }

    private final class StubHAL: MicPinHAL {
        var list: [MicPinDevice] = []
        var current: AudioDeviceID?
        var listReads = 0
        var defaultReads = 0
        var writes: [AudioDeviceID] = []
        var starts = 0
        var stops = 0
        var listError = false
        var listenFailures = 0
        var rejectWrite = false
        private(set) var receiver: (@Sendable (MicPinEvent) -> Void)?

        func devices() async throws -> [MicPinDevice] {
            listReads += 1
            if listError { throw MicPinIssue.read }
            return list
        }

        func defaultInput() async throws -> AudioDeviceID? {
            defaultReads += 1
            return current
        }

        func setDefaultInput(_ device: MicPinDevice) async throws {
            writes.append(device.id)
            if rejectWrite { throw MicPinIssue.write }
            current = device.id
        }

        func startListening(_ send: @escaping @Sendable (MicPinEvent) -> Void) throws {
            starts += 1
            if listenFailures > 0 { listenFailures -= 1; throw MicPinIssue.listener }
            receiver = send
        }

        func stopListening() {
            if receiver != nil { stops += 1 }
            receiver = nil
        }

        func emit(_ event: MicPinEvent) { receiver?(event) }
    }

    private static let builtIn = MicPinDevice(
        id: 1, uid: "builtin-mic", name: "MacBook Pro 内建麦克风",
        transport: kAudioDeviceTransportTypeBuiltIn, inputChannels: 1, isAlive: true, canBeDefault: true
    )
    private static let usbMic = MicPinDevice(
        id: 2, uid: "usb-mic-1", name: "USB 桌面麦克风",
        transport: kAudioDeviceTransportTypeUSB, inputChannels: 2, isAlive: true, canBeDefault: true
    )
    private static let bluetoothMic = MicPinDevice(
        id: 3, uid: "bt-headset-1", name: "Studio 蓝牙耳机",
        transport: kAudioDeviceTransportTypeBluetooth, inputChannels: 1, isAlive: true, canBeDefault: true
    )
    private static let longNameMic = MicPinDevice(
        id: 4, uid: "usb-mic-long", name: "工作室超长名称会议室全向USB桌面电容麦克风阵列\u{0007}Pro Max Ultra",
        transport: kAudioDeviceTransportTypeUSB, inputChannels: 2, isAlive: true, canBeDefault: true
    )

    private func makeIsolatedApp(
        hal: StubHAL? = nil,
        clock: StubClock? = nil,
        enabled: Bool = true
    ) throws -> (app: AppDelegate, hal: StubHAL, clock: StubClock, suite: String, defaults: UserDefaults) {
        let resolvedHAL = hal ?? StubHAL()
        let resolvedClock = clock ?? StubClock()
        let suite = "MicPinUITests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let controller = MicPin(defaults: defaults, hal: resolvedHAL, now: { resolvedClock.now }, sleep: resolvedClock.sleep)
        let app = AppDelegate(micPin: controller)
        if enabled {
            controller.setEnabled(true)
        }
        return (app, resolvedHAL, resolvedClock, suite, defaults)
    }

    func testEntriesAreUniqueAndQuickToolsStayAtEight() {
        XCTAssertEqual(WorkspaceCommand.paletteActions.filter { $0 == .tool(.micPin) }.count, 1)
        XCTAssertEqual(WorkspaceCommand.quickTools.filter { $0 == .tool(.micPin) }.count, 0)
        XCTAssertEqual(WorkspaceCommand.quickTools.count, 8)
        XCTAssertEqual(PreferencePage.allCases.filter { $0 == .micPin }.count, 1)
        XCTAssertEqual(WorkspaceCommand.settingsPages.filter { $0 == .settingsPage("定音") }.count, 1)
        XCTAssertEqual(ToolAction.tools.filter { $0 == .micPin }.count, 1)
        XCTAssertEqual(WorkspacePage.allCases.filter { $0 == .micPin }.count, 1)
        XCTAssertEqual(WorkspaceCommand.tool(.micPin).title, "切换定音")
        XCTAssertEqual(WorkspaceCommand.page(.micPin).title, "定音")
        XCTAssertEqual(WorkspaceCommand.settingsPage("定音").title, "定音设置")
        XCTAssertTrue(WorkspacePage.micPin.shortcutKey.isEmpty)
        XCTAssertEqual(WorkspacePage.micPin.section, .system)
        XCTAssertEqual(WorkspacePage.micPin.subtitle, "固定默认麦克风")
        if let micIndex = WorkspaceCommand.paletteActions.firstIndex(of: .tool(.micPin)),
           let settingsIndex = WorkspaceCommand.paletteActions.firstIndex(of: .settings) {
            XCTAssertEqual(micIndex + 1, settingsIndex, "定音执行项应位于设置前")
        } else {
            XCTFail("命令面板缺少定音或设置项")
        }
    }

    func testAllPhaseCopyAndFallbackAndNoTechnicalJargon() {
        let cases: [(MicPinPhase, String)] = [
            (.disabled, "此模块已关闭"),
            (.unselected, "请选择麦克风"),
            (.off, "自动保持固定已关闭"),
            (.switching, "正在切换"),
            (.pinned, "已固定"),
            (.fallback, "临时回退（内建麦克风）"),
            (.offline, "已离线，暂无可用内建麦克风"),
            (.suppressed, "已暂停防拉锯"),
            (.failed(.read), "暂时无法读取输入设备"),
            (.failed(.write), "暂时无法切换麦克风"),
            (.failed(.listener), "自动保持暂不可用")
        ]
        let forbidden = ["CoreAudio", "HFP", "SCO", "OSStatus", "AudioDeviceID", "kAudio"]
        for (phase, expected) in cases {
            let title = MicPinPresentation.phaseTitle(for: phase)
            XCTAssertEqual(title, expected)
            for word in forbidden {
                XCTAssertNil(title.range(of: word, options: .caseInsensitive), "文案不应暴露底层实现词：\(word)")
            }
        }
        let fallbackState = MicPinState(
            phase: .fallback, devices: [Self.builtIn], currentUID: Self.builtIn.uid,
            targetUID: Self.usbMic.uid, targetName: Self.usbMic.name, autoKeep: true, targetIsOffline: true
        )
        XCTAssertEqual(MicPinPresentation.detailLine(for: fallbackState), "临时回退（内建麦克风）")
        XCTAssertEqual(MicPinPresentation.compactSummary(for: fallbackState), "临时回退（内建麦克风）")
        XCTAssertEqual(MicPinPresentation.offlineRowText(for: fallbackState), "USB 桌面麦克风 · 已离线")
        XCTAssertEqual(MicPinPresentation.toggleTitle(for: fallbackState), "关闭")
        XCTAssertEqual(MicPinPresentation.badge(for: fallbackState).text, "临时回退")
    }

    func testDeviceTagsDistinguishTargetAndCurrentAndStripControlCharacters() {
        let sameState = MicPinState(
            phase: .pinned, devices: [Self.builtIn, Self.usbMic], currentUID: Self.usbMic.uid,
            targetUID: Self.usbMic.uid, targetName: Self.usbMic.name, autoKeep: true
        )
        XCTAssertEqual(MicPinPresentation.rowTags(for: Self.usbMic, in: sameState), ["固定目标", "当前输入"])
        XCTAssertEqual(MicPinPresentation.rowTags(for: Self.builtIn, in: sameState), [])
        XCTAssertEqual(MicPinPresentation.deviceAccessibilityLabel(for: Self.usbMic, in: sameState),
                       "USB 桌面麦克风，固定目标，当前输入")

        let differentState = MicPinState(
            phase: .off, devices: [Self.builtIn, Self.usbMic, Self.bluetoothMic],
            currentUID: Self.bluetoothMic.uid, targetUID: Self.usbMic.uid, targetName: Self.usbMic.name, autoKeep: false
        )
        XCTAssertEqual(MicPinPresentation.rowTags(for: Self.usbMic, in: differentState), ["固定目标"])
        XCTAssertEqual(MicPinPresentation.rowTags(for: Self.bluetoothMic, in: differentState), ["当前输入"])
        XCTAssertEqual(MicPinPresentation.rowTags(for: Self.builtIn, in: differentState), [])

        XCTAssertFalse(Self.longNameMic.name.contains("\u{0007}"), "名称应过滤控制字符")
        let longState = MicPinState(
            phase: .pinned, devices: [Self.longNameMic], currentUID: Self.longNameMic.uid,
            targetUID: Self.longNameMic.uid, targetName: Self.longNameMic.name, autoKeep: true
        )
        XCTAssertTrue(MicPinPresentation.deviceAccessibilityLabel(for: Self.longNameMic, in: longState)
            .contains("工作室超长名称会议室全向USB桌面电容麦克风阵列Pro Max Ultra"))
    }

    func testSwitchLinkageOfflineClearAndSuppressedReselect() async throws {
        let hal = StubHAL()
        hal.list = [Self.builtIn, Self.usbMic, Self.bluetoothMic]
        hal.current = Self.bluetoothMic.id
        let clock = StubClock()
        let (app, _, _, suite, defaults) = try makeIsolatedApp(hal: hal, clock: clock)
        defer { app.micPin.shutdown(); app.workspaceWindow?.close(); app.shortcuts.shutdown(); defaults.removePersistentDomain(forName: suite) }

        await clock.settle()
        XCTAssertEqual(app.micPin.state.phase, .unselected)
        XCTAssertEqual(MicPinPresentation.toggleTitle(for: app.micPin.state), "去选择")

        // 无目标时调用 invoke 打开定音工作台而不是开启开关。
        app.invoke(.micPin)
        XCTAssertEqual(app.workspacePage, .micPin)
        XCTAssertFalse(app.micPin.state.autoKeep)

        // 选择目标但开关关闭，仅记忆不切换。
        app.micPin.selectTarget(uid: Self.usbMic.uid)
        XCTAssertEqual(app.micPin.state.phase, .off)
        XCTAssertEqual(app.micPin.state.targetUID, Self.usbMic.uid)
        XCTAssertTrue(hal.writes.isEmpty)

        // 调用 invoke 切换开关开启并固定目标。
        app.invoke(.micPin)
        await clock.pumpUntil { app.micPin.state.phase == .pinned }
        XCTAssertEqual(app.micPin.state.phase, .pinned)
        XCTAssertEqual(hal.current, Self.usbMic.id)
        XCTAssertEqual(app.micPin.state.currentUID, Self.usbMic.uid)

        // 目标拔出后回退内建麦克风并保留离线记忆行。
        hal.list = [Self.builtIn, Self.bluetoothMic]
        hal.current = Self.bluetoothMic.id
        hal.emit(.devices)
        await clock.pumpUntil { app.micPin.state.phase == .fallback }
        XCTAssertEqual(app.micPin.state.phase, .fallback)
        XCTAssertTrue(app.micPin.state.targetIsOffline)
        XCTAssertEqual(MicPinPresentation.offlineRowText(for: app.micPin.state), "USB 桌面麦克风 · 已离线")
        XCTAssertTrue(app.micPin.state.autoKeep, "回退应保留开关开启态")
        XCTAssertFalse(app.micPin.state.devices.contains { $0.uid == Self.usbMic.uid }, "离线目标不得出现在在线候选中")

        // 取消固定同时清空目标与关闭开关。
        app.micPin.selectTarget(uid: nil)
        XCTAssertNil(app.micPin.state.targetUID)
        XCTAssertFalse(app.micPin.state.autoKeep)
        XCTAssertFalse(app.micPin.state.targetIsOffline)
        XCTAssertEqual(app.micPin.state.phase, .unselected)

        // 触发 4 次抢麦进入已暂停防拉锯，重选同一在线目标可恢复守卫。
        hal.list = [Self.builtIn, Self.usbMic, Self.bluetoothMic]
        hal.current = Self.usbMic.id
        app.micPin.refreshDevices()
        await clock.pumpUntil { app.micPin.state.devices.contains(where: { $0.uid == Self.usbMic.uid }) }
        app.micPin.selectTarget(uid: Self.usbMic.uid)
        app.micPin.setAutoKeep(true)
        await clock.pumpUntil { app.micPin.state.phase == .pinned }
        for attempt in 1...4 {
            let previousWrites = hal.writes.count
            hal.current = Self.bluetoothMic.id
            hal.emit(.defaultInput)
            await clock.pumpUntil {
                attempt < 4
                    ? (hal.writes.count > previousWrites && app.micPin.state.phase == .pinned && hal.current == Self.usbMic.id)
                    : (app.micPin.state.phase == .suppressed)
            }
        }
        XCTAssertEqual(app.micPin.state.phase, .suppressed)
        XCTAssertTrue(app.micPin.state.autoKeep)
        XCTAssertTrue(MicPinPresentation.canReselectOnlineTarget(in: app.micPin.state))

        app.micPin.selectTarget(uid: Self.usbMic.uid)
        await clock.pumpUntil { app.micPin.state.phase == .pinned && hal.current == Self.usbMic.id }
        XCTAssertEqual(app.micPin.state.phase, .pinned)
        XCTAssertEqual(hal.current, Self.usbMic.id)
    }

    func testShortcutJumpSearchAndDisableReenableFlow() throws {
        let (app, _, _, suite, defaults) = try makeIsolatedApp()
        defer { app.micPin.shutdown(); app.settingsWindow?.close(); app.shortcuts.shutdown(); defaults.removePersistentDomain(forName: suite) }

        app.showShortcutSettings(for: .micPin)
        XCTAssertEqual(app.settingsPage, PreferencePage.shortcuts.rawValue)
        XCTAssertEqual(app.requestedShortcut, .micPin)

        let keywords = ["定音", "麦克风", "输入设备", "蓝牙", "爆音"]
        for query in keywords {
            let enabledMatches = WorkspaceCommand.results(for: query, in: app)
            XCTAssertTrue(enabledMatches.contains(.tool(.micPin)), "启用时应命中执行项：\(query)")
            XCTAssertTrue(enabledMatches.contains(.page(.micPin)), "启用时应命中页面：\(query)")
            XCTAssertTrue(enabledMatches.contains(.settingsPage("定音")), "启用时应命中设置页：\(query)")
            XCTAssertTrue(PreferencePage.matching(query).contains(.micPin), "设置搜索应命中定音：\(query)")
            XCTAssertTrue(MenuCommand.tool(.micPin).matches(query.split(separator: " ")), "菜单搜索应命中：\(query)")
        }

        // 停用后仅过滤执行项，保留页面与设置页；重新启用恢复。
        app.disabled = [ToolAction.micPin.module]
        app.micPin.setEnabled(false)
        XCTAssertFalse(WorkspaceCommand.tool(.micPin).isEnabled(in: app))
        XCTAssertFalse(WorkspaceCommand.page(.micPin).isEnabled(in: app))
        XCTAssertTrue(WorkspaceCommand.settingsPage("定音").isEnabled(in: app))
        for query in keywords {
            let disabledMatches = WorkspaceCommand.results(for: query, in: app)
            XCTAssertFalse(disabledMatches.contains(.tool(.micPin)), "停用后应过滤执行项：\(query)")
            XCTAssertTrue(disabledMatches.contains(.page(.micPin)), "停用后应保留页面：\(query)")
            XCTAssertTrue(disabledMatches.contains(.settingsPage("定音")), "停用后应保留设置页：\(query)")
        }
        WorkspaceCommand.tool(.micPin).perform(in: app)
        XCTAssertEqual(app.micPin.state.phase, .disabled)

        app.disabled = []
        app.micPin.setEnabled(true)
        XCTAssertTrue(WorkspaceCommand.tool(.micPin).isEnabled(in: app))
        XCTAssertTrue(WorkspaceCommand.results(for: "定音", in: app).contains(.tool(.micPin)))
    }

    func testHomeRowVisibilityMenuHeightsAndDisabledEmptyState() async throws {
        _ = NSApplication.shared
        let hal = StubHAL()
        hal.list = [Self.builtIn, Self.usbMic, Self.bluetoothMic]
        hal.current = Self.usbMic.id
        let clock = StubClock()
        let (app, _, _, suite, defaults) = try makeIsolatedApp(hal: hal, clock: clock)
        let menu = MenuPanel(defaults: defaults)
        menu.app = app
        defer {
            menu.close(restore: false)
            app.micPin.shutdown()
            app.shortcuts.shutdown()
            defaults.removePersistentDomain(forName: suite)
        }
        await clock.settle()

        func renderHome() async throws -> Data {
            let size = CGSize(width: 760, height: 600)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            let host = NSHostingView(rootView: WorkspaceHome(app: app, keys: app.shortcuts, desk: app.organizer)
                .environment(\.colorScheme, .dark))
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

        let enabledHome = try await renderHome()
        app.disabled = [ToolAction.micPin.module]
        app.micPin.setEnabled(false)
        let disabledHome = try await renderHome()
        XCTAssertNotEqual(enabledHome, disabledHome, "停用定音后首页应隐藏独立行")

        app.disabled = []
        app.micPin.setEnabled(true)
        await clock.settle()
        let reenabledHome = try await renderHome()
        XCTAssertEqual(reenabledHome, enabledHome, "重新启用定音后首页应恢复独立行")

        func menuHeight() -> CGFloat {
            let host = NSHostingView(rootView: MenuContent(model: menu, app: app, keys: app.shortcuts, desk: app.organizer, width: MenuPanel.preferredWidth))
            host.layoutSubtreeIfNeeded()
            return ceil(host.fittingSize.height)
        }
        let fullHeight = menuHeight()
        app.disabled = [ToolAction.micPin.module]
        app.micPin.setEnabled(false)
        let withoutMicPinHeight = menuHeight()
        XCTAssertLessThan(withoutMicPinHeight, fullHeight, "停用定音后菜单应隐藏独立行并收缩高度")

        // 仅启用定音时不应出现「暂无已启用的工具」空态，高度大于全停用空态以外合理值。
        let onlyMicPinDisabled = Set(app.modules).subtracting([ToolAction.micPin.module])
        app.disabled = onlyMicPinDisabled
        app.micPin.setEnabled(true)
        await clock.settle()
        let onlyMicPinHeight = menuHeight()
        XCTAssertGreaterThan(onlyMicPinHeight, 120, "仅启用定音时菜单应正常显示定音行")

        // 可选导出各关键状态截图供视觉核验。
        let outputPath = ProcessInfo.processInfo.environment["MIC_PIN_AUDIT_DIR"]
        if let outputPath, !outputPath.isEmpty {
            let output = URL(fileURLWithPath: outputPath, isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            app.disabled = []
            app.micPin.setEnabled(true)
            hal.list = [Self.builtIn, Self.usbMic, Self.bluetoothMic, Self.longNameMic]
            hal.current = Self.usbMic.id
            app.micPin.refreshDevices()
            await clock.settle()

            func snap<V: View>(_ view: V, width: CGFloat, height: CGFloat? = nil, dark: Bool, name: String) async throws {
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
                    try await Task.sleep(for: .milliseconds(25))
                }
                let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(finalSize.width * 2), pixelsHigh: Int(finalSize.height * 2),
                                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                rep.size = finalSize
                host.cacheDisplay(in: host.bounds, to: rep)
                try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: output.appendingPathComponent(name))
            }

            // 1. 回退 + 离线记忆行
            app.micPin.selectTarget(uid: Self.usbMic.uid)
            app.micPin.setAutoKeep(true)
            await clock.pumpUntil { app.micPin.state.phase == .pinned }
            hal.list = [Self.builtIn, Self.longNameMic]
            hal.current = Self.bluetoothMic.id
            hal.emit(.devices)
            await clock.pumpUntil { app.micPin.state.phase == .fallback }
            XCTAssertTrue(app.navigate(to: .micPin))
            try await snap(WorkspaceView(app: app), width: 980, height: 660, dark: true, name: "micpin-fallback-workspace-wide-dark.png")
            try await snap(WorkspaceView(app: app), width: 760, height: 500, dark: true, name: "micpin-fallback-workspace-compact-dark.png")
            app.settingsPage = PreferencePage.micPin.rawValue
            try await snap(SettingsView(app: app, keys: app.shortcuts), width: 610, height: 390, dark: true, name: "micpin-fallback-settings-compact-dark.png")
            try await snap(MenuContent(model: menu, app: app, keys: app.shortcuts, desk: app.organizer, width: MenuPanel.preferredWidth),
                           width: MenuPanel.preferredWidth, dark: true, name: "micpin-fallback-menu-dark.png")

            // 2. 已暂停防拉锯 + 长名称截尾
            hal.list = [Self.builtIn, Self.longNameMic, Self.bluetoothMic]
            hal.current = Self.longNameMic.id
            hal.emit(.devices)
            await clock.pumpUntil { app.micPin.state.devices.contains(where: { $0.uid == Self.longNameMic.uid }) }
            app.micPin.selectTarget(uid: Self.longNameMic.uid)
            app.micPin.setAutoKeep(true)
            await clock.pumpUntil { app.micPin.state.phase == .pinned }
            for attempt in 1...4 {
                let previousWrites = hal.writes.count
                hal.current = Self.bluetoothMic.id
                hal.emit(.defaultInput)
                await clock.pumpUntil {
                    attempt < 4
                        ? (hal.writes.count > previousWrites && app.micPin.state.phase == .pinned && hal.current == Self.longNameMic.id)
                        : (app.micPin.state.phase == .suppressed)
                }
            }
            XCTAssertTrue(app.navigate(to: .micPin))
            try await snap(WorkspaceView(app: app), width: 980, height: 660, dark: true, name: "micpin-suppressed-long-workspace-wide-dark.png")
            try await snap(WorkspaceView(app: app), width: 760, height: 500, dark: false, name: "micpin-suppressed-long-workspace-compact-light.png")

            // 3. 停用状态设置页
            app.disabled = [ToolAction.micPin.module]
            app.micPin.setEnabled(false)
            app.settingsPage = PreferencePage.micPin.rawValue
            try await snap(SettingsView(app: app, keys: app.shortcuts), width: 610, height: 390, dark: true, name: "micpin-disabled-settings-dark.png")

            // 4. 仅启用定音的菜单
            app.disabled = onlyMicPinDisabled
            app.micPin.setEnabled(true)
            await clock.settle()
            try await snap(MenuContent(model: menu, app: app, keys: app.shortcuts, desk: app.organizer, width: MenuPanel.preferredWidth),
                           width: MenuPanel.preferredWidth, dark: true, name: "micpin-only-menu-dark.png")
        }
    }
}
