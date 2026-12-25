import AppKit
import FinderMenuKit
import XCTest

final class FinderAssistantTests: XCTestCase {
    private func folder() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private var templatesDirectory: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Finder/Templates", isDirectory: true)
    }

    func testSelectionBackgroundAndMultiItemCopies() throws {
        let directory = try folder()
        let files = ["one file.txt", "两个.md"].map { directory.appendingPathComponent($0) }
        let items = try XCTUnwrap(FinderSelection(items: files, target: directory, isContainer: false))
        XCTAssertEqual(items.copiedText(paths: true), files.map(\.path).joined(separator: "\n"))
        XCTAssertEqual(items.copiedText(paths: false), "one file.txt\n两个.md")
        XCTAssertEqual(items.creationDirectory?.path, directory.path)
        let background = try XCTUnwrap(FinderSelection(items: files, target: directory, isContainer: true))
        XCTAssertEqual(background.urls, [directory])
        XCTAssertEqual(background.creationDirectory, directory)
        let selectedFolder = try XCTUnwrap(FinderSelection(items: [directory], target: nil, isContainer: false))
        XCTAssertEqual(selectedFolder.creationDirectory, directory)
        let scattered = FinderSelection(items: files + [try folder().appendingPathComponent("third")], target: nil, isContainer: false)
        XCTAssertNil(scattered?.creationDirectory)
        XCTAssertNil(FinderSelection(items: [], target: nil, isContainer: false))
    }

    func testConcurrentNewFilesKeepExistingContentsAndProduceValidTemplates() async throws {
        let directory = try folder()
        let existing = directory.appendingPathComponent("未命名.json")
        try Data("keep".utf8).write(to: existing)
        let files = try await withThrowingTaskGroup(of: URL.self) { group in
            for _ in 0..<6 { group.addTask { try FinderFileTemplate.json.create(in: directory) } }
            var files = [URL]()
            for try await url in group { files.append(url) }
            return files
        }
        XCTAssertEqual(Set(files.map(\.lastPathComponent)), Set((2...7).map { "未命名 \($0).json" }))
        XCTAssertEqual(try Data(contentsOf: existing), Data("keep".utf8))
        for file in files { XCTAssertNotNil(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: String]) }
        for type in FinderFileTemplate.allCases where type != .json {
            XCTAssertEqual(try type.create(in: directory, templatesDirectory: templatesDirectory).pathExtension, type.rawValue)
        }
    }

    func testOfficeTemplatesAreVerifiedAndCreatedExclusively() async throws {
        let directory = try folder()
        for type in [FinderFileTemplate.word, .excel, .powerPoint] {
            let existing = directory.appendingPathComponent("未命名.\(type.rawValue)")
            try Data("keep".utf8).write(to: existing)
            let urls = try await withThrowingTaskGroup(of: URL.self) { group in
                for _ in 0..<4 {
                    group.addTask { try type.create(in: directory, templatesDirectory: self.templatesDirectory) }
                }
                var results = [URL]()
                for try await result in group { results.append(result) }
                return results
            }
            XCTAssertEqual(Set(urls.map(\.lastPathComponent)), Set((2...5).map { "未命名 \($0).\(type.rawValue)" }))
            XCTAssertEqual(try Data(contentsOf: existing), Data("keep".utf8))
            XCTAssertTrue(urls.allSatisfy { (try? Data(contentsOf: $0))?.starts(with: [0x50, 0x4b]) == true })
        }
    }

    func testOfficeTemplateFailureDoesNotCreateAFile() throws {
        let directory = try folder()
        let emptyTemplates = try folder()
        XCTAssertThrowsError(try FinderFileTemplate.word.create(in: directory, templatesDirectory: emptyTemplates))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
        let corrupt = emptyTemplates.appendingPathComponent("Blank.xlsx")
        try Data("bad".utf8).write(to: corrupt)
        XCTAssertThrowsError(try FinderFileTemplate.excel.create(in: directory, templatesDirectory: emptyTemplates))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
        let regularFile = directory.appendingPathComponent("not-a-directory")
        try Data().write(to: regularFile)
        XCTAssertThrowsError(try FinderFileTemplate.powerPoint.create(in: regularFile, templatesDirectory: templatesDirectory))
    }

    func testOOXMLTemplatesHaveDeterministicValidPackageStructure() throws {
        let rebuilt = try folder()
        let generator = templatesDirectory.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/generate_finder_templates.py")
        for _ in 0..<2 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            process.arguments = [generator.path, "--out", rebuilt.path]
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
            for name in ["Blank.docx", "Blank.xlsx", "Blank.pptx"] {
                XCTAssertEqual(try Data(contentsOf: templatesDirectory.appendingPathComponent(name)),
                               try Data(contentsOf: rebuilt.appendingPathComponent(name)))
            }
        }

        let inspect = #"""
        import sys
        from pathlib import Path
        from xml.etree import ElementTree as ET
        from zipfile import ZIP_STORED, ZipFile
        for filename in sys.argv[1:]:
            with ZipFile(filename) as archive:
                names = archive.namelist()
                assert names == sorted(names) and len(names) == len(set(names))
                assert archive.comment == b''
                for item in archive.infolist():
                    assert item.compress_type == ZIP_STORED and not item.extra and not item.comment
                    assert item.date_time == (1980, 1, 1, 0, 0, 0) and item.external_attr >> 16 == 0o100644
                    assert item.file_size <= 262144
                    raw = archive.read(item)
                    assert b'\r' not in raw and b'<!DOCTYPE' not in raw.upper()
                    ET.fromstring(raw)
                assert '[Content_Types].xml' in names and '_rels/.rels' in names
                if filename.endswith('.docx'):
                    assert 'word/document.xml' in names
                    assert b'<w:p' in archive.read('word/document.xml')
                elif filename.endswith('.xlsx'):
                    assert 'xl/workbook.xml' in names and 'xl/worksheets/sheet1.xml' in names
                    assert b'Sheet1' in archive.read('xl/workbook.xml')
                    assert b'<sheetData' in archive.read('xl/worksheets/sheet1.xml')
                else:
                    required = ('ppt/presentation.xml', 'ppt/_rels/presentation.xml.rels',
                        'ppt/slides/slide1.xml', 'ppt/slides/_rels/slide1.xml.rels',
                        'ppt/slideLayouts/slideLayout1.xml', 'ppt/slideLayouts/_rels/slideLayout1.xml.rels',
                        'ppt/slideMasters/slideMaster1.xml', 'ppt/slideMasters/_rels/slideMaster1.xml.rels',
                        'ppt/theme/theme1.xml')
                    assert set(required).issubset(names)
                    assert b'sldSz' in archive.read('ppt/presentation.xml')
                    assert b'notesSz' in archive.read('ppt/presentation.xml')
        """#
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-c", inspect] + ["Blank.docx", "Blank.xlsx", "Blank.pptx"].map {
            templatesDirectory.appendingPathComponent($0).path
        }
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
    }

    func testPreferenceLegacyAndOfficeTemplateDecodingMatrix() throws {
        func decode(_ json: String) throws -> FinderPreferences {
            try JSONDecoder().decode(FinderPreferences.self, from: Data(json.utf8))
        }
        XCTAssertEqual(try decode("{}").templates, Set(FinderFileTemplate.allCases))
        XCTAssertEqual(try decode("{\"templates\":null,\"officeTemplates\":null}").templates, Set(FinderFileTemplate.allCases))
        XCTAssertEqual(try decode("{\"templates\":[],\"officeTemplates\":null}").templates, [])
        XCTAssertEqual(try decode("{\"templates\":[\"md\"],\"officeTemplates\":null}").templates, [.markdown])
        XCTAssertEqual(try decode("{\"officeTemplates\":[\"docx\",\"xlsx\",\"unknown\"]}").templates,
                       [.text, .markdown, .json, .html, .word, .excel])
        XCTAssertEqual(try decode("{\"templates\":[\"pptx\",\"md\",\"unknown\"],\"officeTemplates\":[\"txt\",\"pptx\"]}").templates,
                       [.markdown, .powerPoint])
        for json in ["{\"enabled\":null,\"openWith\":false,\"showOpenWithInMenu\":null}", "{\"applications\":null}"] {
            XCTAssertNoThrow(try decode(json))
        }
        XCTAssertFalse(try decode("{\"openWith\":false}").openWith)
        XCTAssertThrowsError(try decode("{\"templates\":[1]}"))
        XCTAssertThrowsError(try decode("{\"officeTemplates\":\"docx\"}"))
        for legacy in ["true", "false", "null", "17", "\"anything\"", "[]", "{}"] {
            XCTAssertNoThrow(try decode("{\"openWith\":false,\"showOpenWithInMenu\":\(legacy)}"))
        }
        XCTAssertThrowsError(try decode("{\"applications\":[{}]}"))

        var preferences = try decode("{\"templates\":[\"txt\",\"docx\"],\"officeTemplates\":[\"pptx\"],\"showOpenWithInMenu\":false}")
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(preferences)) as! [String: Any]
        XCTAssertEqual(encoded["templates"] as? [String], ["txt"])
        XCTAssertEqual(encoded["officeTemplates"] as? [String], ["docx", "pptx"])
        XCTAssertNil(encoded["showOpenWithInMenu"])
        preferences.templates = []
        let empty = try JSONSerialization.jsonObject(with: JSONEncoder().encode(preferences)) as! [String: Any]
        XCTAssertEqual(empty["templates"] as? [String], [])
        XCTAssertEqual(empty["officeTemplates"] as? [String], [])
    }

    func testRequestsAreSingleUseAndHonorLatestSettings() throws {
        let directory = try folder(), store = FinderStore(directory: directory)
        let selection = try XCTUnwrap(FinderSelection(items: [], target: directory, isContainer: true))
        let command = FinderRequest(command: .create(.markdown), selection: selection)
        var prefs = FinderPreferences(applications: [])
        try store.save(prefs)
        let url = try store.enqueue(command)
        XCTAssertFalse(url.absoluteString.contains(directory.path))
        let id = try XCTUnwrap(FinderStore.requestID(url))
        XCTAssertEqual(try store.take(id).selection, selection)
        XCTAssertThrowsError(try store.take(id))
        let next = try XCTUnwrap(FinderStore.requestID(try store.enqueue(command)))
        prefs.templates.remove(.markdown)
        try store.save(prefs)
        XCTAssertEqual(try FinderStore(directory: directory).preferences(), prefs)
        XCTAssertThrowsError(try store.take(next))
        XCTAssertNil(FinderStore.requestID(URL(fileURLWithPath: "/tmp/request")))
    }

    func testLegacyOpenWithKeyIsIgnoredUntilNormalSave() throws {
        let directory = try folder()
        let url = directory.appendingPathComponent("FinderMenus.json")
        let source = Data("{\"openWith\":false,\"showOpenWithInMenu\":{\"legacy\":[1,true,null]},\"templates\":[\"txt\"]}".utf8)
        try source.write(to: url)
        let store = FinderStore(directory: directory)
        let preferences = try store.preferences()
        XCTAssertFalse(preferences.openWith)
        XCTAssertEqual(try Data(contentsOf: url), source)
        try store.save(preferences)
        let saved = try Data(contentsOf: url)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        XCTAssertNil(object["showOpenWithInMenu"])
        XCTAssertFalse(try FinderStore(directory: directory).preferences().openWith)
    }

    @MainActor func testFinderIconPixelsFollowAppearanceAfterBitmapTransfer() throws {
        _ = NSApplication.shared
        let file = try folder().appendingPathComponent("demo.mp4")
        let selection = try XCTUnwrap(FinderSelection(items: [file], target: nil, isContainer: false))
        for style in [NSAppearance.Name.darkAqua, .aqua, .darkAqua] {
            let appearance = try XCTUnwrap(NSAppearance(named: style))
            let menu = FinderMenu.make(for: selection, preferences: FinderPreferences(applications: []),
                                       appearance: appearance) { title, _ in
                NSMenuItem(title: title, action: nil, keyEquivalent: "")
            }
            let items = try XCTUnwrap(menu).items
            XCTAssertEqual(items.count, 5)
            for item in items + items.flatMap({ $0.submenu?.items ?? [] }) {
                let icon = try XCTUnwrap(item.image, item.title)
                XCTAssertEqual(icon.size, NSSize(width: 16, height: 16))
                XCTAssertFalse(icon.isTemplate)
                // 模拟接收方只拿到像素，检查可见笔画以及透明背景。
                let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(icon.tiffRepresentation)))
                XCTAssertEqual(bitmap.colorAt(x: 0, y: 0)?.alphaComponent, 0)
                var visible = 0
                var brightness: CGFloat = 0
                for y in 0..<bitmap.pixelsHigh {
                    for x in 0..<bitmap.pixelsWide {
                        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                              color.alphaComponent > 0.5 else { continue }
                        visible += 1
                        brightness += color.brightnessComponent
                    }
                }
                XCTAssertGreaterThan(visible, 0, item.title)
                let mean = brightness / CGFloat(max(visible, 1))
                if style == .darkAqua { XCTAssertGreaterThan(mean, 0.8, item.title) }
                else { XCTAssertLessThan(mean, 0.2, item.title) }
            }
        }
    }

    @MainActor func testPinnedApplicationsAndTogglesReachNativeMenu() throws {
        _ = NSApplication.shared
        let app = try XCTUnwrap(FinderApplication(url: URL(fileURLWithPath: "/System/Applications/TextEdit.app")))
        let safariURL = try XCTUnwrap(NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari"))
        var unpinned = try XCTUnwrap(FinderApplication(url: safariURL))
        unpinned.pinned = false
        var prefs = FinderPreferences(applications: [app, unpinned])
        let selection = try XCTUnwrap(FinderSelection(items: [], target: try folder(), isContainer: true))
        func menu() -> NSMenu? {
            FinderMenu.make(for: selection, preferences: prefs) { title, _ in
                NSMenuItem(title: title, action: nil, keyEquivalent: "")
            }
        }
        XCTAssertEqual(menu()?.items.prefix(3).map(\.title), ["拷贝路径", "复制文件名", "用 \(app.name) 打开"])
        prefs.copyNames = false
        prefs.templates = [.markdown]
        prefs.openWith = false
        let hidden = try XCTUnwrap(menu())
        XCTAssertNil(hidden.item(withTitle: "指定软件打开…"))
        XCTAssertNil(hidden.item(withTitle: "指定软件打开"))
        XCTAssertEqual(hidden.items.filter { $0.title.hasPrefix("用 ") }.map(\.title), ["用 \(app.name) 打开"])
        XCTAssertTrue(FinderCommand.openApplication(app.id).allowed(in: prefs))
        XCTAssertFalse(FinderCommand.openApplication(unpinned.id).allowed(in: prefs))
        XCTAssertFalse(FinderCommand.chooseApplication.allowed(in: prefs))
        prefs.openWith = true
        let modified = try XCTUnwrap(menu())
        XCTAssertNil(modified.item(withTitle: "复制文件名"))
        XCTAssertEqual(modified.item(withTitle: "新建文件")?.submenu?.items.map(\.title), ["Markdown (.md)"])
        XCTAssertEqual(modified.item(withTitle: "指定软件打开")?.submenu?.items.first?.title, "用 \(unpinned.name) 打开")
        // 容器空白处右键不应显示「快传到手机」，选中文件右键时应显示。
        XCTAssertNil(modified.item(withTitle: "快传到手机"))
        let fileURL = try folder().appendingPathComponent("demo.mp4")
        let fileSelection = try XCTUnwrap(FinderSelection(items: [fileURL], target: nil, isContainer: false))
        let fileMenu = try XCTUnwrap(FinderMenu.make(for: fileSelection, preferences: prefs) { title, _ in
            NSMenuItem(title: title, action: nil, keyEquivalent: "")
        })
        XCTAssertNotNil(fileMenu.item(withTitle: "快传到手机"))
        prefs.sendToPhone = false
        let fileMenuWithoutTransfer = try XCTUnwrap(FinderMenu.make(for: fileSelection, preferences: prefs) { title, _ in
            NSMenuItem(title: title, action: nil, keyEquivalent: "")
        })
        XCTAssertNil(fileMenuWithoutTransfer.item(withTitle: "快传到手机"))
        prefs.enabled = false
        XCTAssertNil(menu())
        XCTAssertFalse(FinderCommand.openApplication(app.id).allowed(in: prefs))
        XCTAssertFalse(FinderCommand.chooseApplication.allowed(in: prefs))
    }

    func testMultiSelectionDeduplicatesAndJoinsPathsByNewline() throws {
        let directory = try folder()
        let first = directory.appendingPathComponent("分片上传文档.md")
        let second = directory.appendingPathComponent("分片上传配置.json")
        let third = directory.appendingPathComponent("notes 03.txt")
        let duplicatedFirst = URL(fileURLWithPath: first.path + "/.")
        let selection = try XCTUnwrap(FinderSelection(items: [first, second, duplicatedFirst, third], target: directory, isContainer: false))
        XCTAssertEqual(selection.urls, [first, second, third])
        XCTAssertEqual(
            selection.copiedText(paths: true),
            [first.path, second.path, third.path].joined(separator: "\n")
        )
        XCTAssertEqual(
            selection.copiedText(paths: false),
            "分片上传文档.md\n分片上传配置.json\nnotes 03.txt"
        )

        // 验证多选列表顺序不同时去重指纹一致，避免不同扩展实例返回顺序微小差异导致漏拦截。
        let reversed = try XCTUnwrap(FinderSelection(items: [third, first, second], target: directory, isContainer: false))
        XCTAssertEqual(selection.menuSignature(menuKind: 0), reversed.menuSignature(menuKind: 0))

        // 验证非容器选区可用实时多选列表更新，容器选区保持目录不变。
        let single = try XCTUnwrap(FinderSelection(items: [first], target: directory, isContainer: false))
        XCTAssertEqual(single.resolved(liveItems: [first, second]).copiedText(paths: true), "\(first.path)\n\(second.path)")
        XCTAssertEqual(single.resolved(liveItems: []).urls, [first])
        let container = try XCTUnwrap(FinderSelection(items: [], target: directory, isContainer: true))
        XCTAssertEqual(container.resolved(liveItems: [first, second]).urls, [directory])
    }

    func testMenuPresentationLeaseDeduplicatesConcurrentProcesses() throws {
        let directory = try folder()
        let store = FinderStore(directory: directory)
        let signature = "0|0|/tmp/a.md\0/tmp/b.json"

        // 首个扩展进程签发菜单成功，另一个异常并存进程在短窗口内针对同一选区的重复请求应被拦截。
        XCTAssertTrue(store.claimMenuPresentation(signature: signature, pid: 36689, now: 100.0, window: 0.6))
        XCTAssertFalse(store.claimMenuPresentation(signature: signature, pid: 36691, now: 100.05, window: 0.6))

        // 同一进程连续请求不应自我拦截；超过去重窗口或不同选区的其他进程（如打开/保存面板）应正常放行。
        XCTAssertTrue(store.claimMenuPresentation(signature: signature, pid: 36689, now: 100.1, window: 0.6))
        XCTAssertTrue(store.claimMenuPresentation(signature: "0|0|/tmp/other.txt", pid: 6121, now: 100.15, window: 0.6))
        XCTAssertTrue(store.claimMenuPresentation(signature: signature, pid: 36691, now: 100.8, window: 0.6))
    }
}
