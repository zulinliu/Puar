import AppKit
import CryptoKit

package enum FinderFileTemplate: String, Codable, CaseIterable, Identifiable {
    case text = "txt", markdown = "md", json, html, word = "docx", excel = "xlsx", powerPoint = "pptx"
    package var id: Self { self }
    package var title: String {
        switch self {
        case .text: "纯文本"
        case .markdown: "Markdown"
        case .json: "JSON"
        case .html: "HTML"
        case .word: "Word"
        case .excel: "Excel"
        case .powerPoint: "PPT"
        }
    }

    package func create(in directory: URL) throws -> URL {
        switch self {
        case .word, .excel, .powerPoint:
            guard let templateURL = Bundle.main.url(forResource: "Blank", withExtension: rawValue,
                                                    subdirectory: "Finder/Templates") else {
                throw FinderTemplateError.unavailable
            }
            return try create(in: directory, templatesDirectory: templateURL.deletingLastPathComponent())
        case .text, .markdown, .json, .html:
            return try create(in: directory, templatesDirectory: directory)
        }
    }

    package func create(in directory: URL, templatesDirectory: URL) throws -> URL {
        let data: Data
        switch self {
        case .word, .excel, .powerPoint:
            let templateURL = templatesDirectory.appendingPathComponent("Blank").appendingPathExtension(rawValue)
            do {
                data = try Data(contentsOf: templateURL)
            } catch {
                throw FinderTemplateError.unavailable
            }
            guard let expected = Self.templateDigests[self],
                  SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == expected else {
                throw FinderTemplateError.unavailable
            }
        case .text, .markdown:
            data = Data()
        case .json:
            data = Data("{}\n".utf8)
        case .html:
            data = Data("<!doctype html>\n<html>\n<head><meta charset=\"utf-8\"><title></title></head>\n<body></body>\n</html>\n".utf8)
        }

        return try Self.write(data, type: self, in: directory)
    }

    private static let templateDigests: [FinderFileTemplate: String] = [
        .word: "5888b468c473849b5e58d2dbc22ba79df99d4b31616decc49e9abdebef3af6e0",
        .excel: "106b44f780fb9fc91577e308846d906f54842f92b103054ee2d348f8dfa9827a",
        .powerPoint: "a9b0047337c37e8ef92db7e5cd6a8492c672a4fef731f6baeca72961b256bed5",
    ]

    private static func write(_ data: Data, type: Self, in directory: URL) throws -> URL {
        var number = 1
        while true {
            let name = number == 1 ? "未命名" : "未命名 \(number)"
            let url = directory.appendingPathComponent(name).appendingPathExtension(type.rawValue)
            do {
                try data.write(to: url, options: .withoutOverwriting)
                return url
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                number += 1
            }
        }
    }
}

package enum FinderTemplateError: LocalizedError {
    case unavailable
    package var errorDescription: String? { "内置文件模板不可用，请重新安装 Puar" }
}

package struct FinderApplication: Codable, Identifiable, Equatable {
    package let id: String
    package let name: String
    let path: String
    package var pinned = true

    package init?(url: URL) {
        guard url.isFileURL, url.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: url), let identifier = bundle.bundleIdentifier,
              bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL" else { return nil }
        id = identifier
        path = url.path
        let display = FileManager.default.displayName(atPath: url.path)
        name = display.lowercased().hasSuffix(".app") ? String(display.dropLast(4)) : display
    }

    package var url: URL? {
        let original = URL(fileURLWithPath: path, isDirectory: true)
        if FileManager.default.fileExists(atPath: path), Bundle(url: original)?.bundleIdentifier == id { return original }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
    }
}

package struct FinderPreferences: Codable, Equatable {
    package var enabled = true
    package var copyPaths = true
    package var copyNames = true
    package var openWith = true
    package var showOpenWithInMenu = true
    package var newFile = true
    package var sendToPhone = true
    package var templates = Set(FinderFileTemplate.allCases)
    package var applications: [FinderApplication]

    package init(applications: [FinderApplication]) { self.applications = applications }

    private enum CodingKeys: String, CodingKey {
        case enabled, copyPaths, copyNames, openWith, showOpenWithInMenu, newFile, sendToPhone, templates, officeTemplates, applications
    }

    package init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        copyPaths = try container.decodeIfPresent(Bool.self, forKey: .copyPaths) ?? true
        copyNames = try container.decodeIfPresent(Bool.self, forKey: .copyNames) ?? true
        openWith = try container.decodeIfPresent(Bool.self, forKey: .openWith) ?? true
        showOpenWithInMenu = try container.decodeIfPresent(Bool.self, forKey: .showOpenWithInMenu) ?? true
        newFile = try container.decodeIfPresent(Bool.self, forKey: .newFile) ?? true
        sendToPhone = try container.decodeIfPresent(Bool.self, forKey: .sendToPhone) ?? true
        let original = try container.decodeIfPresent([String].self, forKey: .templates)
        let office = try container.decodeIfPresent([String].self, forKey: .officeTemplates)
        var decoded = Set<FinderFileTemplate>()
        if original == nil && office == nil {
            decoded = Set(FinderFileTemplate.allCases)
        } else {
            if let original {
                decoded.formUnion(original.compactMap(FinderFileTemplate.init(rawValue:)))
            } else {
                decoded.formUnion([.text, .markdown, .json, .html])
            }
            decoded.formUnion((office ?? []).compactMap(FinderFileTemplate.init(rawValue:)).filter { Self.officeTemplates.contains($0) })
        }
        templates = decoded
        applications = try container.decodeIfPresent([FinderApplication].self, forKey: .applications) ?? []
    }

    private static let officeTemplates: Set<FinderFileTemplate> = [.word, .excel, .powerPoint]

    package func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(copyPaths, forKey: .copyPaths)
        try container.encode(copyNames, forKey: .copyNames)
        try container.encode(openWith, forKey: .openWith)
        try container.encode(showOpenWithInMenu, forKey: .showOpenWithInMenu)
        try container.encode(newFile, forKey: .newFile)
        try container.encode(sendToPhone, forKey: .sendToPhone)
        try container.encode(FinderFileTemplate.allCases.filter { templates.contains($0) && !Self.officeTemplates.contains($0) }.map(\.rawValue), forKey: .templates)
        try container.encode(FinderFileTemplate.allCases.filter { templates.contains($0) && Self.officeTemplates.contains($0) }.map(\.rawValue), forKey: .officeTemplates)
        try container.encode(applications, forKey: .applications)
    }

    package static func initial() -> Self {
        let apps = ["dev.herdr.app", "dev.zed.ZedG"].compactMap { id in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).flatMap(FinderApplication.init)
        }
        return Self(applications: apps)
    }
}

package struct FinderSelection: Codable, Equatable {
    package let urls: [URL]
    package let isContainer: Bool

    package init?(items: [URL], target: URL?, isContainer: Bool) {
        let raw = isContainer || items.isEmpty ? [target].compactMap { $0 } : items
        guard !raw.isEmpty, raw.allSatisfy(\.isFileURL) else { return nil }
        // 按标准化路径保序去重，避免访达偶发重复返回同一项导致多行路径重复。
        var seen = Set<String>()
        var deduplicated = [URL]()
        deduplicated.reserveCapacity(raw.count)
        for url in raw {
            let key = url.standardizedFileURL.path
            if seen.insert(key).inserted {
                deduplicated.append(url)
            }
        }
        guard !deduplicated.isEmpty else { return nil }
        self.urls = deduplicated
        self.isContainer = isContainer
    }

    /// 当点击菜单项时结合访达实时多选列表校准非容器选区，确保多选文件完整参与操作。
    package func resolved(liveItems: [URL]) -> FinderSelection {
        guard !isContainer, let refreshed = FinderSelection(items: liveItems, target: nil, isContainer: false) else {
            return self
        }
        return refreshed
    }

    /// 生成跨进程右键菜单去重指纹，使用排序后的标准化路径屏蔽不同实例返回顺序差异。
    package func menuSignature(menuKind: Int) -> String {
        let normalized = urls.map { $0.standardizedFileURL.path }.sorted().joined(separator: "\0")
        return "\(menuKind)|\(isContainer ? 1 : 0)|\(normalized)"
    }

    /// 导出复制到剪贴板的路径或文件名，选中多个文件时统一按换行符分隔。
    package func copiedText(paths: Bool) -> String {
        urls.map { paths ? $0.path : $0.lastPathComponent }.joined(separator: "\n")
    }

    package var creationDirectory: URL? {
        guard let first = urls.first else { return nil }
        if isContainer { return first }
        if urls.count == 1 {
            let values = try? first.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if (values?.isDirectory ?? first.hasDirectoryPath) && values?.isPackage != true { return first }
        }
        let parent = first.deletingLastPathComponent()
        return urls.allSatisfy { $0.deletingLastPathComponent().standardizedFileURL == parent.standardizedFileURL } ? parent : nil
    }
}

package enum FinderCommand: Codable, Equatable {
    case create(FinderFileTemplate), openApplication(String), chooseApplication, sendToPhone

    package func allowed(in prefs: FinderPreferences) -> Bool {
        guard prefs.enabled else { return false }
        switch self {
        case .create(let template): return prefs.newFile && prefs.templates.contains(template)
        case .openApplication(let id): return prefs.openWith && prefs.applications.contains { $0.id == id }
        case .chooseApplication: return prefs.openWith
        case .sendToPhone: return prefs.sendToPhone
        }
    }
}
