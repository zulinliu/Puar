import AppKit
import SwiftUI

@MainActor enum CleanModePresentation {
    static func workspace(app: AppDelegate) -> some View { EmptyView() }
    static func makeHUD(mode: CleanMode, unlock: @escaping @MainActor () -> Void) -> NSView? { nil }
    static func present(_ issue: CleanModeIssue) {
        let message: String
        switch issue {
        case .accessibilityRequired: message = "清洁模式需要辅助功能权限"
        case .permissionRevoked: message = "清洁模式已退出"
        case .tapUnavailable, .tapLost, .overlayUnavailable: message = "无法启动清洁模式"
        }
        AppLog.warn("CleanMode", message)
    }
}
