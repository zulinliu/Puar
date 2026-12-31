import AppKit
import SwiftUI

@MainActor
enum MicPinPresentation {
    static func workspace(app: AppDelegate) -> some View {
        MicPinWorkspaceView(app: app, micPin: app.micPin, keys: app.shortcuts)
    }

    static func settingsSection(app: AppDelegate) -> some View {
        MicPinSettingsContent(app: app, micPin: app.micPin, keys: app.shortcuts)
    }

    static func phaseTitle(for phase: MicPinPhase) -> String {
        switch phase {
        case .disabled: "此模块已关闭"
        case .unselected: "请选择麦克风"
        case .off: "自动保持固定已关闭"
        case .switching: "正在切换"
        case .pinned: "已固定"
        case .fallback: "临时回退（内建麦克风）"
        case .offline: "已离线，暂无可用内建麦克风"
        case .suppressed: "已暂停防拉锯"
        case .failed(.read): "暂时无法读取输入设备"
        case .failed(.write): "暂时无法切换麦克风"
        case .failed(.listener): "自动保持暂不可用"
        }
    }

    static func badge(for state: MicPinState) -> (text: String, tone: HandworkTone) {
        switch state.phase {
        case .disabled: ("已关闭", .neutral)
        case .unselected: ("未选择", .neutral)
        case .off: ("已关闭", .neutral)
        case .switching: ("切换中", .info)
        case .pinned: ("已固定", .accent)
        case .fallback: ("临时回退", .warning)
        case .offline: ("已离线", .warning)
        case .suppressed: ("已暂停", .warning)
        case .failed: ("异常", .danger)
        }
    }

    static func targetDisplayName(for state: MicPinState) -> String? {
        guard let targetUID = state.targetUID else { return nil }
        if let online = state.devices.first(where: { $0.matches(uid: targetUID) }) {
            return MicPinDevice.displayName(online.name)
        }
        return MicPinDevice.displayName(state.targetName ?? "")
    }

    static func offlineRowText(for state: MicPinState) -> String? {
        guard state.targetIsOffline, let name = targetDisplayName(for: state) else { return nil }
        return "\(name) · 已离线"
    }

    static func currentInputName(for state: MicPinState) -> String? {
        guard let currentUID = state.currentUID else { return nil }
        return state.devices.first(where: { $0.matches(uid: currentUID) }).map { MicPinDevice.displayName($0.name) }
    }

    static func isTarget(_ device: MicPinDevice, in state: MicPinState) -> Bool {
        guard let targetUID = state.targetUID else { return false }
        return device.matches(uid: targetUID)
    }

    static func isCurrent(_ device: MicPinDevice, in state: MicPinState) -> Bool {
        guard let currentUID = state.currentUID else { return false }
        return device.matches(uid: currentUID)
    }

    static func rowTags(for device: MicPinDevice, in state: MicPinState) -> [String] {
        var tags: [String] = []
        if isTarget(device, in: state) { tags.append("固定目标") }
        if isCurrent(device, in: state) { tags.append("当前输入") }
        return tags
    }

    static func deviceAccessibilityLabel(for device: MicPinDevice, in state: MicPinState) -> String {
        let name = MicPinDevice.displayName(device.name)
        let tags = rowTags(for: device, in: state)
        return ([name] + tags).joined(separator: "，")
    }

    static func statusSummary(for state: MicPinState) -> String {
        switch state.phase {
        case .pinned:
            return targetDisplayName(for: state).map { "已固定 · \($0)" } ?? "已固定"
        case .off:
            return targetDisplayName(for: state).map { "\($0) · 自动保持固定已关闭" } ?? "自动保持固定已关闭"
        default:
            return phaseTitle(for: state.phase)
        }
    }

    static func compactSummary(for state: MicPinState) -> String {
        statusSummary(for: state)
    }

    static func detailLine(for state: MicPinState) -> String {
        if state.phase == .fallback { return "临时回退（内建麦克风）" }
        if state.targetIsOffline, let offline = offlineRowText(for: state) {
            return offline
        }
        return statusSummary(for: state)
    }

    static func toggleTitle(for state: MicPinState) -> String {
        guard state.targetUID != nil else { return "去选择" }
        return state.autoKeep ? "关闭" : "开启"
    }

    static func toggleAccessibilityLabel(for state: MicPinState) -> String {
        guard state.targetUID != nil else { return "打开定音选择麦克风" }
        return state.autoKeep ? "关闭自动保持固定" : "开启自动保持固定"
    }

    static func iconName(for state: MicPinState) -> String {
        switch state.phase {
        case .pinned: "mic.fill"
        case .offline: "mic.slash"
        case .fallback: "laptopcomputer"
        default: ToolAction.micPin.symbol
        }
    }

    static func canReselectOnlineTarget(in state: MicPinState) -> Bool {
        guard let targetUID = state.targetUID, !state.targetIsOffline else { return false }
        return state.devices.contains(where: { $0.matches(uid: targetUID) })
    }
}

private struct MicPinWorkspaceView: View {
    @ObservedObject var app: AppDelegate
    @ObservedObject var micPin: MicPin
    @ObservedObject var keys: Shortcuts
    @State private var devicesExpanded = true

    var body: some View {
        if !app.enabled(.micPin) {
            HandworkEmptyState(symbol: ToolAction.micPin.symbol, title: "此模块已关闭",
                               actionTitle: "启用模块") {
                app.changeModule(ToolAction.micPin.module, on: true)
            }
            .frame(maxHeight: .infinity)
        } else {
            let state = micPin.state
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    heroCard(state: state)
                    if state.phase == .suppressed {
                        suppressedBanner(state: state)
                    }
                    PreferenceCard("固定设置") {
                        MicPinAutoKeepRow(micPin: micPin, state: state, identifier: "micPin.workspace.autoKeep")
                        if let offline = MicPinPresentation.offlineRowText(for: state) {
                            PreferenceRule()
                            MicPinOfflineTargetRow(text: offline) {
                                micPin.selectTarget(uid: nil)
                            }
                        }
                    }
                    MicPinDeviceCard(micPin: micPin, state: state, expanded: $devicesExpanded, prefix: "micPin.workspace")
                    PreferenceCard("快捷键") {
                        MicPinShortcutRow(shortcut: keys.workspaceShortcut(for: .micPin)) {
                            app.showShortcutSettings(for: .micPin)
                        }
                    }
                }
                .frame(maxWidth: 760, alignment: .leading)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear { micPin.refreshDevices() }
        }
    }

    private func heroCard(state: MicPinState) -> some View {
        HandworkCard(padding: 20) {
            HStack(spacing: 16) {
                heroIdentity(state: state)
                    .frame(maxWidth: .infinity, alignment: .leading)
                heroActions(state: state)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func heroIdentity(state: MicPinState) -> some View {
        let badge = MicPinPresentation.badge(for: state)
        let summary = MicPinPresentation.phaseTitle(for: state.phase)
        let targetName = MicPinPresentation.targetDisplayName(for: state)
        let currentName = MicPinPresentation.currentInputName(for: state)
        return HStack(spacing: 14) {
            Image(systemName: MicPinPresentation.iconName(for: state))
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(badge.tone.ink)
                .frame(width: 48, height: 48)
                .background(badge.tone.fill, in: HandworkStyle.shape(HandworkStyle.Radius.field))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text("定音")
                        .font(HandworkStyle.sectionTitle)
                        .foregroundStyle(HandworkStyle.textPrimary)
                    HandworkBadge(text: badge.text, tone: badge.tone, dot: true)
                        .fixedSize()
                }
                Text(verbatim: state.phase == .unselected ? "选择一台输入设备并开启自动保持固定" : summary)
                    .font(HandworkStyle.bodyFont)
                    .foregroundStyle(state.phase == .pinned ? HandworkStyle.textPrimary : (badge.tone == .warning || badge.tone == .danger ? badge.tone.ink : HandworkStyle.textSecondary))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if state.targetUID != nil || currentName != nil {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            if let targetName {
                                metaLabel("固定目标", value: targetName, isOffline: state.targetIsOffline)
                            }
                            if let currentName {
                                metaLabel("当前输入", value: currentName, isOffline: false)
                            }
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            if let targetName {
                                metaLabel("固定目标", value: targetName, isOffline: state.targetIsOffline)
                            }
                            if let currentName {
                                metaLabel("当前输入", value: currentName, isOffline: false)
                            }
                        }
                    }
                }
            }
        }
    }

    private func metaLabel(_ title: String, value: String, isOffline: Bool) -> some View {
        let display = isOffline ? "\(value) · 已离线" : value
        return HStack(spacing: 4) {
            Text(verbatim: title + "：")
                .font(HandworkStyle.caption)
                .foregroundStyle(HandworkStyle.textTertiary)
                .fixedSize(horizontal: true, vertical: false)
            Text(verbatim: display)
                .font(HandworkStyle.caption)
                .foregroundStyle(isOffline ? HandworkStyle.warningInk : HandworkStyle.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title)，\(display)")
    }

    @ViewBuilder
    private func heroActions(state: MicPinState) -> some View {
        if state.targetUID != nil && !state.targetIsOffline {
            Button("取消固定") { micPin.selectTarget(uid: nil) }
                .buttonStyle(HandworkSecondaryButtonStyle())
                .fixedSize()
                .accessibilityLabel("取消固定麦克风")
                .accessibilityIdentifier("micPin.workspace.clear")
        }
    }

    private func suppressedBanner(state: MicPinState) -> some View {
        HandworkStatusBanner(tone: .warning, message: MicPinPresentation.phaseTitle(for: .suppressed),
                             actionTitle: "重新选择") {
            if MicPinPresentation.canReselectOnlineTarget(in: state), let uid = state.targetUID {
                micPin.selectTarget(uid: uid)
            } else {
                devicesExpanded = true
                micPin.refreshDevices()
            }
        }
        .accessibilityIdentifier("micPin.workspace.suppressedBanner")
    }
}

private struct MicPinSettingsContent: View {
    @ObservedObject var app: AppDelegate
    @ObservedObject var micPin: MicPin
    @ObservedObject var keys: Shortcuts
    @State private var devicesExpanded = true

    private var moduleEnabled: Bool { app.enabled(.micPin) }

    var body: some View {
        let state = micPin.state
        PreferenceCard {
            PreferenceSwitch(
                title: "启用定音",
                detail: "停用后隐藏快捷入口并暂停全局快捷键",
                icon: ToolAction.micPin.symbol,
                enabled: Binding(
                    get: { moduleEnabled },
                    set: { app.changeModule(ToolAction.micPin.module, on: $0) }
                )
            )
            if moduleEnabled {
                PreferenceRule()
                statusRow(state: state)
                PreferenceRule()
                MicPinAutoKeepRow(micPin: micPin, state: state, identifier: "micPin.settings.autoKeep")
                if let offline = MicPinPresentation.offlineRowText(for: state) {
                    PreferenceRule()
                    MicPinOfflineTargetRow(text: offline) {
                        micPin.selectTarget(uid: nil)
                    }
                }
            }
        }
        .onAppear {
            if moduleEnabled { micPin.refreshDevices() }
        }
        if moduleEnabled {
            if state.phase == .suppressed {
                HandworkStatusBanner(tone: .warning, message: MicPinPresentation.phaseTitle(for: .suppressed),
                                     actionTitle: "重新选择") {
                    if MicPinPresentation.canReselectOnlineTarget(in: state), let uid = state.targetUID {
                        micPin.selectTarget(uid: uid)
                    } else {
                        devicesExpanded = true
                        micPin.refreshDevices()
                    }
                }
                .accessibilityIdentifier("micPin.settings.suppressedBanner")
            }
            MicPinDeviceCard(micPin: micPin, state: state, expanded: $devicesExpanded, prefix: "micPin.settings")
            PreferenceCard("快捷键") {
                MicPinShortcutRow(shortcut: keys.workspaceShortcut(for: .micPin)) {
                    app.showShortcutSettings(for: .micPin)
                }
            }
        }
    }

    private func statusRow(state: MicPinState) -> some View {
        let badge = MicPinPresentation.badge(for: state)
        return PreferenceRow(
            "当前状态",
            detail: MicPinPresentation.phaseTitle(for: state.phase),
            icon: MicPinPresentation.iconName(for: state)
        ) {
            HStack(spacing: 8) {
                HandworkBadge(text: badge.text, tone: badge.tone, dot: true)
                    .fixedSize()
                if state.targetUID != nil && !state.targetIsOffline {
                    Button("取消固定") { micPin.selectTarget(uid: nil) }
                        .buttonStyle(HandworkSecondaryButtonStyle())
                        .controlSize(.small)
                        .fixedSize()
                        .accessibilityLabel("取消固定麦克风")
                        .accessibilityIdentifier("micPin.settings.clear")
                }
            }
        }
    }
}

private struct MicPinAutoKeepRow: View {
    @ObservedObject var micPin: MicPin
    let state: MicPinState
    let identifier: String

    var body: some View {
        let hasTarget = state.targetUID != nil
        PreferenceSwitch(
            title: "自动保持固定",
            detail: hasTarget ? "蓝牙耳机接入抢占默认输入时自动切回" : "请先在下方选择一台麦克风",
            icon: "pin",
            enabled: Binding(
                get: { state.autoKeep },
                set: { micPin.setAutoKeep($0) }
            )
        )
        .disabled(!hasTarget)
        .accessibilityValue(hasTarget ? (state.autoKeep ? "已开启" : "已关闭") : "未选择麦克风")
        .accessibilityIdentifier(identifier)
    }
}

private struct MicPinOfflineTargetRow: View {
    let text: String
    let clear: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "mic.slash")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(HandworkStyle.warningInk)
                .frame(width: 27, height: 27)
                .background(HandworkStyle.warningSoft, in: HandworkStyle.shape(HandworkStyle.Radius.button))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: text)
                    .font(HandworkStyle.rowTitle)
                    .foregroundStyle(HandworkStyle.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                HandworkBadge(text: "固定目标", tone: .warning)
                    .fixedSize()
            }
            Spacer(minLength: 8)
            Button("取消固定", action: clear)
                .buttonStyle(HandworkSecondaryButtonStyle())
                .controlSize(.small)
                .fixedSize()
                .accessibilityLabel("取消固定 \(text)")
                .accessibilityIdentifier("micPin.offline.clear")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .frame(minHeight: 46)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text)
    }
}

private struct MicPinDeviceCard: View {
    @ObservedObject var micPin: MicPin
    let state: MicPinState
    @Binding var expanded: Bool
    let prefix: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Button {
                    expanded.toggle()
                    if expanded { micPin.refreshDevices() }
                } label: {
                    HStack(spacing: 5) {
                        Text("输入设备")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(HandworkStyle.textSecondary)
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(HandworkStyle.textTertiary)
                    }
                }
                .buttonStyle(.plain)
                .padding(.leading, 4)
                .accessibilityLabel(expanded ? "收起输入设备列表" : "展开输入设备列表")
                Spacer(minLength: 4)
                if expanded {
                    Button { micPin.refreshDevices() } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(HandworkSecondaryButtonStyle())
                    .controlSize(.small)
                    .fixedSize()
                    .accessibilityLabel("刷新输入设备列表")
                    .accessibilityIdentifier(prefix + ".refresh")
                }
            }
            if expanded {
                HandworkCard(padding: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        if state.devices.isEmpty {
                            HStack(spacing: 10) {
                                Image(systemName: "mic.slash")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(HandworkStyle.textTertiary)
                                    .accessibilityHidden(true)
                                Text("暂无可用输入设备")
                                    .font(HandworkStyle.bodyFont)
                                    .foregroundStyle(HandworkStyle.textSecondary)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 16)
                        } else {
                            ForEach(state.devices, id: \.uid) { device in
                                if device.uid != state.devices.first?.uid {
                                    PreferenceRule()
                                }
                                MicPinDeviceRow(device: device, state: state) {
                                    micPin.selectTarget(uid: device.uid)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipShape(HandworkStyle.shape(HandworkStyle.Radius.card))
                }
            }
        }
    }
}

private struct MicPinDeviceRow: View {
    let device: MicPinDevice
    let state: MicPinState
    let select: () -> Void
    @State private var hovered = false

    var body: some View {
        let name = MicPinDevice.displayName(device.name)
        let selected = MicPinPresentation.isTarget(device, in: state)
        let current = MicPinPresentation.isCurrent(device, in: state)
        let a11yLabel = MicPinPresentation.deviceAccessibilityLabel(for: device, in: state)
        Button(action: select) {
            HStack(spacing: 10) {
                Image(systemName: selected ? "mic.fill" : "mic")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(selected ? HandworkStyle.inkAccent : HandworkStyle.textSecondary)
                    .frame(width: 27, height: 27)
                    .background(selected ? HandworkStyle.softAccent : HandworkStyle.canvas,
                                in: HandworkStyle.shape(HandworkStyle.Radius.button))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: name)
                        .font(HandworkStyle.rowTitle)
                        .foregroundStyle(HandworkStyle.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if selected || current || device.isBuiltIn {
                        HStack(spacing: 5) {
                            if selected {
                                HandworkBadge(text: "固定目标", tone: .accent)
                                    .fixedSize()
                            }
                            if current {
                                HandworkBadge(text: "当前输入", tone: .info)
                                    .fixedSize()
                            }
                            if device.isBuiltIn && !selected && !current {
                                Text("内建麦克风")
                                    .font(HandworkStyle.micro)
                                    .foregroundStyle(HandworkStyle.textTertiary)
                                    .fixedSize()
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(HandworkStyle.inkAccent)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .frame(minHeight: 46)
            .background(selected ? HandworkStyle.softAccent.opacity(0.42) : (hovered ? HandworkStyle.canvas : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(a11yLabel)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(name)
    }
}

private struct MicPinShortcutRow: View {
    let shortcut: String?
    let configure: () -> Void

    var body: some View {
        PreferenceRow("切换快捷键", detail: shortcut == nil ? "未设置全局快捷键" : nil, icon: "command") {
            HStack(spacing: 8) {
                if let shortcut {
                    HandworkKeycap(text: shortcut)
                }
                Button(shortcut == nil ? "设置快捷键" : "修改", action: configure)
                    .buttonStyle(HandworkSecondaryButtonStyle())
                    .controlSize(.small)
                    .fixedSize()
            }
        }
    }
}
