import AppKit

@MainActor final class CleanModeOverlay: CleanModeCovering {
    private let screens: @MainActor () -> [(id: CGDirectDisplayID?, frame: CGRect)]
    private let makePanel: @MainActor (CGRect) -> CapturePanel
    private let makeHUD: @MainActor (CleanMode, @escaping @MainActor () -> Void) -> NSView?
    private var windows: [CGDirectDisplayID: CapturePanel] = [:]
    private var hudView: NSView?

    init(
        screens: @escaping @MainActor () -> [(id: CGDirectDisplayID?, frame: CGRect)] = {
            NSScreen.screens.map { ($0.captureDisplayID, $0.frame) }
        },
        makePanel: @escaping @MainActor (CGRect) -> CapturePanel = { CleanModeOverlay.makeCoverPanel(frame: $0) },
        makeHUD: @escaping @MainActor (CleanMode, @escaping @MainActor () -> Void) -> NSView? = {
            CleanModePresentation.makeHUD(mode: $0, unlock: $1)
        }
    ) {
        self.screens = screens
        self.makePanel = makePanel
        self.makeHUD = makeHUD
    }

    func sync(mode: CleanMode, unlock: @escaping @MainActor () -> Void) throws {
        let currentScreens = screens()
        let identifiers = currentScreens.compactMap(\.id)
        let currentDisplays = Set(identifiers)
        guard let mainDisplay = identifiers.first,
              identifiers.count == currentScreens.count,
              currentDisplays.count == identifiers.count,
              let hud = hudView ?? makeHUD(mode, unlock) else {
            closeAll()
            throw CleanModeIssue.overlayUnavailable
        }
        if hudView == nil {
            hud.identifier = NSUserInterfaceItemIdentifier("clean-mode-hud")
            hudView = hud
        }
        for (id, screen) in zip(identifiers, currentScreens) {
            let panel = windows[id] ?? makePanel(screen.frame)
            windows[id] = panel
            guard let content = panel.contentView else {
                closeAll()
                throw CleanModeIssue.overlayUnavailable
            }
            if panel.frame != screen.frame { panel.setFrame(screen.frame, display: false) }
            if id == mainDisplay {
                if hud.superview !== content { content.addSubview(hud) }
                if hud.frame != content.bounds { hud.frame = content.bounds }
            }
            if !panel.isVisible { panel.orderFrontRegardless() }
        }
        for id in windows.keys where !currentDisplays.contains(id) {
            if let panel = windows.removeValue(forKey: id) { close(panel) }
        }
    }

    func closeAll() {
        let closing = windows.values
        windows.removeAll()
        hudView?.removeFromSuperview()
        hudView = nil
        closing.forEach(close)
    }

    private func close(_ panel: CapturePanel) {
        panel.orderOut(nil)
        panel.close()
        panel.contentView = nil
    }

    private static func makeCoverPanel(frame: CGRect) -> CapturePanel {
        let content = NSView(frame: frame)
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.cgColor
        let panel = CapturePanel.overlay(frame: frame, content: content, orderFront: false, escape: {})
        panel.backgroundColor = .black
        panel.isOpaque = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }
}
