import AppKit

@MainActor final class CleanModeOverlay: CleanModeCovering {
    private var windows: [CGDirectDisplayID: CapturePanel] = [:]
    private var mainDisplay: CGDirectDisplayID?

    func sync(mode: CleanMode, unlock: @escaping @MainActor () -> Void) throws {
        let screens = NSScreen.screens
        let identifiers = screens.compactMap(\.captureDisplayID)
        guard !screens.isEmpty, identifiers.count == screens.count, Set(identifiers).count == identifiers.count else {
            closeAll()
            throw CleanModeIssue.overlayUnavailable
        }
        guard let nextMain = identifiers.first, let hud = CleanModePresentation.makeHUD(mode: mode, unlock: unlock) else {
            closeAll()
            throw CleanModeIssue.overlayUnavailable
        }
        var prepared = [CGDirectDisplayID: CapturePanel]()
        do {
            for (index, screen) in screens.enumerated() {
                guard let id = screen.captureDisplayID else { throw CleanModeIssue.overlayUnavailable }
                let panel: CapturePanel
                if let current = windows[id] { panel = current } else {
                    let content = NSView(frame: screen.frame)
                    content.wantsLayer = true
                    content.layer?.backgroundColor = NSColor.black.cgColor
                    panel = CapturePanel.overlay(frame: screen.frame, content: content, orderFront: false, escape: {})
                    panel.backgroundColor = .black
                    panel.isOpaque = true
                    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                }
                panel.setFrame(screen.frame, display: false)
                if index == 0 {
                    hud.frame = panel.contentView?.bounds ?? screen.frame
                    panel.contentView?.subviews.filter { $0.identifier?.rawValue == "clean-mode-hud" }.forEach { $0.removeFromSuperview() }
                    hud.identifier = NSUserInterfaceItemIdentifier("clean-mode-hud")
                    panel.contentView?.addSubview(hud)
                } else {
                    panel.contentView?.subviews.filter { $0.identifier?.rawValue == "clean-mode-hud" }.forEach { $0.removeFromSuperview() }
                }
                panel.orderFrontRegardless()
                prepared[id] = panel
            }
        } catch {
            prepared.values.forEach { $0.orderOut(nil); $0.close() }
            closeAll()
            throw CleanModeIssue.overlayUnavailable
        }
        let obsolete = windows.filter { prepared[$0.key] == nil }.map(\.value)
        windows = prepared
        mainDisplay = nextMain
        obsolete.forEach { $0.orderOut(nil); $0.close() }
    }

    func closeAll() {
        let closing = windows.values
        windows.removeAll()
        mainDisplay = nil
        for panel in closing { panel.orderOut(nil); panel.close(); panel.contentView = nil }
    }
}
