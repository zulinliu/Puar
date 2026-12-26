import AppKit
import SwiftUI

extension KeepAwakeMode {
    var title: String {
        switch self {
        case .system: "仅防系统空闲休眠"
        case .display: "同时保持屏幕常亮"
        }
    }

    var shortTitle: String {
        switch self {
        case .system: "仅系统"
        case .display: "屏幕常亮"
        }
    }
}

extension KeepAwakeDuration {
    var title: String {
        switch self {
        case .continuous: "持续开启"
        case .minutes30: "30 分钟"
        case .hour1: "1 小时"
        case .hours2: "2 小时"
        case .hours4: "4 小时"
        }
    }
}

@MainActor
enum KeepAwakePresentation {
    private static var presenter = KeepAwakeToastPresenter()

    static func workspace(app: AppDelegate) -> some View {
        KeepAwakeWorkspaceView(app: app, keepAwake: app.keepAwake, keys: app.shortcuts)
    }

    static func settingsSection(app: AppDelegate) -> some View {
        KeepAwakeSettingsContent(app: app, keepAwake: app.keepAwake, keys: app.shortcuts)
    }

    static func present(_ issue: KeepAwakeIssue) {
        let text = message(for: issue)
        AppLog.warn("KeepAwake", text)
        presenter.show(issue: issue, message: text)
    }

    static func message(for issue: KeepAwakeIssue) -> String {
        switch issue {
        case .startFailed: "无法开启阻止休眠"
        case .switchFailed: "切换失败，已保留原模式"
        case .assertionLost: "阻止休眠已停止"
        case .releaseFailed: "正在关闭阻止休眠"
        }
    }

    static func formatRemaining(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    static func remainingLabel(for seconds: Int) -> String {
        "剩余 " + formatRemaining(seconds)
    }

    static func timingLabel(for state: KeepAwakeState) -> String {
        switch state.phase {
        case .idle: "已关闭"
        case .stopping: "正在关闭"
        case .active: state.remainingSeconds.map(remainingLabel(for:)) ?? "持续开启"
        }
    }

    static func statusSummary(for state: KeepAwakeState) -> String {
        switch state.phase {
        case .idle: "已关闭"
        case .stopping: "正在关闭"
        case .active: "\(state.mode.title) · \(timingLabel(for: state))"
        }
    }

    static func compactSummary(for state: KeepAwakeState) -> String {
        switch state.phase {
        case .idle: "已关闭"
        case .stopping: "正在关闭"
        case .active: "\(state.mode.shortTitle) · \(timingLabel(for: state))"
        }
    }

    static func badge(for state: KeepAwakeState) -> (text: String, tone: HandworkTone) {
        switch state.phase {
        case .idle: ("已关闭", .neutral)
        case .stopping: ("正在关闭", .warning)
        case .active: ("运行中", .accent)
        }
    }

    static func toggleTitle(for state: KeepAwakeState) -> String {
        switch state.phase {
        case .idle: "开启"
        case .active: "关闭"
        case .stopping: "正在关闭"
        }
    }

    static func toggleAccessibilityLabel(for state: KeepAwakeState) -> String {
        switch state.phase {
        case .idle: "开启阻止休眠"
        case .active: "关闭阻止休眠"
        case .stopping: "正在关闭阻止休眠"
        }
    }
}

@MainActor
final class KeepAwakeToastPresenter {
    private var panel: NSPanel?
    private var dismissTimer: Timer?
    private var generation = UUID()
    private(set) var activeIssue: KeepAwakeIssue?

    func show(issue: KeepAwakeIssue, message: String) {
        // 相同提示仍在显示时跳过重复弹窗，避免连续失败时闪烁打扰。
        guard activeIssue != issue || panel?.isVisible != true else { return }
        activeIssue = issue
        let token = UUID()
        generation = token
        dismissTimer?.invalidate()

        let dismissAction: @MainActor () -> Void = { [weak self] in
            self?.dismiss()
        }
        let view = KeepAwakeToastView(message: message, isWarning: issue != .releaseFailed, dismiss: dismissAction)
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize

        let targetPanel: NSPanel
        if let existing = panel {
            targetPanel = existing
            existing.contentView = host
        } else {
            let created = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                                  styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
            created.level = .statusBar
            created.isOpaque = false
            created.backgroundColor = .clear
            created.hasShadow = true
            created.ignoresMouseEvents = false
            created.hidesOnDeactivate = false
            created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            created.contentView = host
            panel = created
            targetPanel = created
        }

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let origin = CGPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 16)
            targetPanel.setFrame(CGRect(origin: origin, size: size), display: true)
        } else {
            targetPanel.setContentSize(size)
        }
        targetPanel.orderFrontRegardless()

        let timer = Timer(timeInterval: 4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.generation == token else { return }
                self.dismiss()
            }
        }
        dismissTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func dismiss() {
        generation = UUID()
        dismissTimer?.invalidate()
        dismissTimer = nil
        activeIssue = nil
        panel?.orderOut(nil)
    }
}

private struct KeepAwakeToastView: View {
    let message: String
    let isWarning: Bool
    let dismiss: @MainActor () -> Void
    @Environment(\.displayScale) private var scale

    var body: some View {
        let tone: HandworkTone = isWarning ? .warning : .neutral
        let shape = HandworkStyle.shape(HandworkStyle.Radius.card)
        Button(action: dismiss) {
            HStack(spacing: 8) {
                Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "cup.and.saucer.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tone.ink)
                Text(verbatim: message)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(HandworkStyle.textPrimary)
                    .lineLimit(2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(HandworkStyle.surfaceElevated, in: shape)
            .overlay {
                shape.strokeBorder(HandworkStyle.strokeStrong, lineWidth: HandworkStyle.hairline(scale))
            }
        }
        .buttonStyle(.plain)
        .padding(4)
        .accessibilityLabel(message)
        .accessibilityHint("点击关闭提示")
    }
}

private struct KeepAwakeWorkspaceView: View {
    @ObservedObject var app: AppDelegate
    @ObservedObject var keepAwake: KeepAwake
    @ObservedObject var keys: Shortcuts

    var body: some View {
        let state = keepAwake.state
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heroCard(state: state)
                PreferenceCard("运行选项") {
                    KeepAwakeOptionsContent(keepAwake: keepAwake, state: state)
                }
                PreferenceCard("快捷键") {
                    KeepAwakeShortcutRow(shortcut: keys.workspaceShortcut(for: .keepAwake)) {
                        app.showShortcutSettings(for: .keepAwake)
                    }
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func heroCard(state: KeepAwakeState) -> some View {
        HandworkCard(padding: 20) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    heroIdentity(state: state)
                    Spacer(minLength: 12)
                    toggleButton(state: state)
                }
                VStack(alignment: .leading, spacing: 14) {
                    heroIdentity(state: state)
                    toggleButton(state: state)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func heroIdentity(state: KeepAwakeState) -> some View {
        let badge = KeepAwakePresentation.badge(for: state)
        let active = state.phase == .active
        let stopping = state.phase == .stopping
        let iconTone: HandworkTone = active ? .accent : (stopping ? .warning : .neutral)
        return HStack(spacing: 14) {
            Image(systemName: active ? "cup.and.saucer.fill" : ToolAction.keepAwake.symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(iconTone.ink)
                .frame(width: 48, height: 48)
                .background(iconTone.fill, in: HandworkStyle.shape(HandworkStyle.Radius.field))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text("阻止休眠")
                        .font(HandworkStyle.sectionTitle)
                        .foregroundStyle(HandworkStyle.textPrimary)
                    HandworkBadge(text: badge.text, tone: badge.tone, dot: true)
                        .fixedSize()
                }
                Text(verbatim: state.phase == .idle ? "让长时间后台或远程任务持续运行" : KeepAwakePresentation.statusSummary(for: state))
                    .font(HandworkStyle.bodyFont.monospacedDigit())
                    .foregroundStyle(active ? HandworkStyle.textPrimary : HandworkStyle.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func toggleButton(state: KeepAwakeState) -> some View {
        let label = KeepAwakePresentation.toggleTitle(for: state)
        let a11yLabel = KeepAwakePresentation.toggleAccessibilityLabel(for: state)
        let a11yValue = KeepAwakePresentation.statusSummary(for: state)
        if state.phase == .active {
            Button { app.invoke(.keepAwake) } label: {
                Label(label, systemImage: "stop.fill")
            }
            .buttonStyle(HandworkSecondaryButtonStyle())
            .fixedSize()
            .accessibilityLabel(a11yLabel)
            .accessibilityValue(a11yValue)
            .accessibilityIdentifier("keepAwake.workspace.toggle")
        } else {
            Button { app.invoke(.keepAwake) } label: {
                Label(label, systemImage: state.phase == .stopping ? "hourglass" : "play.fill")
            }
            .buttonStyle(HandworkPrimaryButtonStyle())
            .disabled(state.phase == .stopping || !app.enabled(.keepAwake))
            .fixedSize()
            .accessibilityLabel(a11yLabel)
            .accessibilityValue(a11yValue)
            .accessibilityIdentifier("keepAwake.workspace.toggle")
        }
    }
}

private struct KeepAwakeSettingsContent: View {
    @ObservedObject var app: AppDelegate
    @ObservedObject var keepAwake: KeepAwake
    @ObservedObject var keys: Shortcuts

    private var moduleEnabled: Bool { app.enabled(.keepAwake) }

    var body: some View {
        let state = keepAwake.state
        PreferenceCard {
            PreferenceSwitch(
                title: "启用阻止休眠",
                detail: "停用后隐藏快捷入口并暂停全局快捷键",
                icon: ToolAction.keepAwake.symbol,
                enabled: Binding(
                    get: { moduleEnabled },
                    set: { app.changeModule(ToolAction.keepAwake.module, on: $0) }
                )
            )
            if moduleEnabled {
                PreferenceRule()
                statusRow(state: state)
            }
        }
        if moduleEnabled {
            PreferenceCard("运行选项") {
                KeepAwakeOptionsContent(keepAwake: keepAwake, state: state)
            }
            PreferenceCard("快捷键") {
                KeepAwakeShortcutRow(shortcut: keys.workspaceShortcut(for: .keepAwake)) {
                    app.showShortcutSettings(for: .keepAwake)
                }
            }
        }
    }

    private func statusRow(state: KeepAwakeState) -> some View {
        let badge = KeepAwakePresentation.badge(for: state)
        let active = state.phase == .active
        return PreferenceRow(
            "当前状态",
            detail: KeepAwakePresentation.statusSummary(for: state),
            icon: active ? "cup.and.saucer.fill" : "moon.zzz"
        ) {
            HStack(spacing: 8) {
                HandworkBadge(text: badge.text, tone: badge.tone, dot: true)
                    .fixedSize()
                if active {
                    Button(KeepAwakePresentation.toggleTitle(for: state)) { app.invoke(.keepAwake) }
                        .buttonStyle(HandworkSecondaryButtonStyle())
                        .controlSize(.small)
                        .fixedSize()
                        .accessibilityLabel(KeepAwakePresentation.toggleAccessibilityLabel(for: state))
                        .accessibilityValue(KeepAwakePresentation.statusSummary(for: state))
                        .accessibilityIdentifier("keepAwake.settings.toggle")
                } else {
                    Button(KeepAwakePresentation.toggleTitle(for: state)) { app.invoke(.keepAwake) }
                        .buttonStyle(HandworkPrimaryButtonStyle())
                        .controlSize(.small)
                        .disabled(state.phase == .stopping)
                        .fixedSize()
                        .accessibilityLabel(KeepAwakePresentation.toggleAccessibilityLabel(for: state))
                        .accessibilityValue(KeepAwakePresentation.statusSummary(for: state))
                        .accessibilityIdentifier("keepAwake.settings.toggle")
                }
            }
        }
    }
}

private struct KeepAwakeOptionsContent: View {
    @ObservedObject var keepAwake: KeepAwake
    let state: KeepAwakeState

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("保持方式")
                .font(HandworkStyle.rowTitle)
                .foregroundStyle(HandworkStyle.textPrimary)
            HandworkSegmentedPicker(
                options: KeepAwakeMode.allCases.map { .init(value: $0, title: $0.title) },
                selection: Binding(get: { state.mode }, set: { keepAwake.setMode($0) }),
                title: "保持方式"
            )
            .disabled(state.phase == .stopping)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)

        PreferenceRule()

        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("持续时长")
                    .font(HandworkStyle.rowTitle)
                    .foregroundStyle(HandworkStyle.textPrimary)
                Spacer(minLength: 4)
                if state.phase == .active {
                    Text(verbatim: KeepAwakePresentation.timingLabel(for: state))
                        .font(HandworkStyle.caption.monospacedDigit())
                        .foregroundStyle(HandworkStyle.inkAccent)
                }
            }
            KeepAwakeDurationControl(
                selection: Binding(get: { state.duration }, set: { keepAwake.setDuration($0) })
            )
            .disabled(state.phase == .stopping)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

private struct KeepAwakeDurationControl: View {
    @Binding var selection: KeepAwakeDuration
    @Environment(\.displayScale) private var scale
    @Environment(\.isEnabled) private var enabled

    private let wideOptions = KeepAwakeDuration.allCases.map { HandworkSegmentedPicker<KeepAwakeDuration>.Option(value: $0, title: $0.title) }
    private let firstRow: [KeepAwakeDuration] = [.continuous, .minutes30, .hour1]
    private let secondRow: [KeepAwakeDuration] = [.hours2, .hours4]

    var body: some View {
        // 窄窗口自动切换为两行等风格深色胶囊，避免选项文字截断。
        ViewThatFits(in: .horizontal) {
            HandworkSegmentedPicker(options: wideOptions, selection: $selection, title: "持续时长")
                .frame(minWidth: 375)
            VStack(spacing: 6) {
                capsuleRow(firstRow)
                capsuleRow(secondRow)
            }
            .padding(3)
            .background(HandworkStyle.canvas, in: HandworkStyle.shape(HandworkStyle.Radius.field))
            .overlay {
                HandworkStyle.shape(HandworkStyle.Radius.field)
                    .strokeBorder(HandworkStyle.stroke, lineWidth: HandworkStyle.hairline(scale))
                    .allowsHitTesting(false)
            }
            .opacity(enabled ? 1 : 0.55)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("持续时长")
            .accessibilityValue(selection.title)
        }
    }

    private func capsuleRow(_ items: [KeepAwakeDuration]) -> some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.self) { option in
                let selected = selection == option
                Button {
                    selection = option
                } label: {
                    Text(verbatim: option.title)
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? HandworkStyle.inkAccent : HandworkStyle.textSecondary)
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .background {
                            if selected {
                                HandworkStyle.shape(HandworkStyle.Radius.button)
                                    .fill(HandworkStyle.softAccent)
                                    .overlay {
                                        HandworkStyle.shape(HandworkStyle.Radius.button)
                                            .strokeBorder(HandworkStyle.accent.opacity(0.40),
                                                          lineWidth: HandworkStyle.hairline(scale))
                                    }
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

private struct KeepAwakeShortcutRow: View {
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
