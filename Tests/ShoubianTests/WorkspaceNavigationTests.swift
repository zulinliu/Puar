import AppKit
import Carbon
import XCTest
@testable import Shoubian

@MainActor
final class WorkspaceNavigationTests: XCTestCase {
    func testQuickTodoSurvivesToolAndWindowChangesAndClearsOnlyAfterCommit() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let desk = OrganizerController(database: root.appendingPathComponent("notes.sqlite"))
        let app = AppDelegate(organizer: desk)
        defer { app.workspaceWindow?.close(); app.clip.shutdown(); app.shortcuts.shutdown() }
        app.showWorkspace(.organizer)
        desk.quickTodo = "  确认印刷日期  "
        XCTAssertTrue(app.navigate(to: .home))
        app.workspaceWindow?.performClose(nil)
        XCTAssertNil(app.workspaceWindow)
        app.showWorkspace(.organizer)
        XCTAssertEqual(desk.quickTodo, "  确认印刷日期  ")
        XCTAssertTrue(desk.hasQuickTodo)
        let item = try XCTUnwrap(desk.addQuickTodo { DeskItem(kind: .todo, title: $0, tags: ["印刷"]) })
        XCTAssertEqual(item.title, "确认印刷日期")
        XCTAssertEqual(desk.pendingTodos.first?.tags, ["印刷"])
        XCTAssertTrue(desk.quickTodo.isEmpty)
        XCTAssertNil(desk.addQuickTodo())
        XCTAssertEqual(desk.pendingTodos.count, 1)

        let unavailable = OrganizerController(database: root)
        unavailable.quickTodo = "还不能保存"
        XCTAssertNil(unavailable.addQuickTodo())
        XCTAssertEqual(unavailable.quickTodo, "还不能保存")
        XCTAssertFalse(unavailable.message.isEmpty)
    }

    func testSearchRecognizesPinyinSynonymsAndKeySymbolsWithoutOpeningServices() {
        let micPinSuite = "WorkspaceNavigationTests.MicPin." + UUID().uuidString
        let micPinDefaults = UserDefaults(suiteName: micPinSuite)!
        let stubMicPin = MicPin(defaults: micPinDefaults, hal: NoopMicPinHAL())
        let app = AppDelegate(micPin: stubMicPin)
        defer { app.micPin.shutdown(); micPinDefaults.removePersistentDomain(forName: micPinSuite); app.shortcuts.shutdown() }
        for (query, command) in [
            ("fanyi", WorkspaceCommand.page(.translation)), ("ＦＹ", .page(.translation)),
            ("jietuquzi", .tool(.regionOCR)), ("识别 文字", .tool(.regionOCR)),
            ("片段库", .destination(.snippets)), ("完成历史", .destination(.completed)),
            ("代理", .page(.proxy)), ("快传", .page(.transfer)),
            ("代理订阅", .destination(.sources)), ("代理规则", .destination(.rules)),
            ("代理节点", .destination(.nodes)), ("开机自启动", .settingsPage("通用")),
            ("检查更新", .settingsPage("关于")), ("深色", .settingsPage("通用")),
            ("finder", .settingsPage("右键助手")), ("⌘1", .page(.home))
        ] {
            XCTAssertEqual(WorkspaceCommand.results(for: query, in: app).first, command, query)
        }
        XCTAssertNil(app.existingRelay)
        XCTAssertNil(app.existingTransfer)
        let search = CommandSearch("Control+Option+A")
        XCTAssertNotNil(WorkspaceCommand.tool(.capture).rank(in: search, shortcut: "⌃⌥A"))
        XCTAssertNil(WorkspaceCommand.tool(.capture).rank(in: search, shortcut: "⌃⌥S"))
        XCTAssertNil(WorkspaceCommand.tool(.capture).rank(in: search, shortcut: "⌃⌥⇧A"))
        XCTAssertNil(WorkspaceCommand.page(.home).rank(in: CommandSearch("cmd+1"), shortcut: "⌘F1"))
        XCTAssertEqual(WorkspaceCommand.tool(.capture).rank(in: CommandSearch("alt ctrl a"), shortcut: "⌃⌥A"), 0)
        XCTAssertEqual(WorkspaceCommand.tool(.window(.left)).rank(in: CommandSearch("ctrl + alt + left"), shortcut: "⌃⌥←"), 0)
        XCTAssertTrue(MenuCommand.tool(.recording).matches(["luping"]))
        XCTAssertTrue(MenuCommand.tool(.clipboard).matches(["jtb"]))
        XCTAssertEqual(PreferencePage.matching("系统 日志").first, .data)
        XCTAssertEqual(PreferencePage.matching("快捷键").first, .shortcuts)
        XCTAssertEqual(PreferencePage.matching("麦克风").first, .permissions)
        XCTAssertTrue(PreferencePage.matching("麦克风").contains(.micPin))
        for query in ["定音", "麦克风", "输入设备", "蓝牙", "爆音"] {
            let matches = WorkspaceCommand.results(for: query, in: app)
            XCTAssertTrue(matches.contains(.tool(.micPin)), query)
            XCTAssertTrue(matches.contains(.page(.micPin)), query)
            XCTAssertTrue(matches.contains(.settingsPage("定音")), query)
            XCTAssertTrue(MenuCommand.tool(.micPin).matches(query.split(separator: " ")), query)
        }
        app.disabled = [ToolAction.micPin.module]
        app.micPin.setEnabled(false)
        for query in ["定音", "麦克风", "输入设备", "蓝牙", "爆音"] {
            let matches = WorkspaceCommand.results(for: query, in: app)
            XCTAssertFalse(matches.contains(.tool(.micPin)), query)
            XCTAssertTrue(matches.contains(.page(.micPin)), query)
            XCTAssertTrue(matches.contains(.settingsPage("定音")), query)
        }
        app.disabled = []
        app.micPin.setEnabled(true)
        XCTAssertTrue(WorkspaceCommand.results(for: "定音", in: app).contains(.tool(.micPin)))
        XCTAssertEqual(PreferencePage.matching("截图").first, .capture)
        XCTAssertTrue(PreferencePage.matching("矩形").contains(.capture))
        XCTAssertTrue(PreferencePage.matching("标注").contains(.capture))
    }

    func testDeepLinksRespectDisabledModulesAndLoadOnlyRequestedContents() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let desk = OrganizerController(database: root.appendingPathComponent("organizer.sqlite"))
        let app = AppDelegate(organizer: desk)
        defer { app.clip.shutdown(); app.shortcuts.shutdown() }
        app.disabled = [ToolAction.proxy.module, ToolAction.clipboard.module]
        XCTAssertFalse(WorkspaceCommand.results(for: "订阅", in: app).contains(.destination(.sources)))
        WorkspaceDestination.sources.open(in: app)
        WorkspaceDestination.snippets.open(in: app)
        XCTAssertEqual(app.workspacePage, .home)
        XCTAssertNil(app.existingRelay)
        app.disabled = []
        WorkspaceDestination.snippets.open(in: app)
        XCTAssertEqual(app.workspacePage, .clipboard)
        XCTAssertTrue(app.clip.showingSnippetLibrary)
        WorkspaceDestination.clipboardHistory.open(in: app)
        XCTAssertFalse(app.clip.showingSnippetLibrary)
        for section in [WorkspaceDestination.notes, .completed, .todos] {
            section.open(in: app)
            XCTAssertEqual(app.workspacePage, .organizer)
            XCTAssertEqual(desk.section, section.rawValue)
        }
        XCTAssertNil(app.existingRelay)
        XCTAssertNil(app.existingTransfer)
    }

    func testQuickSetupRoutesWindowLayoutsWithoutAmbiguousTitles() {
        for target in WorkspaceDestination.allCases {
            let command = WorkspaceCommand.destination(target)
            XCTAssertNotNil(NSImage(systemSymbolName: command.symbol, accessibilityDescription: nil), target.rawValue)
            XCTAssertEqual(MenuCommand.open(command).symbol, target.symbol)
        }
        let hotkeys = WorkspacePage.allCases.map(\.shortcutKey).filter { !$0.isEmpty }
        XCTAssertFalse(hotkeys.contains("0"), "⌘0 需保留给打开主界面")
        XCTAssertEqual(hotkeys, ["1", "2", "3", "4", "5", "6", "7", "8", "9"])
        XCTAssertTrue(WorkspacePage.micPin.shortcutKey.isEmpty)
        XCTAssertEqual(Set(hotkeys).count, hotkeys.count)
        let layouts = WindowCommand.allCases.map { WorkspaceCommand.tool(.window($0)) }
        let search = CommandSearch("左上四分屏")
        XCTAssertEqual(search.ranked(layouts) { $0.rank(in: search) }, [.tool(.window(.topLeft))])
        XCTAssertEqual(Set(layouts.map(\.title)).count, layouts.count)
        XCTAssertEqual(WorkspaceCommand.settingsPages.count, PreferencePage.allCases.count)
        XCTAssertTrue(CommandSearch("窗口全屏").ranked(layouts) { $0.rank(in: CommandSearch("窗口全屏")) }.first == .tool(.window(.windowFullScreen)))
        XCTAssertTrue(CommandSearch("⌃⌥空格").ranked(layouts) { $0.rank(in: CommandSearch("⌃⌥空格")) }.contains(.tool(.window(.windowFullScreen))))
    }

    func testPermissionGuideOnlyVisitsOutstandingPermissionsAndMatchesMicrophoneState() {
        var state = PermissionState(screen: false, microphone: .notDetermined, accessibility: false)
        XCTAssertEqual(PermissionGuideStep.accessibility.nextMissing(in: state), .screenCapture)
        XCTAssertEqual(PermissionGuideStep.microphone.nextMissing(in: state), .accessibility)
        XCTAssertTrue(PermissionGuideStep.microphone.instructions(for: state).joined().contains("请求"))
        state.screen = true
        state.microphone = .denied
        XCTAssertTrue(PermissionGuideStep.screenCapture.instructions(for: state).isEmpty)
        XCTAssertEqual(PermissionGuideStep.accessibility.nextMissing(in: state), .microphone)
        XCTAssertTrue(PermissionGuideStep.microphone.instructions(for: state).joined().contains("系统设置"))
        state.accessibility = true
        state.microphone = .restricted
        XCTAssertTrue(PermissionGuideStep.microphone.instructions(for: state).joined().contains("限制"))
        XCTAssertNil(PermissionGuideStep.microphone.nextMissing(in: state))
        state.microphone = .authorized
        for step in PermissionGuideStep.allCases {
            XCTAssertNil(step.nextMissing(in: state))
            XCTAssertTrue(step.instructions(for: state).isEmpty)
        }
    }
}

@MainActor
private final class NoopMicPinHAL: MicPinHAL {
    func devices() async throws -> [MicPinDevice] { [] }
    func defaultInput() async throws -> UInt32? { nil }
    func setDefaultInput(_ device: MicPinDevice) async throws {}
    func startListening(_ send: @escaping @Sendable (MicPinEvent) -> Void) throws {}
    func stopListening() {}
}
