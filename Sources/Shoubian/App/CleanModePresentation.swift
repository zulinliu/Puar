import AppKit
import SwiftUI

struct CleanModeIssuePrompt: Equatable {
    let title: String
    let message: String
    let primaryButtonTitle: String
    let secondaryButtonTitle: String?
    let opensAccessibilitySettings: Bool

    static func make(for issue: CleanModeIssue) -> Self {
        switch issue {
        case .accessibilityRequired:
            return Self(
                title: "清洁模式需要辅助功能权限",
                message: "授予辅助功能权限后，才能在清洁时锁定键盘。请前往系统设置开启权限，授权后重新启动清洁模式。",
                primaryButtonTitle: "前往系统设置",
                secondaryButtonTitle: "取消",
                opensAccessibilitySettings: true
            )
        case .permissionRevoked:
            return Self(
                title: "清洁模式需要辅助功能权限",
                message: "辅助功能权限已关闭，清洁模式已自动退出。如需继续使用，请前往系统设置重新授权。",
                primaryButtonTitle: "前往系统设置",
                secondaryButtonTitle: "取消",
                opensAccessibilitySettings: true
            )
        case .tapUnavailable, .overlayUnavailable:
            return Self(
                title: "无法启动清洁模式",
                message: "未能准备键盘锁定或屏幕遮罩，键盘当前仍可正常使用。请稍后手动重试。",
                primaryButtonTitle: "好",
                secondaryButtonTitle: nil,
                opensAccessibilitySettings: false
            )
        case .tapLost:
            return Self(
                title: "清洁模式已退出",
                message: "键盘锁定已中断，键盘现已恢复可用。如需清洁，请重新启动清洁模式。",
                primaryButtonTitle: "好",
                secondaryButtonTitle: nil,
                opensAccessibilitySettings: false
            )
        }
    }
}

@MainActor enum CleanModePresentation {
    private static var isPresentingAlert = false

    static func workspace(app: AppDelegate) -> some View {
        CleanModeWorkspaceView(app: app, mode: app.cleanMode, keys: app.shortcuts)
    }

    static func settingsSection(app: AppDelegate) -> some View {
        CleanModeSettingsContent(app: app, mode: app.cleanMode, keys: app.shortcuts)
    }

    static func makeHUD(mode: CleanMode, unlock: @escaping @MainActor () -> Void) -> NSView? {
        let host = CleanModeHUDHostingView(rootView: CleanModeHUDView(mode: mode, unlock: unlock))
        host.autoresizingMask = [.width, .height]
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.black.cgColor
        return host
    }

    static func present(_ issue: CleanModeIssue) {
        let prompt = CleanModeIssuePrompt.make(for: issue)
        AppLog.warn("CleanMode", prompt.title)
        guard !isPresentingAlert else { return }
        isPresentingAlert = true
        defer { isPresentingAlert = false }

        let alert = NSAlert()
        alert.alertStyle = prompt.opensAccessibilitySettings ? .informational : .warning
        alert.messageText = prompt.title
        alert.informativeText = prompt.message
        alert.addButton(withTitle: prompt.primaryButtonTitle)
        if let secondary = prompt.secondaryButtonTitle {
            alert.addButton(withTitle: secondary)
        }
        alert.window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if prompt.opensAccessibilitySettings && response == .alertFirstButtonReturn {
            PermissionState.openAccessibilitySettings()
        }
    }
}

// 覆盖面板是非激活窗口，确保鼠标首击即可直接触发「解锁」按钮。
final class CleanModeHUDHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct CleanModeHUDView: View {
    @ObservedObject var mode: CleanMode
    let unlock: @MainActor () -> Void

    static let totalEscapes = 5

    var body: some View {
        let count = min(max(0, mode.escapeCount), Self.totalEscapes)
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.08))
                    Circle()
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                    Image(systemName: "keyboard")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(Color.white.opacity(0.92))
                }
                .frame(width: 68, height: 68)
                .accessibilityHidden(true)

                VStack(spacing: 10) {
                    Text("键盘已锁定以便清洁")
                        .font(.system(size: 25, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.95))
                    Text("按下 Esc 键 5 次以解锁")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.72))
                }
                .multilineTextAlignment(.center)

                CleanModeProgressDots(count: count, total: Self.totalEscapes)
                    .padding(.vertical, 4)

                Button(action: unlock) {
                    Text("解锁")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 30)
                        .frame(height: 38)
                }
                .buttonStyle(CleanModeHUDButtonStyle())
                .accessibilityLabel("解锁")
                .accessibilityHint("立即恢复键盘可用并关闭遮罩")
                .accessibilityIdentifier("cleanMode.hud.unlock")

                Text("你的鼠标和触控板仍可使用")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.48))
                    .padding(.top, 2)
            }
            .padding(32)
            .frame(maxWidth: 440)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cleanMode.hud")
    }
}

struct CleanModeProgressDots: View {
    let count: Int
    let total: Int

    var body: some View {
        let clamped = min(max(0, count), total)
        HStack(spacing: 12) {
            ForEach(0..<total, id: \.self) { index in
                let lit = index < clamped
                Circle()
                    .fill(lit ? Color.white : Color.white.opacity(0.18))
                    .overlay {
                        Circle()
                            .strokeBorder(lit ? Color.white : Color.white.opacity(0.36), lineWidth: 1)
                    }
                    .frame(width: 11, height: 11)
                    .shadow(color: lit ? Color.white.opacity(0.42) : .clear, radius: 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("解锁进度")
        .accessibilityValue("已按下 \(clamped) / \(total) 次 Esc")
        .accessibilityIdentifier("cleanMode.hud.progress")
    }
}

private struct CleanModeHUDButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration)
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovered = false

        var body: some View {
            let shape = Capsule(style: .circular)
            let fill = configuration.isPressed
                ? Color.white.opacity(0.28)
                : (hovered ? Color.white.opacity(0.20) : Color.white.opacity(0.12))
            let stroke = configuration.isPressed
                ? Color.white.opacity(0.48)
                : (hovered ? Color.white.opacity(0.38) : Color.white.opacity(0.24))
            configuration.label
                .background {
                    shape.fill(fill)
                    shape.strokeBorder(stroke, lineWidth: 1)
                }
                .contentShape(shape)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .onHover { hovered = $0 }
        }
    }
}

private struct CleanModeWorkspaceView: View {
    @ObservedObject var app: AppDelegate
    @ObservedObject var mode: CleanMode
    @ObservedObject var keys: Shortcuts
    @State private var permission = PermissionState.current()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heroCard
                PreferenceCard("权限状态") {
                    CleanModePermissionRow(granted: permission.accessibility) {
                        PermissionState.openAccessibilitySettings()
                    }
                }
                PreferenceCard("解锁与快捷键") {
                    CleanModeUnlockHintRow()
                    PreferenceRule()
                    CleanModeShortcutRow(shortcut: keys.workspaceShortcut(for: .cleanMode)) {
                        app.showShortcutSettings(for: .cleanMode)
                    }
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .modifier(ObservePermissionChanges(window: { [weak app] in app?.workspaceWindow }) {
            let latest = PermissionState.current()
            if permission != latest { permission = latest }
        })
    }

    private var heroCard: some View {
        let status: (text: String, tone: HandworkTone) = {
            switch mode.phase {
            case .locked: ("锁定中", .warning)
            case .starting: ("启动中", .info)
            case .stopping: ("退出中", .neutral)
            case .idle: permission.accessibility ? ("已就绪", .accent) : ("需要权限", .warning)
            }
        }()
        return HandworkCard(padding: 20) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    heroIdentity(badge: status)
                    Spacer(minLength: 12)
                    startButton
                }
                VStack(alignment: .leading, spacing: 14) {
                    heroIdentity(badge: status)
                    startButton
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func heroIdentity(badge: (text: String, tone: HandworkTone)) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "keyboard")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(HandworkStyle.inkAccent)
                .frame(width: 48, height: 48)
                .background(HandworkStyle.softAccent, in: HandworkStyle.shape(HandworkStyle.Radius.field))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text("清洁模式")
                        .font(HandworkStyle.sectionTitle)
                        .foregroundStyle(HandworkStyle.textPrimary)
                    HandworkBadge(text: badge.text, tone: badge.tone, dot: true)
                        .fixedSize()
                }
                Text("锁定键盘并遮住屏幕，清洁时仍可使用鼠标和触控板。")
                    .font(HandworkStyle.bodyFont)
                    .foregroundStyle(HandworkStyle.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var startButton: some View {
        Button {
            app.invoke(.cleanMode)
        } label: {
            Label("开始清洁", systemImage: "keyboard")
        }
        .buttonStyle(HandworkPrimaryButtonStyle())
        .disabled(mode.phase != .idle)
        .fixedSize()
        .accessibilityIdentifier("cleanMode.workspace.start")
    }
}

private struct CleanModeSettingsContent: View {
    @ObservedObject var app: AppDelegate
    @ObservedObject var mode: CleanMode
    @ObservedObject var keys: Shortcuts
    @State private var permission = PermissionState.current()

    private var moduleEnabled: Bool { app.enabled(.cleanMode) }

    var body: some View {
        PreferenceCard {
            PreferenceSwitch(
                title: "启用清洁模式",
                detail: "停用后隐藏快捷入口并暂停全局快捷键",
                icon: "keyboard",
                enabled: Binding(
                    get: { moduleEnabled },
                    set: { app.changeModule(ToolAction.cleanMode.module, on: $0) }
                )
            )
            if moduleEnabled {
                PreferenceRule()
                PreferenceRow("开始清洁", detail: "锁定键盘并覆盖纯黑屏幕", icon: "play.fill") {
                    Button("开始清洁") { app.invoke(.cleanMode) }
                        .buttonStyle(HandworkPrimaryButtonStyle())
                        .controlSize(.small)
                        .disabled(mode.phase != .idle)
                        .fixedSize()
                }
            }
        }
        PreferenceCard("权限与快捷键") {
            CleanModePermissionRow(granted: permission.accessibility) {
                PermissionState.openAccessibilitySettings()
            }
            PreferenceRule()
            CleanModeShortcutRow(shortcut: keys.workspaceShortcut(for: .cleanMode)) {
                app.showShortcutSettings(for: .cleanMode)
            }
            PreferenceRule()
            CleanModeUnlockHintRow()
        }
        .modifier(ObservePermissionChanges(window: { [weak app] in app?.settingsWindow }) {
            let latest = PermissionState.current()
            if permission != latest { permission = latest }
        })
    }
}

private struct CleanModePermissionRow: View {
    let granted: Bool
    let openSettings: () -> Void

    var body: some View {
        let grant: PermissionState.Grant = granted ? .allowed : .denied
        PreferenceRow(
            "辅助功能",
            detail: granted ? "已允许清洁模式锁定键盘" : "需要辅助功能权限以锁定键盘",
            icon: "hand.raised"
        ) {
            HStack(spacing: 8) {
                HandworkBadge(text: grant.label, tone: grant.tone, dot: true)
                    .fixedSize()
                if !granted {
                    Button("前往系统设置", action: openSettings)
                        .buttonStyle(HandworkSecondaryButtonStyle())
                        .controlSize(.small)
                        .fixedSize()
                        .accessibilityLabel("打开辅助功能的系统设置")
                }
            }
        }
    }
}

private struct CleanModeShortcutRow: View {
    let shortcut: String?
    let configure: () -> Void

    var body: some View {
        PreferenceRow("启动快捷键", detail: shortcut == nil ? "未设置全局快捷键" : nil, icon: "command") {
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

private struct CleanModeUnlockHintRow: View {
    var body: some View {
        PreferenceRow("解锁方式", detail: "连按 Esc 键 5 次，或点击屏幕上的「解锁」按钮", icon: "escape") {
            HandworkKeycap(text: "Esc × 5")
                .fixedSize()
        }
    }
}
