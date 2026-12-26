import AppKit
import Carbon
import SwiftUI
import XCTest
@testable import Shoubian

@MainActor
final class WindowLayoutGridTests: XCTestCase {
    func testAllLayoutsAreReachableByKeyboardAndSkipUnavailableRows() {
        let grid = WindowLayoutGrid.groups.flatMap(\.1)
        XCTAssertEqual(Set(grid), Set(WindowCommand.allCases))
        XCTAssertEqual(grid.count, WindowCommand.allCases.count)
        let single = WindowLayoutGrid.Mode.menu(displays: 1, hasHistory: false)
        let multi = WindowLayoutGrid.Mode.menu(displays: 2, hasHistory: true)
        XCTAssertEqual(single.issue(for: .nextDisplay), .oneScreen)
        XCTAssertEqual(single.issue(for: .restore), .noOriginal)
        XCTAssertTrue(grid.allSatisfy { WindowLayoutGrid.Mode.shortcuts.issue(for: $0) == nil })
        XCTAssertTrue(grid.allSatisfy { multi.issue(for: $0) == nil })
        XCTAssertNil(WindowLayoutGrid.neighbor(of: .left, horizontal: -1, vertical: 0, mode: single))
        XCTAssertEqual(WindowLayoutGrid.neighbor(of: .left, horizontal: 1, vertical: 0, mode: single), .right)
        XCTAssertEqual(WindowLayoutGrid.groups.last?.0, "调整")
        XCTAssertEqual(WindowLayoutGrid.groups.last?.1, [.maximize, .windowFullScreen, .center, .restore])
        XCTAssertEqual(WindowLayoutGrid.neighbor(of: .leftThird, horizontal: 0, vertical: 1, mode: single), .maximize)
        XCTAssertEqual(WindowLayoutGrid.neighbor(of: .leftTwoThirds, horizontal: 0, vertical: 1, mode: single), .windowFullScreen)
        XCTAssertEqual(WindowLayoutGrid.neighbor(of: .maximize, horizontal: 1, vertical: 0, mode: single), .windowFullScreen)
        XCTAssertEqual(WindowLayoutGrid.neighbor(of: .windowFullScreen, horizontal: -1, vertical: 0, mode: single), .maximize)
        XCTAssertEqual(WindowLayoutGrid.neighbor(of: .windowFullScreen, horizontal: 1, vertical: 0, mode: single), .center)
        XCTAssertEqual(WindowLayoutGrid.neighbor(of: .rightThird, horizontal: 0, vertical: 1, mode: single), .center)
        XCTAssertEqual(WindowLayoutGrid.neighbor(of: .rightThird, horizontal: 0, vertical: 1, mode: multi), .nextDisplay)
        XCTAssertNil(WindowLayoutGrid.neighbor(of: .center, horizontal: 1, vertical: 0, mode: single))
        XCTAssertEqual(WindowLayoutGrid.neighbor(of: .center, horizontal: 1, vertical: 0, mode: multi), .restore)
        XCTAssertNil(WindowLayoutGrid.neighbor(of: .restore, horizontal: 0, vertical: 1, mode: multi))
    }

    func testStageManagerLabelsWidthDraftAndRecommendedChord() {
        XCTAssertEqual(StageManagerSide.auto.settingsTitle, "自动")
        XCTAssertEqual(StageManagerSide.left.settingsTitle, "左侧")
        XCTAssertEqual(StageManagerSide.right.settingsTitle, "右侧")

        XCTAssertEqual(StageManagerWidthInput.parse("110"), 110)
        XCTAssertEqual(StageManagerWidthInput.parse(" 240 "), 240)
        XCTAssertEqual(StageManagerWidthInput.parse("１２５"), 125)
        XCTAssertEqual(StageManagerWidthInput.parse("10"), 80)
        XCTAssertEqual(StageManagerWidthInput.parse("-50"), 80)
        XCTAssertEqual(StageManagerWidthInput.parse("500"), 360)
        XCTAssertNil(StageManagerWidthInput.parse(""))
        XCTAssertNil(StageManagerWidthInput.parse("   "))
        XCTAssertNil(StageManagerWidthInput.parse("110.5"))
        XCTAssertNil(StageManagerWidthInput.parse("abc"))
        XCTAssertNil(StageManagerWidthInput.parse("99999999999999999999999999"))
        XCTAssertEqual(StageManagerWidthInput.commit("abc", current: 140), 140)
        XCTAssertEqual(StageManagerWidthInput.commit("", current: 140), 140)
        XCTAssertEqual(StageManagerWidthInput.commit("79", current: 140), 80)
        XCTAssertEqual(StageManagerWidthInput.commit("361", current: 140), 360)

        let recommended = WindowCommand.windowFullScreen.chord
        XCTAssertEqual(recommended.display, "⌃⌥空格")
        XCTAssertEqual(ToolAction.window(.windowFullScreen).recommendedChord, recommended)
        XCTAssertNil(ToolAction.window(.maximize).recommendedChord)

        for query in ["窗口全屏", "台前调度", "避让", "⌃⌥空格"] {
            XCTAssertTrue(PreferencePage.matching(query).contains(.windows), query)
        }
    }

    func testStageManagerOptionsRenderCleanlyInLightAndDark() async throws {
        _ = NSApplication.shared
        let root = ProcessInfo.processInfo.environment["SHOUBIAN_WINDOW_LAYOUT_DIR"].map { URL(fileURLWithPath: $0) }
        if let root { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }

        for avoiding in [false, true] {
            let suite = UUID().uuidString
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let manager = WindowManager(defaults: defaults)
            manager.avoidStageManager = avoiding
            manager.stageManagerSide = avoiding ? .left : .right
            manager.stageManagerWidth = 140

            for (widthLabel, width) in [("desktop", CGFloat(620)), ("compact", CGFloat(480))] {
                for scheme in [ColorScheme.light, .dark] {
                    let variant = "options-\(avoiding ? "on" : "off")-\(widthLabel)-\(scheme)"
                    let content = WindowOptions(manager: manager)
                        .frame(width: width)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(16)
                        .background(HandworkStyle.canvas)
                        .defaultAppStorage(defaults)
                        .environment(\.colorScheme, scheme)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                        .environment(\.appearsActive, true)
                    let host = NSHostingView(rootView: content)
                    let window = NSWindow(contentRect: .init(origin: .zero, size: host.fittingSize),
                                          styleMask: .borderless, backing: .buffered, defer: false)
                    window.isReleasedWhenClosed = false
                    defer { window.close() }
                    window.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
                    window.contentView = host
                    host.appearance = window.appearance
                    window.setContentSize(host.fittingSize)
                    for _ in 0..<3 {
                        host.layoutSubtreeIfNeeded()
                        host.displayIfNeeded()
                        try await Task.sleep(for: .milliseconds(16))
                    }
                    XCTAssertEqual(host.bounds.width, width + 32, variant)
                    XCTAssertGreaterThan(host.bounds.height, 180, variant)
                    XCTAssertLessThan(host.bounds.height, 500, variant)
                    XCTAssertEqual(manager.stageManagerSide, avoiding ? .left : .right, variant)
                    XCTAssertEqual(manager.stageManagerWidth, 140, variant)
                    if let root {
                        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                        host.cacheDisplay(in: host.bounds, to: bitmap)
                        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                            .write(to: root.appendingPathComponent(variant + ".png"), options: .atomic)
                    }
                }
            }
        }
    }

    func testCompactMenuAndWorkspaceFitWithAllShortcutsAndErrors() async throws {
        _ = NSApplication.shared
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = ProcessInfo.processInfo.environment["SHOUBIAN_WINDOW_LAYOUT_DIR"].map { URL(fileURLWithPath: $0) }
        if let root { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        for bound in [false, true] {
            if bound {
                for command in WindowCommand.allCases {
                    var key = command.chord
                    if command == .middleThird {
                        key = KeyChord(code: 49, modifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey), label: "空格")
                    }
                    defaults.set(try JSONEncoder().encode(key), forKey: "key." + ToolAction.window(command).rawValue)
                }
                defaults.set(["test.app": String(repeating: "很长的应用名称", count: 10)], forKey: "windows.ignored")
            }
            let keys = Shortcuts(defaults: defaults)
            defer { keys.shutdown() }
            if bound { keys.errors[.window(.bottomRight)] = "该组合键已被占用" }
            let manager = WindowManager(defaults: defaults)
            for scheme in [ColorScheme.light, .dark] {
                for compact in [true, false] {
                    let variant = (compact ? "menu" : "workspace") + (bound ? "-bound" : "-empty") + "-\(scheme)"
                    let width: CGFloat = compact ? 332 : 500
                    let mode = WindowLayoutGrid.Mode.menu(displays: bound ? 2 : 1, hasHistory: bound)
                    let menu = WindowLayoutGrid(keys: keys, mode: mode, select: { _ in XCTFail("离屏渲染不应执行布局") })
                    let workspace = WindowWorkspaceView(manager: manager, keys: keys) { _ in XCTFail("离屏渲染不应打开设置") }
                    let content = (compact ? AnyView(menu) : AnyView(workspace.frame(height: 560)))
                        .frame(width: width).fixedSize(horizontal: false, vertical: true).padding(14)
                        .background(HandworkStyle.canvas).defaultAppStorage(defaults)
                        .environment(\.colorScheme, scheme).environment(\.locale, Locale(identifier: "zh_CN"))
                        .environment(\.appearsActive, true)
                    let host = NSHostingView(rootView: content)
                    let window = NSWindow(contentRect: .init(origin: .zero, size: host.fittingSize),
                                          styleMask: .borderless, backing: .buffered, defer: false)
                    window.isReleasedWhenClosed = false
                    defer { window.close() }
                    window.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
                    window.contentView = host
                    window.setContentSize(host.fittingSize)
                    for _ in 0..<3 {
                        host.layoutSubtreeIfNeeded()
                        host.displayIfNeeded()
                        try await Task.sleep(for: .milliseconds(16))
                    }
                    XCTAssertFalse(window.isVisible)
                    XCTAssertEqual(host.bounds.width, width + 28, variant)
                    XCTAssertGreaterThan(host.bounds.height, 250, variant)
                    XCTAssertLessThanOrEqual(host.bounds.height, compact ? 420 : 588, variant)
                    if let root {
                        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                        host.cacheDisplay(in: host.bounds, to: bitmap)
                        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                            .write(to: root.appendingPathComponent(variant + ".png"), options: .atomic)
                    }
                }
            }
        }
    }
}
