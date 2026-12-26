import SwiftUI

@MainActor
enum KeepAwakePresentation {
    static func workspace(app: AppDelegate) -> some View {
        VStack(spacing: 12) {
            Image(systemName: ToolAction.keepAwake.symbol).font(.largeTitle)
            Text(app.keepAwake.state.phase == .active ? "正在阻止休眠" : "阻止休眠已关闭")
            Button(app.keepAwake.state.phase == .active ? "关闭" : "开启") { app.invoke(.keepAwake) }
                .disabled(!app.enabled(.keepAwake))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static func settingsSection(app: AppDelegate) -> some View {
        VStack(alignment: .leading) {
            Text("阻止休眠")
            Button("开启") { app.changeModule(ToolAction.keepAwake.module, on: true) }
        }
    }

    static func present(_ issue: KeepAwakeIssue) { NSSound.beep() }

    static func message(for issue: KeepAwakeIssue) -> String {
        switch issue {
        case .startFailed: "无法开启阻止休眠。"
        case .switchFailed: "切换失败，已保留原模式。"
        case .assertionLost: "阻止休眠已停止。"
        case .releaseFailed: "正在关闭阻止休眠。"
        }
    }
}
