import AppKit
import FinderMenuKit
import SwiftUI
import XCTest
@testable import Shoubian

@MainActor
final class FinderSettingsTests: XCTestCase {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func makeApplication(_ id: String, name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name + ".app", isDirectory: true)
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": id, "CFBundleName": name, "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        return url
    }

    func testAddingMovedApplicationUpdatesOriginalWithoutLosingItsPinnedState() throws {
        let folder = try root()
        let store = FinderStore(directory: folder)
        try store.save(FinderPreferences(applications: []))
        let model = FinderSettingsModel()
        let source = FinderSettingsSource(store: { store }, isEnabled: { true })
        model.reload(source)
        let identifier = "example." + UUID().uuidString
        let old = try makeApplication(identifier, name: "旧位置", in: folder)
        let new = try makeApplication(identifier, name: "新位置", in: folder)
        model.addApps([old, old])
        XCTAssertEqual(try store.preferences().applications.count, 1)
        XCTAssertTrue(model.change { $0.applications[0].pinned = false })
        model.addApps([old])
        XCTAssertTrue(model.notice?.contains("已在列表") == true)
        model.addApps([new])
        model.reload(source)
        let stored = try XCTUnwrap(model.preferences.applications.first)
        XCTAssertEqual(stored.url?.standardizedFileURL.path, new.standardizedFileURL.path)
        XCTAssertFalse(stored.pinned)
        XCTAssertEqual(model.preferences.applications.count, 1)
        model.addApps([folder])
        XCTAssertTrue(model.notice?.contains("无效") == true)
        XCTAssertEqual(model.preferences, try store.preferences())
    }

    func testAppMovesStayInMenuSectionAndRemovalCanBeUndone() throws {
        let folder = try root()
        let store = FinderStore(directory: folder)
        var apps = try ["写作", "预览", "整理"].map { name in
            try XCTUnwrap(FinderApplication(url: makeApplication("example." + UUID().uuidString, name: name, in: folder)))
        }
        apps[1].pinned = false
        try store.save(FinderPreferences(applications: apps))
        let model = FinderSettingsModel()
        model.reload(FinderSettingsSource(store: { store }, isEnabled: { true }))
        model.move(apps[0].id, by: -1)
        model.move(apps[1].id, by: 1)
        XCTAssertEqual(model.preferences.applications, apps)
        model.move(apps[2].id, by: -1)
        let expected = [apps[2], apps[1], apps[0]]
        XCTAssertEqual(try store.preferences().applications, expected)
        model.remove(apps[1].id)
        XCTAssertEqual(model.removed?.index, 1)
        var concurrent = try store.preferences()
        concurrent.newFile = false
        try store.save(concurrent)
        model.undoRemoval()
        model.undoRemoval()
        XCTAssertEqual(try store.preferences().applications, expected)
        XCTAssertFalse(model.preferences.newFile)
        XCTAssertNil(model.removed)
    }

    func testUnavailableStoreNeverWritesDefaultsAndCanBeRetried() throws {
        let folder = try root()
        let store = FinderStore(directory: folder)
        var prefs = FinderPreferences(applications: [])
        prefs.copyNames = false
        try store.save(prefs)
        let model = FinderSettingsModel()
        model.reload(FinderSettingsSource(store: { throw FinderIntegrationError.sharedFolder }, isEnabled: { false }))
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.change { $0.enabled = false })
        model.reload(FinderSettingsSource(store: { store }, isEnabled: { true }))
        XCTAssertNil(model.error)
        XCTAssertTrue(model.systemEnabled)
        XCTAssertEqual(model.preferences, prefs)
    }

    func testShowOpenWithInMenuPreservesApplicationsPinnedAndOrder() throws {
        let folder = try root()
        let store = FinderStore(directory: folder)
        var apps = try ["编辑器", "浏览器", "终端"].map { name in
            try XCTUnwrap(FinderApplication(url: makeApplication("example." + UUID().uuidString, name: name, in: folder)))
        }
        apps[1].pinned = false
        var initial = FinderPreferences(applications: apps)
        initial.templates = [.text, .word, .powerPoint]
        try store.save(initial)

        let model = FinderSettingsModel()
        model.reload(FinderSettingsSource(store: { store }, isEnabled: { true }))
        XCTAssertTrue(model.preferences.showOpenWithInMenu)

        let showFlag = model.flag(\.showOpenWithInMenu)
        showFlag.wrappedValue = false

        let hidden = try store.preferences()
        XCTAssertFalse(hidden.showOpenWithInMenu)
        XCTAssertTrue(hidden.openWith)
        XCTAssertEqual(hidden.applications, apps)
        XCTAssertEqual(hidden.templates, initial.templates)

        let selection = try XCTUnwrap(FinderSelection(items: [], target: folder, isContainer: true))
        let hiddenMenu = try XCTUnwrap(FinderMenu.make(for: selection, preferences: hidden) { title, _ in
            NSMenuItem(title: title, action: nil, keyEquivalent: "")
        })
        XCTAssertNil(hiddenMenu.item(withTitle: "用 \(apps[0].name) 打开"))
        XCTAssertNil(hiddenMenu.item(withTitle: "用 \(apps[2].name) 打开"))
        XCTAssertNil(hiddenMenu.item(withTitle: "指定软件打开"))
        XCTAssertNil(hiddenMenu.item(withTitle: "指定软件打开…"))
        XCTAssertTrue(FinderCommand.openApplication(apps[0].id).allowed(in: hidden))
        XCTAssertTrue(FinderCommand.chooseApplication.allowed(in: hidden))

        model.flag(\.showOpenWithInMenu).wrappedValue = true
        let restored = try store.preferences()
        XCTAssertTrue(restored.showOpenWithInMenu)
        XCTAssertEqual(restored.applications, apps)
        XCTAssertEqual(restored.templates, initial.templates)

        let visibleMenu = try XCTUnwrap(FinderMenu.make(for: selection, preferences: restored) { title, _ in
            NSMenuItem(title: title, action: nil, keyEquivalent: "")
        })
        let topLevelPinned = visibleMenu.items.filter { $0.title.hasPrefix("用 ") }.map(\.title)
        XCTAssertEqual(topLevelPinned, ["用 \(apps[0].name) 打开", "用 \(apps[2].name) 打开"])
        XCTAssertEqual(visibleMenu.item(withTitle: "指定软件打开")?.submenu?.items.first?.title, "用 \(apps[1].name) 打开")
    }

    func testOpenWithVisibilityTruthTableAndBannerRecovery() throws {
        for enabled in [false, true] {
            for openWith in [false, true] {
                for showInMenu in [false, true] {
                    var prefs = FinderPreferences(applications: [])
                    prefs.enabled = enabled
                    prefs.openWith = openWith
                    prefs.showOpenWithInMenu = showInMenu

                    let banner = FinderOpenWithBanner.resolve(for: prefs)
                    if !enabled {
                        XCTAssertNil(banner)
                    } else if !openWith {
                        XCTAssertEqual(banner, .disabled)
                        XCTAssertEqual(banner?.message, "指定软件打开已关闭")
                        XCTAssertEqual(banner?.actionTitle, "开启")
                        var restored = prefs
                        banner?.restore(&restored)
                        XCTAssertTrue(restored.openWith)
                        XCTAssertEqual(restored.showOpenWithInMenu, showInMenu)
                        XCTAssertEqual(FinderOpenWithBanner.resolve(for: restored), showInMenu ? nil : .hiddenInMenu)
                    } else if !showInMenu {
                        XCTAssertEqual(banner, .hiddenInMenu)
                        XCTAssertEqual(banner?.message, "已从右键菜单隐藏")
                        XCTAssertEqual(banner?.actionTitle, "恢复显示")
                        var restored = prefs
                        banner?.restore(&restored)
                        XCTAssertTrue(restored.showOpenWithInMenu)
                        XCTAssertTrue(restored.openWith)
                        XCTAssertNil(FinderOpenWithBanner.resolve(for: restored))
                    } else {
                        XCTAssertNil(banner)
                    }
                }
            }
        }

        let folder = try root()
        let store = FinderStore(directory: folder)
        try Data("{}".utf8).write(to: folder.appendingPathComponent("FinderMenus.json"))
        let model = FinderSettingsModel()
        model.reload(FinderSettingsSource(store: { store }, isEnabled: { true }))
        XCTAssertTrue(model.preferences.showOpenWithInMenu)

        // 隐藏后再关闭功能与总开关，重开后应保留隐藏记忆值。
        model.flag(\.showOpenWithInMenu).wrappedValue = false
        model.flag(\.openWith).wrappedValue = false
        XCTAssertFalse(model.preferences.showOpenWithInMenu)
        XCTAssertFalse(FinderCommand.chooseApplication.allowed(in: model.preferences))
        model.flag(\.enabled).wrappedValue = false
        XCTAssertFalse(model.preferences.showOpenWithInMenu)
        model.flag(\.enabled).wrappedValue = true
        model.flag(\.openWith).wrappedValue = true
        XCTAssertFalse(model.preferences.showOpenWithInMenu)
        XCTAssertEqual(FinderOpenWithBanner.resolve(for: model.preferences), .hiddenInMenu)
    }

    func testFinderSearchKeywordsAndSevenTemplates() throws {
        for query in ["Word", "Excel", "PPT", "docx", "xlsx", "pptx", "指定软件打开", "右键菜单显示", "新建文件", "常用软件", "访达"] {
            XCTAssertTrue(PreferencePage.matching(query).contains(.finder), query)
        }

        XCTAssertEqual(
            FinderFileTemplate.allCases.map { "\($0.title) (.\($0.rawValue))" },
            ["纯文本 (.txt)", "Markdown (.md)", "JSON (.json)", "HTML (.html)", "Word (.docx)", "Excel (.xlsx)", "PPT (.pptx)"]
        )

        let folder = try root()
        let store = FinderStore(directory: folder)
        var prefs = FinderPreferences(applications: [])
        prefs.templates = [.text, .markdown, .json, .html]
        prefs.showOpenWithInMenu = false
        try store.save(prefs)
        let model = FinderSettingsModel()
        model.reload(FinderSettingsSource(store: { store }, isEnabled: { true }))
        XCTAssertEqual(model.preferences.templates.count, 4)

        model.change { $0.templates.insert(.word) }
        XCTAssertTrue(try store.preferences().templates.contains(.word))
        XCTAssertFalse(try store.preferences().showOpenWithInMenu)

        model.change { $0.templates = Set(FinderFileTemplate.allCases) }
        XCTAssertEqual(try store.preferences().templates.count, 7)
    }

    func testFinderSettingsRenderCleanlyAtDesktopAndCompactWidths() async throws {
        _ = NSApplication.shared
        let folder = try root()
        let store = FinderStore(directory: folder)
        var apps = try ["写作工具", "预览器", "代码编辑器名称较长测试截断行为"].map { name in
            try XCTUnwrap(FinderApplication(url: makeApplication("example." + UUID().uuidString, name: name, in: folder)))
        }
        apps[2].pinned = false

        let snapshotDir = ProcessInfo.processInfo.environment["SHOUBIAN_FINDER_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }
        if let snapshotDir { try FileManager.default.createDirectory(at: snapshotDir, withIntermediateDirectories: true) }

        struct Scenario {
            let name: String
            let tab: String
            let mutate: (inout FinderPreferences) -> Void
        }
        let scenarios: [Scenario] = [
            Scenario(name: "menu-on", tab: "右键菜单", mutate: { _ in }),
            Scenario(name: "menu-openwith-off", tab: "右键菜单", mutate: { $0.openWith = false }),
            Scenario(name: "menu-hidden", tab: "右键菜单", mutate: { $0.showOpenWithInMenu = false }),
            Scenario(name: "menu-all-off", tab: "右键菜单", mutate: { $0.enabled = false; $0.showOpenWithInMenu = false }),
            Scenario(name: "apps-hidden", tab: "常用软件", mutate: { $0.showOpenWithInMenu = false }),
            Scenario(name: "apps-disabled", tab: "常用软件", mutate: { $0.openWith = false }),
            Scenario(name: "templates-all", tab: "新建文件", mutate: { $0.templates = Set(FinderFileTemplate.allCases) }),
            Scenario(name: "templates-empty", tab: "新建文件", mutate: { $0.templates = [] }),
        ]

        let source = FinderSettingsSource(store: { store }, isEnabled: { true })
        for scenario in scenarios {
            var prefs = FinderPreferences(applications: apps)
            scenario.mutate(&prefs)
            try store.save(prefs)
            for (widthLabel, width) in [("desktop", CGFloat(620)), ("compact", CGFloat(480))] {
                let scheme: ColorScheme = widthLabel == "compact" ? .dark : .light
                let content = FinderSettings(initialTab: scenario.tab)
                    .environment(\.finderSettingsSource, source)
                    .frame(width: width)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(16)
                    .background(HandworkStyle.canvas)
                    .environment(\.colorScheme, scheme)
                    .environment(\.locale, Locale(identifier: "zh_CN"))
                    .environment(\.appearsActive, true)
                let host = NSHostingView(rootView: content)
                host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
                let size = host.fittingSize
                XCTAssertGreaterThan(size.height, 80, "\(scenario.name)-\(widthLabel)")
                XCTAssertLessThanOrEqual(size.width, width + 34, "\(scenario.name)-\(widthLabel) overflowed horizontally")
                if let snapshotDir {
                    let window = NSWindow(
                        contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless],
                        backing: .buffered,
                        defer: false
                    )
                    window.appearance = host.appearance
                    window.contentView = host
                    host.frame = NSRect(origin: .zero, size: size)
                    window.displayIfNeeded()
                    host.layoutSubtreeIfNeeded()
                    try await Task.sleep(for: .milliseconds(350))
                    let settledSize = host.fittingSize
                    window.setContentSize(settledSize)
                    host.frame = NSRect(origin: .zero, size: settledSize)
                    window.displayIfNeeded()
                    host.layoutSubtreeIfNeeded()
                    let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: rep)
                    let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                    try png.write(to: snapshotDir.appendingPathComponent("\(scenario.name)-\(widthLabel)-\(scheme).png"))
                    window.orderOut(nil)
                }
            }
        }
    }
}
