import SwiftUI

@MainActor enum MicPinPresentation {
    static func workspace(app: AppDelegate) -> some View {
        Color.clear.onAppear { app.micPin.refreshDevices() }
    }

    static func settingsSection(app: AppDelegate) -> some View { EmptyView() }
}
